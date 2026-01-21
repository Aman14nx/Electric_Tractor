import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_libserialport/flutter_libserialport.dart';

enum ZigmoButton { one, two, three, four, unknown }

class ZigmoEvent {
  final ZigmoButton button;
  ZigmoEvent(this.button);
}

class ZigmoService {
  ZigmoService._();
  static final ZigmoService instance = ZigmoService._();

  // ---- Public signals / state ----
  final ValueNotifier<bool> isConnected = ValueNotifier(false);
  String? get portName => _port?.name;
  int? get baudRate => _portCfg?.baudRate;

  final _controller = StreamController<ZigmoEvent>.broadcast();
  Stream<ZigmoEvent> get events => _controller.stream;

  SerialPort? _port;
  SerialPortReader? _reader;
  SerialPortConfig? _portCfg;

  // ---- Simple frame decoder state (binary) ----
  // We’ll treat 0xFE as “end of frame”, and interpret the last non-0xFE byte.
  final List<int> _frame = [];
  static const int _FRAME_END = 0xFE;

  // Adjust this mapping once we confirm codes for each button.
  static const Map<int, ZigmoButton> _codeMap = {
    0xC3: ZigmoButton.one,   // seen in your log → test FOB-1
    0xC7: ZigmoButton.two,   // seen in your log → test FOB-2
    // add as you discover:
    0xC9: ZigmoButton.three,
    0xCB: ZigmoButton.four,
  };

  /// Start listening to the ZIGMO serial device.
  /// Example:
  ///   ZigmoService.instance.start(preferredPortName: 'COM3', baud: 152000);
  bool start({String? preferredPortName, int baud = 152000}) {
    stop(); // ensure clean slate

    // Choose a port
    final ports = SerialPort.availablePorts;
    if (ports.isEmpty) {
      debugPrint('⚠️ ZIGMO: no serial ports found.');
      isConnected.value = false;
      return false;
    }

    String? chosen;
    if (preferredPortName != null && ports.contains(preferredPortName)) {
      chosen = preferredPortName;
    } else {
      chosen = ports.first;
      debugPrint('ℹ️ ZIGMO: preferred "$preferredPortName" not found; using "$chosen".');
    }

    // Open
    final p = SerialPort(chosen!);
    if (!p.openReadWrite()) {
      debugPrint('❌ ZIGMO: failed to open $chosen (busy / no permission).');
      p.dispose();
      isConnected.value = false;
      return false;
    }

    // Configure
    final cfg = SerialPortConfig()
      ..baudRate = baud
      ..bits = 8
      ..stopBits = 1
      ..parity = SerialPortParity.none;
    try {
      p.config = cfg;
    } catch (e) {
      debugPrint('❌ ZIGMO: $chosen rejected baud=$baud ($e)');
      try { p.close(); } catch (_) {}
      p.dispose();
      isConnected.value = false;
      return false;
    }

    // Reader
    final reader = SerialPortReader(p, timeout: 100);
    reader.stream.listen(
      _onData,
      onError: (e, st) => debugPrint('ZIGMO read error: $e'),
      onDone: () {
        isConnected.value = false;
        debugPrint('ℹ️ ZIGMO: reader closed.');
      },
    );

    _port = p;
    _reader = reader;
    _portCfg = cfg;
    isConnected.value = true;

    debugPrint('🔌 ZIGMO connected on $chosen @ ${_portCfg!.baudRate} baud');
    return true;
  }

  // ---- Binary frame parser with 0xFE terminator ----
  void _onData(Uint8List chunk) {
    // Log raw for visibility
    final hex = chunk.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
    final ascii = String.fromCharCodes(chunk.where((b) => b >= 32 && b <= 126));
    debugPrint('🔹 ZIGMO RX [${chunk.length} bytes] HEX: $hex   ASCII: "$ascii"');

    for (final b in chunk) {
      if (b == _FRAME_END) {
        // End of frame → interpret
        _interpretFrame(_frame);
        _frame.clear();
      } else {
        _frame.add(b);
      }
    }
    // (If frames don't end with FE, we’ll keep buffering.)
  }

  void _interpretFrame(List<int> frame) {
    if (frame.isEmpty) return;
    // Heuristic: use the last byte as the event code.
    final int code = frame.last;

    final btn = _codeMap[code] ?? ZigmoButton.unknown;
    debugPrint('👉 ZIGMO FRAME: ${frame.map((e)=>e.toRadixString(16).padLeft(2,'0')).join(' ')}  '
        'code=0x${code.toRadixString(16)} → $btn');

    _controller.add(ZigmoEvent(btn));
  }

  /// Stop and release the serial port.
  void stop() {
    _reader?.close();
    _reader = null;
    try { _port?.close(); } catch (_) {}
    _port?.dispose();
    _port = null;
    _portCfg = null;
    isConnected.value = false;
  }
}
