import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'explore.dart';
import 'student/catalog.dart';
import 'student/catalogue_screen.dart';
import 'student/design.dart';
import 'student/setup.dart';

void main() => runApp(const StudentApp());

class StudentApp extends StatelessWidget {
  const StudentApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'VibroGraph',
    debugShowCheckedModeBanner: false,
    theme: studentTheme(),
    home: const _StudentHome(),
  );
}

class _StudentHome extends StatefulWidget {
  const _StudentHome();

  @override
  State<_StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<_StudentHome> {
  static const _speech = MethodChannel('vibrograph/student');
  final _tts = FlutterTts();
  final _query = TextEditingController();
  late final Future<bool> _voice;
  StudentCatalog? _catalog;
  CatalogIndex? _index;
  CatalogPreferences? _selected;
  StudentProfile? _profile;
  bool _askedWelcome = false;
  List<CatalogItem> _results = [];
  int _packGeneration = 0;
  int _ready = 0;
  int _total = 0;
  bool _loading = true;
  bool _opening = false;
  bool _listening = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _voice = _configureSpeech();
    unawaited(_load());
  }

  Future<bool> _configureSpeech() async {
    try {
      if (await selectOfflineEnglishVoice(_tts)) {
        await _tts.setSpeechRate(0.45);
        return true;
      }
    } on PlatformException {
      return false;
    }
    return false;
  }

  Future<void> _say(String text) async {
    if (!await _voice || !mounted) return;
    try {
      await _tts.speak(text);
    } on PlatformException {
      // Screen-reader semantics remain available if the system voice fails.
    }
  }

