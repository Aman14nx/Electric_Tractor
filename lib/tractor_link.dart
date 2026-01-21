// lib/tractor_link.dart
import 'dart:async';
import 'package:flutter/foundation.dart';

/// Control packet from UI -> tractor.
/// This matches what RightBody is publishing.
@immutable
class TractorControl {
  final int tsMs; // timestamp (ms since epoch)

  /// UI/controller connection (joystick present)
  final bool connected;

  /// Emergency stop flag
  final bool eStop;

  /// Mode string (Field/Road/etc)
  final String mode;

  /// Target speed preset (mph) from UI (0..8)
  final double speedTargetMph;

  /// Raw axes (after deadzone/invert) coming from your GamepadService
  final double axisLX;
  final double axisLY;
  final double axisRX;
  final double axisRY;

  const TractorControl({
    required this.tsMs,
    required this.connected,
    required this.eStop,
    required this.mode,
    required this.speedTargetMph,
    required this.axisLX,
    required this.axisLY,
    required this.axisRX,
    required this.axisRY,
  });

  Map<String, dynamic> toJson() => {
        'tsMs': tsMs,
        'connected': connected,
        'eStop': eStop,
        'mode': mode,
        'speedTargetMph': speedTargetMph,
        'axisLX': axisLX,
        'axisLY': axisLY,
        'axisRX': axisRX,
        'axisRY': axisRY,
      };

  @override
  String toString() =>
      'TractorControl(tsMs=$tsMs, connected=$connected, eStop=$eStop, mode=$mode, speedTargetMph=$speedTargetMph, '
      'LX=$axisLX, LY=$axisLY, RX=$axisRX, RY=$axisRY)';
}

/// Minimal bridge now:
/// - exposes connection state as ValueListenable<bool>
/// - allows UI to publish control packets
/// Later: plug MQTT/Serial/UDP here without touching UI.
class TractorLink {
  TractorLink._();
  static final TractorLink instance = TractorLink._();

  /// ✅ ValueListenable<bool> required by ValueListenableBuilder
  final ValueNotifier<bool> isConnected = ValueNotifier<bool>(false);

  /// Debug: last published control
  final ValueNotifier<TractorControl?> lastControl =
      ValueNotifier<TractorControl?>(null);

  final StreamController<TractorControl> _outgoing =
      StreamController<TractorControl>.broadcast();

  Stream<TractorControl> get outgoing => _outgoing.stream;

  /// Call when your real transport connects/disconnects
  void setConnected(bool v) => isConnected.value = v;

  /// UI calls this to "send" control to tractor.
  void publishControl(TractorControl control) {
    lastControl.value = control;
    _outgoing.add(control);

    // Optional: auto-mark connected when we start sending packets
    // (if you don't want this behavior, delete these 2 lines)
    if (!isConnected.value) isConnected.value = true;

    // Later: send to real transport here
    // ex: mqtt.publish('tractor/control', jsonEncode(control.toJson()));
  }

  Future<void> dispose() async {
    await _outgoing.close();
  }
}
