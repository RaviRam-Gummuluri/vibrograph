import 'dart:typed_data';

import 'diagram.dart';

typedef Pulse = ({int cadenceMs, int amplitude});

Pulse regionPulse(int region, int depth) => (cadenceMs: 370, amplitude: 85);

Uint8List regionDepthBands(Diagram map) => Uint8List(map.regions.length);