  void _announce(String message) {
    if (!mounted) return;
    setState(() => _notice = message);
    unawaited(_say(message));
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final catalog = _catalog ??= await StudentCatalog.open();
      final index = await catalog.loadIndex();
      final settings = await catalog.readPreferences();
      final profile = await catalog.readProfile();
      if (!mounted) return;
      final valid =
          settings != null &&
          index.items.any(
            (item) =>
                item.grades.contains(settings.grade) &&
                settings.subjects.contains(item.subject),
          );
      setState(() {
        _index = index;
        _profile = profile;
        _selected = valid ? settings : null;
        _results = [];
        _notice = index.current
            ? null
            : 'Could not refresh the catalog. Downloaded diagrams are still available.';
      });
      if (profile != null) unawaited(_setSpeed(profile.speed));
      if (_selected case final selected?) unawaited(_downloadPack(selected));
      if (!_askedWelcome && profile == null && index.items.isNotEmpty) {
        _askedWelcome = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_welcome());
        });
      }
    } catch (_) {
      _announce('Could not open the diagram catalog');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<String?> _recognize() => _speech.invokeMethod<String>('listen');

  Future<void> _setSpeed(double speed) async {
    if (await _voice) await _tts.setSpeechRate(speed);
  }

  Future<void> _welcome() async {
    final profile = await Navigator.of(context).push<StudentProfile>(
      MaterialPageRoute(
        builder: (_) => WelcomeScreen(
          initial: _profile,
          say: _say,
          setSpeed: _setSpeed,
          listen: _recognize,
        ),
      ),
    );
    if (!mounted) return;
    if (profile == null) {
      if (_profile != null) unawaited(_setSpeed(_profile!.speed));
      return;
    }
    setState(() => _profile = profile);
    try {
      await _catalog!.saveProfile(profile);
      await _setSpeed(profile.speed);
    } catch (_) {
      _announce('Could not save your profile');
    }
    if (mounted) await _choosePack();
  }

  Future<void> _choosePack() async {
    final items = _index?.items ?? [];
    if (items.isEmpty) return;
    final settings = await Navigator.of(context).push<CatalogPreferences>(
      MaterialPageRoute(
        builder: (_) => PackSetupScreen(
          items: items,
          initial: _selected,
          listen: _recognize,
        ),
      ),
    );
    if (settings == null || !mounted) return;
    setState(() => _selected = settings);
    _announce(
      'Preparing Class ${settings.grade} ${settings.subjects.join(', ')}',
    );
    unawaited(_downloadPack(settings));
    try {
      await _catalog!.savePreferences(settings);
    } catch (_) {
      _announce('Could not save your pack preference');
    }
  }

  Future<void> _browse() async {
    final catalog = _catalog;
    if (catalog == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (routeContext) => CatalogueScreen(
          items: _index?.items ?? [],
          initial: _selected,
          downloaded: catalog.downloaded,
          open: _open,
          voiceSearch: () {
            Navigator.of(routeContext).pop();
            unawaited(_listen());
          },
        ),
      ),
    );
  }

  List<CatalogItem> _pack(CatalogPreferences settings) => (_index?.items ?? [])
      .where(
        (item) =>
            item.grades.contains(settings.grade) &&
            settings.subjects.contains(item.subject),
      )
      .toList();

  Future<void> _downloadPack(CatalogPreferences settings) async {
    final catalog = _catalog!;
    final items = _pack(settings);
    final generation = ++_packGeneration;
    setState(() {
      _ready = 0;
      _total = items.length;
    });
    for (final item in items) {
      if (!mounted || generation != _packGeneration) return;
      try {
        if (!await catalog.downloaded(item)) await catalog.get(item);
        if (!mounted || generation != _packGeneration) return;
        setState(() => _ready++);
      } catch (_) {
        // Remaining entries stay available to retry individually.
      }
    }
  }

  Future<void> _listen() async {
    if (_listening || _opening) return;
    setState(() => _listening = true);
    try {
      final recognized = await _speech.invokeMethod<String>('listen');
      if (!mounted || recognized == null || recognized.trim().isEmpty) return;
      _query.text = recognized;
      await _search(recognized);
    } on PlatformException {
      _announce('Voice search is unavailable. You can type a diagram name.');
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  Future<void> _search(String query) async {
    if (_opening || query.trim().isEmpty) return;
    final index = _index;
    if (index == null) {
      _announce('The diagram catalog is unavailable');
      return;
    }
    final results = searchCatalog(index.items, query);
    setState(() => _results = results.length > 1 ? results : []);
    if (results.isEmpty) {
      _announce(
        index.current
            ? 'That diagram is not in the catalog'
            : 'That diagram is not in the downloaded catalog. Connect to check again.',
      );
    } else if (results.length == 1) {
      await _open(results.single);
    } else {
      _announce('${results.length} matching diagrams. Choose one below.');
    }
  }

  Future<void> _open(CatalogItem item) async {
    if (_opening) return;
    setState(() => _opening = true);
    _announce('Preparing your image. ${item.title}');
    try {
      final diagram = await _catalog!.get(item);
      if (!mounted) return;
      unawaited(_say('${item.title}. ${diagram.count} parts ready.'));
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ExploreScreen(
            title: item.title,
            diagram: diagram,
            description: '${diagram.count} parts',
            contextLabel: 'Class ${item.grades.join('/')} · ${item.subject}',
            studentDesign: true,
            warning: item.demo ? 'Sample annotation for testing' : null,
            speak: _say,
            stopSpeech: () async {
              await _tts.stop();
            },
          ),
        ),
      );
      if (mounted) setState(() => _notice = null);
    } catch (_) {
      _announce(
        'Could not download ${item.title}. Check your connection and try again.',
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    unawaited(_tts.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final enabled = !_loading && !_opening;
    final voiceActive = _listening;
    return Scaffold(
      appBar: AppBar(
        title: const Text('VibroGraph'),
        leading: const Icon(Icons.vibration, color: cobalt, size: 30),
        actions: [
          OutlinedButton.icon(
            onPressed: enabled ? _browse : null,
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
                        onTap: enabled && !voiceActive ? _listen : null,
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
                                    _opening
                                        ? 'Preparing your diagram'
                                        : voiceActive
                                        ? 'Listening'
                                        : _loading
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
                    controller: _query,
                    enabled: enabled,
                    onSubmitted: _search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      labelText: 'Or type a diagram name',
                      suffixIcon: IconButton(
                        onPressed: enabled ? () => _search(_query.text) : null,
                        tooltip: 'Search',
                        icon: const Icon(Icons.search),
                      ),
                    ),
                  ),
                  if (_loading || _opening)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: LinearProgressIndicator(),
                    ),
                  if (_notice case final notice?)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Semantics(liveRegion: true, child: Text(notice)),
                    ),
                  for (final item in _results)
                    ListTile(
                      title: Text(item.title),
                      subtitle: Text(item.subject),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: enabled ? () => _open(item) : null,
                    ),
                  const SizedBox(height: 16),
                  if (selected != null)
                    StatusPill(
                      _ready == _total && _total > 0
                          ? 'Class ${selected.grade} packs synced · Ready offline'
                          : '$_ready of $_total diagrams downloaded',
                      icon: _ready == _total && _total > 0
                          ? Icons.check_circle_outline
                          : Icons.downloading,
                      success: _ready == _total && _total > 0,
                    ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: enabled && (_index?.items.isNotEmpty ?? false)
                        ? _choosePack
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
                          onPressed: enabled && _catalog != null
                              ? _welcome
                              : null,
                          icon: const Icon(Icons.person_outline),
                          label: const Text('Preferences'),
                        ),
                      ),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: enabled ? _load : null,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Refresh catalogue'),
                        ),
                      ),
                    ],
                  ),
                  FutureBuilder<bool>(
                    future: _voice,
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

/// Selects an installed English voice that can speak without a network.
Future<bool> selectOfflineEnglishVoice(FlutterTts tts) async {
  final voices = await tts.getVoices;
  if (voices is! List) return false;
  for (final voice in voices.whereType<Map>()) {
    final locale = voice['locale'];
    final name = voice['name'];
    if (locale is String &&
        locale.toLowerCase().startsWith('en') &&
        name is String &&
        voice['network_required'].toString() == '0' &&
        !voice['features'].toString().contains('notInstalled')) {
      if (await tts.setVoice({'name': name, 'locale': locale}) == 1) {
        return true;
      }
    }
  }
  return false;
}
