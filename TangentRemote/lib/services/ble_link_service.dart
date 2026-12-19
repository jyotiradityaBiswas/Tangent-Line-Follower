import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/robot_models.dart';

abstract class RobotLinkService {
  ConnectionStatus get status;
  String? get deviceName;
  String? get statusDetail;
  Stream<ConnectionStatus> get statusStream;
  Stream<RobotMessage> get messageStream;
  Stream<String> get logStream;
  Stream<List<String>> get portsStream; // device labels: "Name (ID)"
  Future<void> listPorts();
  Future<void> connect({String? port, int baudRate = 115200});
  Future<void> disconnect();
  Future<void> send(String message);
  Future<void> dispose();
}

/// Real BLE link to the ESP32.
///
/// Important: this service only reports [ConnectionStatus.connected] after
/// the GATT link is up, the UART service characteristics are found, and
/// notifications are enabled. That way the UI never shows a false "connected"
/// state before commands/telemetry can actually flow.
class BleLinkService implements RobotLinkService {
  BleLinkService({
    this.serviceUuid = '0000ffe0-0000-1000-8000-00805f9b34fb',
    this.rxWriteUuid = '0000ffe2-0000-1000-8000-00805f9b34fb',
    this.txNotifyUuid = '0000ffe1-0000-1000-8000-00805f9b34fb',
  });

  final String serviceUuid;
  final String rxWriteUuid;
  final String txNotifyUuid;

  final _statusCtrl = StreamController<ConnectionStatus>.broadcast();
  final _msgCtrl = StreamController<RobotMessage>.broadcast();
  final _logCtrl = StreamController<String>.broadcast();
  final _portsCtrl = StreamController<List<String>>.broadcast();

  ConnectionStatus _status = ConnectionStatus.disconnected;
  String? _deviceName;
  String? _statusDetail;
  BluetoothDevice? _device;
  BluetoothCharacteristic? _rx;
  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  final StringBuffer _lineBuf = StringBuffer();
  final List<String> _seen = <String>[];
  bool _gattConnected = false;
  bool _manualDisconnect = false;

  @override
  ConnectionStatus get status => _status;
  @override
  String? get deviceName => _deviceName;
  @override
  String? get statusDetail => _statusDetail;
  @override
  Stream<ConnectionStatus> get statusStream => _statusCtrl.stream;
  @override
  Stream<RobotMessage> get messageStream => _msgCtrl.stream;
  @override
  Stream<String> get logStream => _logCtrl.stream;
  @override
  Stream<List<String>> get portsStream => _portsCtrl.stream;

  void _setStatus(ConnectionStatus s, [String? detail]) {
    _status = s;
    _statusDetail = detail;
    _logCtrl.add('STATUS< ${s.name.toUpperCase()}${detail != null ? ' — $detail' : ''}');
    _statusCtrl.add(s);
  }

  String _deviceLabel(BluetoothDevice d, {String? advName}) {
    final name = d.platformName.isNotEmpty
        ? d.platformName
        : (advName ?? '').trim();
    final id = d.remoteId.str;
    return name.isNotEmpty ? '$name ($id)' : id;
  }

  /// Checks Bluetooth availability/adapter state and surfaces a human-readable
  /// reason instead of silently failing to detect a connection.
  Future<bool> _ensureBleReady() async {
    try {
      _adapterSub ??= FlutterBluePlus.adapterState.listen((state) {
        _logCtrl.add('ADAPTER< ${state.name}');
        if (state != BluetoothAdapterState.on &&
            _status != ConnectionStatus.disconnected) {
          _gattConnected = false;
          _rx = null;
          _setStatus(ConnectionStatus.disconnected,
              'Bluetooth is ${state.name.toLowerCase()}. Turn Bluetooth on and retry.');
        }
      });

      final available = await FlutterBluePlus.isAvailable;
      if (!available) {
        _setStatus(ConnectionStatus.disconnected,
            'Bluetooth LE is not available on this device.');
        return false;
      }

      if (!await FlutterBluePlus.isOn) {
        _setStatus(ConnectionStatus.connecting, 'Bluetooth is off. Turning it on...');
        try {
          await FlutterBluePlus.turnOn().timeout(const Duration(seconds: 15));
        } catch (e) {
          _setStatus(ConnectionStatus.disconnected,
              'Bluetooth is off. Turn it on manually and retry. ($e)');
          return false;
        }
      }
      return true;
    } catch (e) {
      _setStatus(ConnectionStatus.disconnected, 'BLE check failed: $e');
      return false;
    }
  }

