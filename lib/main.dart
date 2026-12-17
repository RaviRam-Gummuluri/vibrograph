import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image_picker/image_picker.dart';

import 'explore.dart';
import 'diagram.dart';
import 'diagram_library.dart';
import 'import_diagram.dart';
import 'vision_labels.dart';

const _failure = 'Something went wrong. Please try again';
const _detailed = 'This diagram may be too detailed';

void main() => runApp(const VibroGraph());

class VibroGraph extends StatelessWidget {
  const VibroGraph({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'VibroGraph',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff18574b)),
      useMaterial3: true,
    ),
    home: const _Home(),
  );
}

class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  static const _pdf = MethodChannel('vibrograph/pdf');
  final _picker = ImagePicker();
  final _tts = FlutterTts();
  final _library = DiagramLibrary();
  late final Future<void> _voice;
  bool _busy = false;
  String? _status;
  String? _modelStatus;
  bool _useVision = true;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    _voice = _configureVoice();
    _busy = true;
    unawaited(_recoverUpload());
    unawaited(_checkModel());
  }

  Future<void> _checkModel() async {
    try {
      final status = await visionStatus();
      if (mounted && status != null) setState(() => _modelStatus = status);
    } on PlatformException catch (error) {
      debugPrint('Vision is unavailable: ${error.code}');
    } on MissingPluginException {
      debugPrint('This build does not have the vision runtime.');
    }
  }

  Future<void> _downloadModel() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    unawaited(_say('Downloading the vision model. You can keep exploring.'));
    try {
      await downloadVisionModel();
      await _checkModel();
      if (mounted && ModalRoute.of(context)?.isCurrent == true && !_busy) {
        _show('Vision model ready for offline use');
      }
    } on PlatformException catch (error) {
      debugPrint('Model download failed: ${error.code}');
      if (mounted && ModalRoute.of(context)?.isCurrent == true && !_busy) {
        _show('Model download failed. Scan and upload are still available.');
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _configureVoice() async {
    try {
      await selectOfflineEnglishVoice(_tts);
      await _tts.setSpeechRate(0.45);
    } on PlatformException catch (error) {
      debugPrint('Speech initialization failed: ${error.code}');
    }
  }

  Future<void> _say(String message, {bool queue = false}) async {
    await _voice;
    if (!mounted) return;
    try {
      await _tts.setQueueMode(queue ? 1 : 0);
      await _tts.speak(message);
    } on PlatformException catch (error) {
      debugPrint('Speech failed: ${error.code}');
    }
  }

  void _show(String message, {bool queue = false}) {
    if (!mounted) return;
    setState(() => _status = message);
    unawaited(_say(message, queue: queue));
  }

  Future<void> _recoverUpload() async {
    try {
      final lost = await _picker.retrieveLostData();
      if (!mounted || lost.isEmpty) return;
      if (lost.exception != null) throw lost.exception!;
      final files = lost.files;
      if (files != null && files.isNotEmpty) {
        _show('Image selected');
        await _process(files.first.readAsBytes);
      }
    } catch (error) {
      debugPrint('Upload recovery failed: $error');
      _show(_failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose({required bool scan}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      if (scan) {
        final scanner = DocumentScanner(
          options: DocumentScannerOptions(
            documentFormats: const {DocumentFormat.jpeg},
            mode: ScannerMode.base,
            pageLimit: 1,
            isGalleryImport: false,
          ),
        );
        try {
          final result = await scanner.scanDocument();
          final images = result.images;
          if (images == null || images.isEmpty) {
            _show('Scan cancelled');
            return;
          }
          await _process(XFile(images.first).readAsBytes);
        } finally {
          await scanner.close();
        }
      } else {
        final file = await _picker.pickImage(source: ImageSource.gallery);
        if (file == null) {
          _show('No image selected');
          return;
        }
        _show('Image selected');
        await _process(file.readAsBytes, queue: true);
      }
    } on PlatformException catch (error) {
      debugPrint('Diagram import failed: ${error.code}');
      final description = '${error.code} ${error.message}'.toLowerCase();
      _show(
        scan && description.contains('cancel') ? 'Scan cancelled' : _failure,
      );
    } catch (error) {
      debugPrint('Diagram import failed: $error');
      _show(_failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _process(
    Future<Uint8List> Function() read, {
    bool queue = false,
  }) async {
    if (!mounted) return;
    _show('Processing your diagram', queue: queue);
    final diagram = await importDiagram(
      await read(),
      useVision: _useVision && _modelStatus == 'ready',
      onVisionStart: () =>
          _show('Identifying parts with the vision model', queue: true),
      onVisionVerify: () =>
          _show('Checking labels against the contours', queue: true),
    );
    if (!mounted) return;
    if (diagram.count == 0) {
      if (diagram.tooDetailed) await _say(_detailed, queue: true);
      _show(
        [
          'I could not find any closed contours',
          if (diagram.visionNote case final note?) note,
          'Try another image',
        ].join('. '),
        queue: diagram.tooDetailed,
      );
      return;
    }
    await _openDiagram(diagram);
  }

  Future<void> _openDiagram(Diagram diagram, {String? title}) async {
    if (!mounted) return;
    final ready =
        'Diagram ready, ${diagram.count} '
        '${diagram.count == 1 ? 'region' : 'regions'}';
    final remaining =
        diagram.count - diagram.labels.length - diagram.suggestions.length;
    final summary = remaining == 0
        ? ready
        : '$ready. $remaining ${remaining == 1 ? 'part' : 'parts'} unidentified';
    final notices = [
      if (diagram.tooDetailed) _detailed,
      if (diagram.visionNote case final note?) note,
      if (remaining > 0 && _modelStatus == 'missing')
        'Download the vision model on the home screen, then import again for AI naming.',
    ];
    unawaited(_say([summary, ...notices].join('. '), queue: true));
    setState(() => _status = null);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExploreScreen(
          diagram: diagram,
          title: title,
          description: summary,
          warning: notices.isEmpty ? null : notices.join('. '),
          speak: _say,
          save: title == null ? (name) => _library.save(name, diagram) : null,
          stopSpeech: () async {
            await _tts.stop();
          },
        ),
      ),
    );
  }

  Future<void> _openLibrary() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final entries = await _library.entries();
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) {
            return Scaffold(
              appBar: AppBar(title: const Text('Saved diagrams')),
              body: entries.isEmpty
                  ? const Center(
                      child: Text('Saved diagrams will appear here.'),
                    )
                  : ListView.builder(
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final file = entries[index];
                        return ListTile(
                          title: Text(_library.titleOf(file)),
                          leading: const Icon(Icons.bookmark_outline),
                          onTap: () async {
                            try {
                              final saved = await _library.read(file);
                              if (context.mounted) {
                                await _openDiagram(
                                  saved.diagram,
                                  title: saved.title,
                                );
                              }
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Could not open this diagram',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                        );
                      },
                    ),
            );
          },
        ),
      );
    } catch (_) {
      _show('Could not open your saved diagrams');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openExample() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _process(
        () async => Uint8List.sublistView(
          await rootBundle.load('test/fixtures/labelled-cell-page.png'),
        ),
      );
    } catch (_) {
      _show(_failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPdf() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final count = await _pdf.invokeMethod<int>('pick');
      if (!mounted || count == null || count < 1) return;
      final page = count == 1
          ? 0
          : await Navigator.of(context).push<int>(
              MaterialPageRoute(
                builder: (context) => Scaffold(
                  appBar: AppBar(title: Text('Choose a page · $count pages')),
                  body: ListView.builder(
                    itemCount: count,
                    itemBuilder: (context, index) => ListTile(
                      title: Text('Page ${index + 1}'),
                      onTap: () => Navigator.pop(context, index),
                    ),
                  ),
                ),
              ),
            );
      if (page == null) return;
      await _process(() async {
        final bytes = await _pdf.invokeMethod<Uint8List>('render', {
          'index': page,
        });
        if (bytes == null) throw const FormatException('Unable to render page');
        return bytes;
      });
    } catch (_) {
      _show('Could not open this PDF page');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('VibroGraph')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(24),
            shrinkWrap: true,
            children: [
              Text(
                'Explore a diagram by touch',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 32),
              FilledButton.icon(
                onPressed: _busy ? null : () => _choose(scan: true),
                icon: const Icon(Icons.document_scanner_outlined),
                label: const Text('Scan'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 76)),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _choose(scan: false),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Upload'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 76)),
              ),
              if (_modelStatus == 'missing')
                TextButton(
                  onPressed: _busy || _downloading ? null : _downloadModel,
                  child: Text(
                    _downloading
                        ? 'Downloading the vision model…'
                        : 'Download optional vision model (407 MB)',
                  ),
                ),
              if (_modelStatus == 'ready')
                SwitchListTile(
                  title: const Text('Suggest names with AI'),
                  subtitle: const Text('Experimental · runs on this phone'),
                  value: _useVision,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _useVision = value),
                ),
              const Divider(height: 36),
              ListTile(
                onTap: _busy ? null : _openPdf,
                leading: const Icon(Icons.picture_as_pdf_outlined),
                title: const Text('Open a PDF page'),
              ),
              ListTile(
                onTap: _busy ? null : _openLibrary,
                leading: const Icon(Icons.bookmarks_outlined),
                title: const Text('Saved diagrams'),
              ),
              ListTile(
                onTap: _busy ? null : _openExample,
                leading: const Icon(Icons.school_outlined),
                title: const Text('Try an animal cell'),
              ),
              if (_status != null) ...[
                const SizedBox(height: 24),
                if (_status == 'Processing your diagram' ||
                    _status == 'Identifying parts with the vision model' ||
                    _status == 'Checking labels against the contours') ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                ],
                Text(_status!),
              ],
            ],
          ),
        ),
      ),
    ),
  );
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
