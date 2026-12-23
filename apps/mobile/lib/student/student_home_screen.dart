import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../catalog/catalog_models.dart';
import '../catalog/catalog_repository.dart';
import '../exploration/explore_screen.dart';
import '../platform/student_speech.dart';
import '../storage/student_preferences_store.dart';
import '../storage/student_storage_directory.dart';
import '../ui/student_theme.dart';
import '../ui/student_widgets.dart';
import 'catalog_screen.dart';
import 'learning_pack_screen.dart';
import 'student_profile_screen.dart';

class StudentHomeScreen extends StatefulWidget {
  const StudentHomeScreen({super.key});

  @override
  State<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends State<StudentHomeScreen> {
  final _speech = StudentSpeech();
  final _queryController = TextEditingController();
  CatalogRepository? _catalogRepository;
  StudentPreferencesStore? _preferencesStore;
  CatalogIndex? _catalogIndex;
  LearningPackSelection? _packSelection;
  StudentProfile? _profile;
  bool _onboardingShown = false;
  List<CatalogEntry> _searchResults = [];
  int _downloadGeneration = 0;
  int _downloadedCount = 0;
  int _packSize = 0;
  bool _loadingCatalog = true;
  bool _openingDiagram = false;
  bool _listeningForQuery = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCatalog());
  }

  void _announce(String message) {
    if (!mounted) return;
    setState(() => _statusMessage = message);
    unawaited(_speech.speak(message));
  }

  Future<void> _loadCatalog() async {
    _downloadGeneration++;
    setState(() => _loadingCatalog = true);
    try {
      if (_catalogRepository == null) {
        final directory = await openStudentStorageDirectory();
        _catalogRepository = await CatalogRepository.open(directory);
        _preferencesStore = StudentPreferencesStore(directory);
      }
      final index = await _catalogRepository!.loadIndex();
      final settings = await _preferencesStore!.readSelection();
      final profile = await _preferencesStore!.readProfile();
      if (!mounted) return;
      final valid =
          settings != null &&
          index.entries.any((entry) => entry.matchesPack(settings));
      setState(() {
        _catalogIndex = index;
        _profile = profile;
        _packSelection = valid ? settings : null;
        _downloadedCount = 0;
        _packSize = 0;
        _searchResults = [];
        _statusMessage = index.isCurrent
            ? null
            : 'Could not refresh the catalog. Downloaded diagrams are still available.';
      });
      if (profile != null) unawaited(_speech.setRate(profile.speechRate));
      if (_packSelection case final selected?)
        unawaited(_downloadLearningPack(selected));
      if (!_onboardingShown && profile == null && index.entries.isNotEmpty) {
        _onboardingShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_showProfile());
        });
      }
    } catch (_) {
      _announce('Could not open the diagram catalog');
    } finally {
      if (mounted) setState(() => _loadingCatalog = false);
    }
  }

  Future<void> _showProfile() async {
    final profile = await Navigator.of(context).push<StudentProfile>(
      MaterialPageRoute(
        builder: (_) => StudentProfileScreen(
          initial: _profile,
          speak: _speech.speak,
          setRate: _speech.setRate,
          recognize: _speech.recognize,
        ),
      ),
    );
    if (!mounted) return;
    if (profile == null) {
      if (_profile != null) unawaited(_speech.setRate(_profile!.speechRate));
      return;
    }
    setState(() => _profile = profile);
    try {
      await _preferencesStore!.saveProfile(profile);
      await _speech.setRate(profile.speechRate);
    } catch (_) {
      _announce('Could not save your profile');
    }
    if (mounted) await _showPackSetup();
  }

  Future<void> _showPackSetup() async {
    final items = _catalogIndex?.entries ?? [];
    if (items.isEmpty) return;
    final settings = await Navigator.of(context).push<LearningPackSelection>(
      MaterialPageRoute(
        builder: (_) => LearningPackScreen(
          entries: items,
          initial: _packSelection,
          recognize: _speech.recognize,
        ),
      ),
    );
    if (settings == null || !mounted) return;
    setState(() => _packSelection = settings);
    _announce(
      'Preparing Class ${settings.grade} ${settings.subjects.join(', ')}',
    );
    unawaited(_downloadLearningPack(settings));
    try {
      await _preferencesStore!.saveSelection(settings);
    } catch (_) {
      _announce('Could not save your pack preference');
    }
  }

  Future<void> _showCatalog() async {
    final catalog = _catalogRepository;
    if (catalog == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (routeContext) => CatalogScreen(
          entries: _catalogIndex?.entries ?? [],
          initial: _packSelection,
          isDownloaded: catalog.isDownloaded,
          onOpen: _openDiagram,
          onVoiceSearch: () {
            Navigator.of(routeContext).pop();
            unawaited(_searchByVoice());
          },
        ),
      ),
    );
  }

  List<CatalogEntry> _entriesForPack(LearningPackSelection settings) =>
      (_catalogIndex?.entries ?? [])
          .where((entry) => entry.matchesPack(settings))
          .toList();

  Future<void> _downloadLearningPack(LearningPackSelection settings) async {
    final catalog = _catalogRepository!;
    final items = _entriesForPack(settings);
    final generation = ++_downloadGeneration;
    setState(() {
      _downloadedCount = 0;
      _packSize = items.length;
    });
    for (final item in items) {
      if (!mounted || generation != _downloadGeneration) return;
      try {
        if (!await catalog.isDownloaded(item)) await catalog.loadDiagram(item);
        if (!mounted || generation != _downloadGeneration) return;
        setState(() => _downloadedCount++);
      } catch (_) {
        // Remaining entries stay available to retry individually.
      }
    }
  }

  Future<void> _searchByVoice() async {
    if (_listeningForQuery || _openingDiagram) return;
    setState(() => _listeningForQuery = true);
    try {
      final recognized = await _speech.recognize();
      if (!mounted || recognized == null || recognized.trim().isEmpty) return;
      _queryController.text = recognized;
      await _searchDiagrams(recognized);
    } on PlatformException {
      _announce('Voice search is unavailable. You can type a diagram name.');
    } finally {
      if (mounted) setState(() => _listeningForQuery = false);
    }
  }

  Future<void> _searchDiagrams(String query) async {
    if (_openingDiagram || query.trim().isEmpty) return;
    final index = _catalogIndex;
    if (index == null) {
      _announce('The diagram catalog is unavailable');
      return;
    }
    final results = searchCatalog(index.entries, query);
    setState(() => _searchResults = results.length > 1 ? results : []);
    if (results.isEmpty) {
      _announce(
        index.isCurrent
            ? 'That diagram is not in the catalog'
            : 'That diagram is not in the downloaded catalog. Connect to check again.',
      );
    } else if (results.length == 1) {
      await _openDiagram(results.single);
    } else {
      _announce('${results.length} matching diagrams. Choose one below.');
    }
  }

  Future<void> _openDiagram(CatalogEntry item) async {
    if (_openingDiagram) return;
    setState(() => _openingDiagram = true);
    _announce('Preparing your image. ${item.title}');
    try {
      final diagram = await _catalogRepository!.loadDiagram(item);
      if (!mounted) return;
      unawaited(_speech.speak('${item.title}. ${diagram.count} parts ready.'));
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ExploreScreen(
            title: item.title,
            diagram: diagram,
            contextLabel: 'Class ${item.grades.join('/')} · ${item.subject}',
            warning: item.isDemo ? 'Sample annotation for testing' : null,
            speak: _speech.speak,
            stopSpeech: _speech.stop,
          ),
        ),
      );
      if (mounted) setState(() => _statusMessage = null);
    } catch (_) {
      _announce(
        'Could not download ${item.title}. Check your connection and try again.',
      );
    } finally {
      if (mounted) setState(() => _openingDiagram = false);
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    unawaited(_speech.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _packSelection;
    final enabled = !_loadingCatalog && !_openingDiagram;
    final voiceActive = _listeningForQuery;
    return Scaffold(
      appBar: AppBar(
        title: const Text('VibroGraph'),
        leading: const Icon(Icons.vibration, color: cobalt, size: 30),
        actions: [
          OutlinedButton.icon(
            onPressed: enabled ? _showCatalog : null,
            icon: const Icon(Icons.menu_book_outlined),
            label: const Text('Catalogue'),
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size(48, 48),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: LayoutBuilder(
              builder: (context, constraints) => ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                children: [
                  Semantics(
                    button: true,
                    enabled: enabled && !voiceActive,
                    label: 'Tap to speak. Say a diagram name.',
                    excludeSemantics: true,
                    child: Material(
                      color: enabled ? cobalt : const Color(0xff435b99),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: InkWell(
                        onTap: enabled && !voiceActive ? _searchByVoice : null,
                        borderRadius: BorderRadius.circular(28),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight * 0.46).clamp(
                              290,
                              520,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 90,
                                  height: 90,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    voiceActive
                                        ? Icons.graphic_eq
                                        : Icons.mic_none,
                                    color: cobalt,
                                    size: 46,
                                  ),
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  voiceActive ? 'Listening…' : 'Tap and speak',
                                  style: Theme.of(context)
                                      .textTheme
                                      .displaySmall
                                      ?.copyWith(color: Colors.white),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Say any diagram name, like “Show me the human heart”.',
                                  style: Theme.of(context).textTheme.bodyLarge
                                      ?.copyWith(color: Colors.white),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 24),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    _openingDiagram
                                        ? 'Preparing your diagram'
                                        : voiceActive
                                        ? 'Listening'
                                        : _loadingCatalog
                                        ? 'Loading catalogue'
                                        : 'Ready for voice command',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge
                                        ?.copyWith(color: cobalt),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _queryController,
                    enabled: enabled,
                    onSubmitted: _searchDiagrams,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      labelText: 'Or type a diagram name',
                      suffixIcon: IconButton(
                        onPressed: enabled
                            ? () => _searchDiagrams(_queryController.text)
                            : null,
                        tooltip: 'Search',
                        icon: const Icon(Icons.search),
                      ),
                    ),
                  ),
                  if (_loadingCatalog || _openingDiagram)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: LinearProgressIndicator(),
                    ),
                  if (_statusMessage case final notice?)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Semantics(liveRegion: true, child: Text(notice)),
                    ),
                  for (final item in _searchResults)
                    ListTile(
                      title: Text(item.title),
                      subtitle: Text(item.subject),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: enabled ? () => _openDiagram(item) : null,
                    ),
                  const SizedBox(height: 16),
                  if (selected != null)
                    StatusPill(
                      _downloadedCount == _packSize && _packSize > 0
                          ? 'Class ${selected.grade} packs synced · Ready offline'
                          : '$_downloadedCount of $_packSize diagrams downloaded',
                      icon: _downloadedCount == _packSize && _packSize > 0
                          ? Icons.check_circle_outline
                          : Icons.downloading,
                      success: _downloadedCount == _packSize && _packSize > 0,
                    ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed:
                        enabled && (_catalogIndex?.entries.isNotEmpty ?? false)
                        ? _showPackSetup
                        : null,
                    icon: const Icon(Icons.school_outlined),
                    label: Text(
                      selected == null
                          ? 'Choose class and subjects'
                          : 'Class ${selected.grade} · ${selected.subjects.join(', ')}',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          onPressed: enabled && _catalogRepository != null
                              ? _showProfile
                              : null,
                          icon: const Icon(Icons.person_outline),
                          label: const Text('Preferences'),
                        ),
                      ),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: enabled ? _loadCatalog : null,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Refresh catalogue'),
                        ),
                      ),
                    ],
                  ),
                  FutureBuilder<bool>(
                    future: _speech.ready,
                    builder: (context, snapshot) => snapshot.data == false
                        ? const Text(
                            'Install an offline English voice in Android settings for spoken feedback.',
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
