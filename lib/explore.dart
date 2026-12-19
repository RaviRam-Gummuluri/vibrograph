import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'diagram.dart';
import 'region_haptics.dart';
import 'student/design.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({
    required this.diagram,
    required this.description,
    required this.speak,
    required this.stopSpeech,
    this.warning,
    this.title,
    this.save,
    this.contextLabel,
    this.studentDesign = false,
    super.key,
  });

  final Diagram diagram;
  final String description;
  final String? warning;
  final String? title;
  final Future<void> Function(String)? save;
  final String? contextLabel;
  final bool studentDesign;
  final Future<void> Function(String) speak;
  final Future<void> Function() stopSpeech;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('vibrograph/haptics');
  static const _dwell = Duration(milliseconds: 550);
  final _contacts = <int, Offset>{};
  final _clock = Stopwatch()..start();
  ui.Image? _preview;
  Uint8List? _bands;
  Pulse? _pulse;
  Timer? _dwellTimer;
  Offset? _dwellPosition;
  int _hit = 0;
  int _started = 0;
  int? _lastTwoFingerTap;
  ({int time, int region, Offset point})? _lastPartTap;
  int _contactCount = 0;
  int _initialHit = 0;
  bool _moved = false;
  bool _leaving = false;
  bool _saving = false;
  bool _saved = false;
  int? _target;
  int? _lastRegion;
  int _visualHit = 0;
  int _visualDepth = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final map = widget.diagram;
    if (map.originalImage != null) {
      unawaited(
        compute(regionDepthBands, map).then((bands) {
          if (mounted) _bands = bands;
        }),
      );
      unawaited(_loadOriginal(map.originalImage!));
      return;
    }
    _loadMaskPreview();
  }

  Future<void> _loadOriginal(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final frame = await codec.getNextFrame();
        _setPreview(frame.image);
      } finally {
        codec.dispose();
      }
    } catch (error) {
      debugPrint('Could not display diagram image: $error');
    }
  }

  void _setPreview(ui.Image preview) {
    if (mounted) {
      setState(() => _preview = preview);
    } else {
      preview.dispose();
    }
  }

  void _loadMaskPreview() {
    final map = widget.diagram;
    final pixels = Uint8List(map.lines.length * 4);
    for (var i = 0; i < map.lines.length; i++) {
      final color = map.lines[i] != 0
          ? 0x183935
          : map.regions[i] != 0
          ? 0xcdebe2
          : 0xffffff;
      final p = i * 4;
      pixels[p] = (color >> 16) & 255;
      pixels[p + 1] = (color >> 8) & 255;
      pixels[p + 2] = color & 255;
      pixels[p + 3] = 255;
    }
    ui.decodeImageFromPixels(
      pixels,
      map.width,
      map.height,
      ui.PixelFormat.rgba8888,
      _setPreview,
    );
  }

  Future<void> _vibrate(int mode) async {
    try {
      await _channel.invokeMethod<void>('mode', mode);
    } on PlatformException catch (error) {
      debugPrint('Haptics failed: ${error.code}');
    }
  }

  Future<void> _vibrateRegion(Pulse pulse) async {
    try {
      await _channel.invokeMethod<void>('region', {
        'cadenceMs': pulse.cadenceMs,
        'amplitude': pulse.amplitude,
      });
    } on PlatformException catch (error) {
      debugPrint('Region haptics failed: ${error.code}');
    }
  }

  void _setHit(int hit, [Offset? position, int depth = 0]) {
    if (widget.studentDesign &&
        (_visualHit != hit || _visualDepth != depth) &&
        mounted &&
        !_leaving) {
      setState(() {
        _visualHit = hit;
        _visualDepth = depth;
        if (hit > 0) _lastRegion = hit;
      });
    }
    final sameRegion = _hit == hit;
    final previousMode = _hit.sign;
    if (hit > 0 && widget.diagram.originalImage != null) {
      final pulse = regionPulse(hit, depth);
      if (_pulse != pulse) {
        _pulse = pulse;
        unawaited(_vibrateRegion(pulse));
      }
    } else {
      _pulse = null;
      if (previousMode != hit.sign) unawaited(_vibrate(hit.sign));
    }
    if (sameRegion &&
        (position == null ||
            _dwellTimer?.isActive != true ||
            (position - _dwellPosition!).distance < 8)) {
      return;
    }
    _hit = hit;
    _dwellTimer?.cancel();
    _dwellPosition = position;
    if (hit > 0) {
      _dwellTimer = Timer(_dwell, () => _describeHit(hit));
    }
  }

  void _describeHit(int hit) {
    final name = widget.diagram.nameOf(hit);
    if (_target == hit && mounted) {
      setState(() => _target = null);
      unawaited(widget.speak('You found $name. ${_partDetails(hit)}'));
      return;
    }
    unawaited(widget.speak(name));
  }

  void _track(Offset position, Rect imageRect) {
    if (!imageRect.contains(position)) {
      _setHit(0);
      return;
    }
    final map = widget.diagram;
    final x = ((position.dx - imageRect.left) * map.width / imageRect.width)
        .floor();
    final y = ((position.dy - imageRect.top) * map.height / imageRect.height)
        .floor();
    _setHit(map.hit(x, y), position, _bands?[y * map.width + x] ?? 0);
  }

  void _down(PointerDownEvent event, Rect imageRect) {
    if (_contacts.isEmpty) {
      _started = _clock.elapsedMilliseconds;
      _contactCount = 0;
      _moved = false;
    }
    _contacts[event.pointer] = event.localPosition;
    _contactCount++;
    if (_contacts.length == 1) {
      _track(event.localPosition, imageRect);
      _initialHit = _hit;
    }
  }

  void _move(PointerMoveEvent event, Rect imageRect) {
    final origin = _contacts[event.pointer];
    if (origin == null) return;
    if ((event.localPosition - origin).distance > 18) _moved = true;
    if (_contacts.keys.first == event.pointer) {
      _track(event.localPosition, imageRect);
    }
  }

  void _up(PointerEvent event, {bool cancelled = false}) {
    final wasPrimary =
        _contacts.isNotEmpty && _contacts.keys.first == event.pointer;
    final origin = _contacts.remove(event.pointer);
    if (origin == null) return;
    final tappedRegion = _hit;
    if ((event.localPosition - origin).distance > 18) _moved = true;
    if (wasPrimary || cancelled) _setHit(0);
    if (cancelled) _moved = true;
    if (_contacts.isNotEmpty) return;
    final now = _clock.elapsedMilliseconds;
    if (!_moved &&
        _contactCount == 1 &&
        tappedRegion > 0 &&
        _initialHit == tappedRegion &&
        now - _started < 260) {
      final last = _lastPartTap;
      if (last != null &&
          last.region == tappedRegion &&
          (last.point - origin).distance <= 32 &&
          _started - last.time < 400) {
        _lastPartTap = null;
        unawaited(
          widget.speak(
            '${widget.diagram.nameOf(tappedRegion)}. ${_partDetails(tappedRegion)}',
          ),
        );
      } else {
        _lastPartTap = (time: now, region: tappedRegion, point: origin);
      }
    } else {
      _lastPartTap = null;
    }
    if (!_moved && _contactCount == 2 && now - _started < 260) {
      final last = _lastTwoFingerTap;
      if (last != null && _started - last < 400) {
        _goHome();
      } else {
        _lastTwoFingerTap = now;
      }
    } else {
      _lastTwoFingerTap = null;
    }
  }

  void _stop() {
    _contacts.clear();
    _lastTwoFingerTap = null;
    _lastPartTap = null;
    _setHit(0);
  }

  void _goHome() {
    if (_leaving) return;
    _leaving = true;
    _stop();
    Navigator.of(context).pop();
  }

  void _showRegions() {
    _stop();
    final diagram = widget.diagram;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView(
            children: [
              const ListTile(title: Text('Parts and positions')),
              for (var id = 1; id <= diagram.count; id++)
                ListTile(
                  title: Text(diagram.nameOf(id)),
                  subtitle: Text(_partDetails(id)),
                  trailing: diagram.labels.containsKey(id)
                      ? IconButton(
                          tooltip: 'Find ${diagram.nameOf(id)} by touch',
                          icon: const Icon(Icons.touch_app_outlined),
                          onPressed: () {
                            Navigator.of(context).pop();
                            setState(() => _target = id);
                            unawaited(
                              widget.speak(
                                'Find ${diagram.nameOf(id)}. ${_partDetails(id, includeFact: false)}',
                              ),
                            );
                          },
                        )
                      : null,
                  onTap: () => unawaited(
                    widget.speak('${diagram.nameOf(id)}. ${_partDetails(id)}'),
                  ),
                ),
              if (diagram.printedLabels.isNotEmpty) ...[
                const Divider(),
                const ListTile(
                  title: Text('Printed text'),
                  subtitle: Text(
                    'Read from the image. Some text may have no matched part.',
                  ),
                ),
                for (final label in diagram.printedLabels)
                  ListTile(
                    title: Text(label),
                    onTap: () =>
                        unawaited(widget.speak('Printed text: $label')),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _partDetails(int id, {bool includeFact = true}) {
    final diagram = widget.diagram;
    if (includeFact && (diagram.descriptions[id]?.isNotEmpty ?? false)) {
      return diagram.descriptions[id]!;
    }
    final center = diagram.centers[id - 1];
    final column = center.x * 3 ~/ diagram.width;
    final row = center.y * 3 ~/ diagram.height;
    const positions = [
      'Upper left',
      'Top center',
      'Upper right',
      'Left of center',
      'Center',
      'Right of center',
      'Lower left',
      'Bottom center',
      'Lower right',
    ];
    const glossary = {
      'nucleus': 'The nucleus contains most of the cell’s DNA.',
      'cytoplasm':
          'The cytoplasm is the material inside a cell outside its nucleus.',
      'cell membrane':
          'The cell membrane controls what enters and leaves the cell.',
    };
    final fact = includeFact
        ? glossary[diagram.labels[id]?.toLowerCase()]
        : null;
    return '${positions[row * 3 + column]}.${fact == null ? '' : ' $fact'}';
  }

  Future<void> _saveDiagram() async {
    final save = widget.save;
    if (save == null || _saving || _saved) return;
    _stop();
    var entered = '';
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save diagram'),
        content: TextField(
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Diagram name'),
          onChanged: (value) => entered = value,
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, entered),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || title == null) return;
    setState(() => _saving = true);
    var message = 'Diagram saved';
    try {
      await save(title.trim().isEmpty ? 'Untitled diagram' : title.trim());
      _saved = true;
    } catch (_) {
      message = 'Could not save diagram';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    unawaited(widget.speak(message));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _leaving = true;
    _stop();
    unawaited(widget.stopSpeech());
    _preview?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.studentDesign
      ? _studentCanvas(context)
      : Scaffold(
          appBar: AppBar(
            leading: BackButton(onPressed: _goHome),
            title: Text(widget.title ?? 'Explore'),
            actions: [
              if (widget.save != null)
                IconButton(
                  tooltip: _saved ? 'Diagram saved' : 'Save diagram',
                  onPressed: _saved || _saving ? null : _saveDiagram,
                  icon: Icon(
                    _saved ? Icons.bookmark : Icons.bookmark_add_outlined,
                  ),
                ),
              TextButton(onPressed: _showRegions, child: const Text('Regions')),
            ],
          ),
          body: SafeArea(
            minimum: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.description,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (widget.warning case final warning?) Text(warning),
                if (_target case final id?)
                  TextButton(
                    onPressed: () => setState(() => _target = null),
                    child: Text(
                      'Finding ${widget.diagram.nameOf(id)} · Cancel',
                    ),
                  ),
                const Text(
                  'Trace the diagram. Pause for a name, or double-tap a part for its description.',
                ),
                const SizedBox(height: 12),
                Expanded(child: _touchSurface()),
              ],
            ),
          ),
        );

  Widget _studentCanvas(BuildContext context) {
    final id = _lastRegion;
    final name = id == null ? 'Explore by touch' : widget.diagram.nameOf(id);
    final pulse = _visualHit < 0
        ? 'Boundary buzz'
        : _visualHit == 0
        ? 'Touch to explore'
        : _visualDepth == 2
        ? 'Center pulse'
        : _visualDepth == 1
        ? 'Interior pulse'
        : 'Near-edge pulse';
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        leading: BackButton(onPressed: _goHome),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title ?? 'Explore',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (widget.contextLabel != null)
              Text(
                widget.contextLabel!,
                style: Theme.of(context).textTheme.labelMedium,
              ),
          ],
        ),
        actions: [
          IconButton.filled(
            tooltip: 'Replay spoken description',
            style: IconButton.styleFrom(
              backgroundColor: cobalt,
              foregroundColor: Colors.white,
            ),
            onPressed: () => unawaited(
              widget.speak(
                id == null
                    ? 'Trace the diagram. Pause for a name or double tap a part for its description.'
                    : '${widget.diagram.nameOf(id)}. ${_partDetails(id)}',
              ),
            ),
            icon: const Icon(Icons.volume_up_outlined),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(height: 2, thickness: 2),
            if (widget.warning case final warning?)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Text(
                  warning,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            Expanded(child: _touchSurface()),
            Container(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
              decoration: const BoxDecoration(
                color: porcelain,
                border: Border(top: BorderSide(color: cobalt, width: 2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  StatusPill(pulse, icon: Icons.vibration),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 78,
                    child: SingleChildScrollView(
                      child: Text(
                        id == null
                            ? 'Slide a finger over the original image to feel its boundaries. Double-tap a part to hear more.'
                            : _partDetails(id),
                      ),
                    ),
                  ),
                  if (_target case final target?)
                    TextButton(
                      onPressed: () => setState(() => _target = null),
                      child: Text(
                        'Finding ${widget.diagram.nameOf(target)} · Cancel',
                      ),
                    ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _showRegions,
                    icon: const Icon(Icons.list_alt_outlined),
                    label: Text('Regions · ${widget.diagram.count} parts'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _touchSurface() => LayoutBuilder(
    builder: (context, constraints) {
      final map = widget.diagram;
      final space = constraints.biggest;
      final original = map.originalImage == null ? null : _preview;
      final fit = applyBoxFit(
        BoxFit.contain,
        Size(
          (original?.width ?? map.width).toDouble(),
          (original?.height ?? map.height).toDouble(),
        ),
        space,
      );
      final rect = Alignment.center.inscribe(
        fit.destination,
        Offset.zero & space,
      );
      return Semantics(
        label:
            'Diagram. With TalkBack, try dragging with two fingers or open Regions.',
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) => _down(event, rect),
          onPointerMove: (event) => _move(event, rect),
          onPointerUp: _up,
          onPointerCancel: (event) => _up(event, cancelled: true),
          child: CustomPaint(
            size: space,
            painter: _DiagramPainter(map, _preview, rect),
          ),
        ),
      );
    },
  );
}

class _DiagramPainter extends CustomPainter {
  const _DiagramPainter(this.map, this.preview, this.rect);
  final Diagram map;
  final ui.Image? preview;
  final Rect rect;

  @override
  void paint(Canvas canvas, Size size) {
    final image = preview;
    if (image == null || rect.isEmpty) return;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint(),
    );
    if (map.originalImage != null) return;
    final scaleX = rect.width / map.width;
    final scaleY = rect.height / map.height;
    for (var i = 0; i < map.count; i++) {
      final point = map.centers[i];
      final label = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: Color(0xff183935),
            backgroundColor: Color(0xffcdebe2),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        Offset(
          rect.left + (point.x + 0.5) * scaleX - label.width / 2,
          rect.top + (point.y + 0.5) * scaleY - label.height / 2,
        ),
      );
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_DiagramPainter oldDelegate) =>
      oldDelegate.preview != preview || oldDelegate.rect != rect;
}