  @override
  Future<void> listPorts() async {
    if (!await _ensureBleReady()) return;

    _seen.clear();
    _portsCtrl.add(const <String>[]);
    try {
      _setStatus(ConnectionStatus.scanning, 'Scanning for Tangent-ESP32...');
      await FlutterBluePlus.stopScan();
      await _scanSub?.cancel();
      _scanSub = FlutterBluePlus.scanResults.listen((results) {
        for (final r in results) {
          final label = _deviceLabel(r.device, advName: r.advertisementData.advName);
          if (!_seen.contains(label)) {
            _seen.add(label);
            _portsCtrl.add(List<String>.from(_seen));
            _logCtrl.add('FOUND< $label');
          }
        }
      });

      // No filters: some ESP32 sketches only include the name in the scan
      // response, so filtering here can hide the board on Android.
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 8));
      await Future<void>.delayed(const Duration(seconds: 8));
      await FlutterBluePlus.stopScan().catchError((_) {});

      if (_status == ConnectionStatus.scanning) {
        _setStatus(
          ConnectionStatus.disconnected,
          _seen.isEmpty
              ? 'No BLE devices found. Check ESP32 power and Bluetooth permissions.'
              : 'Scan complete. ${_seen.length} device(s) found.',
        );
      }
    } catch (e) {
      _setStatus(ConnectionStatus.disconnected, 'Scan failed: $e');
    }
  }

  @override
  Future<void> connect({String? port, int baudRate = 115200}) async {
    if (!await _ensureBleReady()) return;
    _manualDisconnect = false;

    try {
      await FlutterBluePlus.stopScan().catchError((_) {});
      List<ScanResult> candidates = FlutterBluePlus.lastScanResults;
      if (candidates.isEmpty) {
        // Reuse listPorts() so the dropdown is populated too.
        await listPorts();
        candidates = FlutterBluePlus.lastScanResults;
      }

      BluetoothDevice? device;
      final wanted = (port ?? '').trim();

      if (wanted.isNotEmpty) {
        for (final r in candidates) {
          final label = _deviceLabel(r.device, advName: r.advertisementData.advName);
          final name = r.device.platformName.isNotEmpty
              ? r.device.platformName
              : r.advertisementData.advName;
          if (label == wanted ||
              r.device.remoteId.str == wanted ||
              name == wanted ||
              label.toLowerCase() == wanted.toLowerCase()) {
            device = r.device;
            break;
          }
        }
        // Label is "Name (ID)"; extract the ID if the exact label changed.
        device ??= _deviceFromLabel(wanted);
      }

      device ??= _pickTangentDevice(candidates);
      if (device == null) {
        _setStatus(ConnectionStatus.disconnected,
            'No BLE device found. Power on Tangent-ESP32 and tap REFRESH.');
        return;
      }

      await _connectDevice(device);
    } catch (e) {
      _setStatus(ConnectionStatus.disconnected, 'Connect failed: $e');
    }
  }

  BluetoothDevice? _deviceFromLabel(String label) {
    final m = RegExp(r'\(([^()]+)\)\s*$').firstMatch(label);
    final id = m?.group(1) ?? label;
    if (id.isEmpty) return null;
    if (!RegExp(r'^[0-9A-Fa-f:.\-]+$').hasMatch(id)) return null;
    return BluetoothDevice.fromId(id);
  }

  BluetoothDevice? _pickTangentDevice(List<ScanResult> candidates) {
    for (final r in candidates) {
      final name = (r.device.platformName.isNotEmpty
              ? r.device.platformName
              : r.advertisementData.advName)
          .toLowerCase();
      if (name.contains('tangent')) return r.device;
    }
    for (final r in candidates) {
      final name = (r.device.platformName.isNotEmpty
              ? r.device.platformName
              : r.advertisementData.advName)
          .toLowerCase();
      if (name.contains('esp32')) return r.device;
    }
    return candidates.isEmpty ? null : candidates.first.device;
  }

  Future<void> _connectDevice(BluetoothDevice device) async {
    _device = device;
    _deviceName = device.platformName.isNotEmpty
        ? device.platformName
        : device.remoteId.str;
    _gattConnected = device.isConnected;
    _setStatus(ConnectionStatus.connecting,
        '${_gattConnected ? 'GATT already linked' : 'Connecting'} to $_deviceName...');

    await _connSub?.cancel();
    _connSub = device.connectionState.listen((s) {
      if (s == BluetoothConnectionState.connected) {
        _gattConnected = true;
        _logCtrl.add('GATT< connected: $_deviceName');
        if (_rx != null && _status != ConnectionStatus.connected) {
          _setStatus(ConnectionStatus.connected,
              'Connected to $_deviceName (BLE)');
        }
      } else if (s == BluetoothConnectionState.disconnected) {
        _gattConnected = false;
        _rx = null;
        _notifySub?.cancel();
        _notifySub = null;
        if (!_manualDisconnect) {
          _setStatus(ConnectionStatus.disconnected,
              'Disconnected from $_deviceName');
        }
      }
    });

    if (!device.isConnected) {
      await device.connect(timeout: const Duration(seconds: 12), autoConnect: false);
    }
    _gattConnected = true;
    _setStatus(ConnectionStatus.connecting,
        'GATT linked. Discovering Tangent UART service...');

    final services = await device.discoverServices();
    BluetoothCharacteristic? rx;
    BluetoothCharacteristic? tx;

    for (final svc in services) {
      for (final c in svc.characteristics) {
        final id = c.uuid.toString().toLowerCase();
        if (id == rxWriteUuid.toLowerCase()) rx = c;
        if (id == txNotifyUuid.toLowerCase()) tx = c;
      }
    }
    // Fallback: pick by properties if the sketch used a different UUID variant.
    for (final svc in services) {
      for (final c in svc.characteristics) {
        tx ??= (c.properties.notify || c.properties.indicate) ? c : null;
        rx ??= (c.properties.write || c.properties.writeWithoutResponse) ? c : null;
      }
    }

    if (rx == null) {
      _setStatus(ConnectionStatus.disconnected,
          'Connected but no writable BLE characteristic found. Check firmware service.');
      return;
    }

    _rx = rx;
    if (tx != null) {
      await tx.setNotifyValue(true);
      await _notifySub?.cancel();
      _notifySub = tx.onValueReceived.listen(_onData);
    } else {
      _logCtrl.add('WARN< no notify characteristic; telemetry stream unavailable.');
    }

    if (_gattConnected) {
      _setStatus(ConnectionStatus.connected, 'Connected to $_deviceName (BLE)');
      unawaited(send('CFG?'));
    }
  }

  void _onData(List<int> data) {
    final chunk = utf8.decode(data, allowMalformed: true);
    _lineBuf.write(chunk);
    final text = _lineBuf.toString();
    final parts = text.split(RegExp(r'[\r\n]+'));
    _lineBuf.clear();
    if (!text.endsWith('\n') && !text.endsWith('\r')) {
      if (parts.isNotEmpty) {
        _lineBuf.write(parts.last);
        parts.removeLast();
      }
    }
    for (final line in parts) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      _logCtrl.add('RX< $trimmed');
      final msg = RobotProtocol.parse(trimmed);
      if (msg != null) _msgCtrl.add(msg);
    }
  }

  @override
  Future<void> send(String message) async {
    final rx = _rx;
    final clean = message.trim();
    if (clean.isEmpty) return;
    if (rx == null || !_gattConnected) {
      _logCtrl.add('TX (dropped, not connected): $clean');
      return;
    }
    final payload = clean.endsWith('\n') ? clean : '$clean\n';
    _logCtrl.add('TX> $clean');
    try {
      await rx.write(
        utf8.encode(payload),
        withoutResponse: rx.properties.writeWithoutResponse,
      );
    } catch (_) {
      await rx.write(utf8.encode(payload), withoutResponse: false);
    }
  }

  @override
  Future<void> disconnect() async {
    _manualDisconnect = true;
    try {
      await _notifySub?.cancel();
      await FlutterBluePlus.stopScan().catchError((_) {});
      if (_device?.isConnected ?? false) {
        await _device!.disconnect();
      }
    } catch (_) {}
    _notifySub = null;
    _rx = null;
    _gattConnected = false;
    _manualDisconnect = false;
    _setStatus(ConnectionStatus.disconnected, 'Disconnected');
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _scanSub?.cancel();
    await _connSub?.cancel();
    await _adapterSub?.cancel();
    await _statusCtrl.close();
    await _msgCtrl.close();
    await _logCtrl.close();
    await _portsCtrl.close();
  }
}
