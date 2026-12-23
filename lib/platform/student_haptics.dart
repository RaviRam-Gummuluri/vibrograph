import 'package:flutter/services.dart';

import '../exploration/region_haptics.dart';

class StudentHaptics {
  static const _channel = MethodChannel('vibrograph/haptics');

  static Future<void> setBoundaryBuzz(bool enabled) =>
      _channel.invokeMethod<void>('mode', enabled ? -1 : 0);

  static Future<void> playRegion(RegionPulse pulse) =>
      _channel.invokeMethod<void>('region', {
        'cadenceMs': pulse.cadenceMs,
        'amplitude': pulse.amplitude,
      });

  static Future<void> testMotor() => _channel.invokeMethod<void>('test');
}
