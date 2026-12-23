import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'diagram.dart';
import 'region_haptics.dart';
import '../platform/student_haptics.dart';
import '../ui/student_theme.dart';
import '../ui/student_widgets.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({
    required this.diagram,
    required this.speak,
    required this.stopSpeech,
    this.warning,
    this.title,
    this.contextLabel,
    super.key,
  });

  final Diagram diagram;
  final String? warning;
  final String? title;
  final String? contextLabel;
  final Future<void> Function(String) speak;
  final Future<void> Function() stopSpeech;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen>
    with WidgetsBindingObserver {
  static const _dwell = Duration(milliseconds: 550);
  final _contacts = <int, Offset>{};
  final _clock = Stopwatch()..start();
  ui.Image? _preview;
  Uint8List? _depthBands;
  RegionPulse? _activePulse;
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
  int? _target;
  int? _lastRegion;
  int _depth = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final map = widget.diagram;
    unawaited(
      compute(calculateRegionDepthBands, map).then((bands) {
        if (mounted) _depthBands = bands;
      }),
    );
    final image = map.originalImage;
    if (image != null) {
      unawaited(_loadOriginal(image));
    } else {
      _loadMaskPreview();
    }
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

  Future<void> _playHaptics(int hit, int depth, int previousHit) async {
    try {
      if (hit > 0) {
        final pulse = pulseForRegion(hit, depth);
        if (_activePulse != pulse) {
          _activePulse = pulse;
          await StudentHaptics.playRegion(pulse);
        }
      } else {
        _activePulse = null;
        if (previousHit.sign != hit.sign) {
          await StudentHaptics.setBoundaryBuzz(hit < 0);
        }
      }
    } on PlatformException catch (error) {
      debugPrint('Haptics failed: ${error.code}');
    }
  }

  void _setHit(int hit, [Offset? position, int depth = 0]) {
    final previousHit = _hit;
    if (previousHit != hit || _depth != depth) {
      void updateHit() {
        _hit = hit;
        _depth = depth;
        if (hit > 0) _lastRegion = hit;
      }

      if (mounted && !_leaving) {
        setState(updateHit);
      } else {
        updateHit();
      }
    }
    unawaited(_playHaptics(hit, depth, previousHit));
    if (previousHit == hit &&
        (position == null ||
            _dwellTimer?.isActive != true ||
            (position - _dwellPosition!).distance < 8)) {
      return;
    }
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
    _setHit(map.hit(x, y), position, _depthBands?[y * map.width + x] ?? 0);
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
                                'Find ${diagram.nameOf(id)}. ${_partDetails(id, includeDescription: false)}',
                              ),
                            );
                          },
                        )
                      : null,
                  onTap: () => unawaited(
                    widget.speak('${diagram.nameOf(id)}. ${_partDetails(id)}'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _partDetails(int id, {bool includeDescription = true}) {
    final diagram = widget.diagram;
    if (includeDescription && (diagram.descriptions[id]?.isNotEmpty ?? false)) {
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
    return '${positions[row * 3 + column]}.';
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
  Widget build(BuildContext context) {
    final id = _lastRegion;
    final name = id == null ? 'Explore by touch' : widget.diagram.nameOf(id);
    final pulse = _hit < 0
        ? 'Boundary buzz'
        : _hit == 0
        ? 'Touch to explore'
        : _depth == 2
        ? 'Center pulse'
        : _depth == 1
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
