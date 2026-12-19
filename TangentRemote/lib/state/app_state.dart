import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/robot_models.dart';
import '../services/ble_link_service.dart';

/// Central application state.
///
/// Real hardware mode (BLE):
/// - Connects directly to ESP32 over BLE (Nordic UART-style service FFE0)
/// - ESP32 firmware (TangentCode.cpp) accepts:
///   's' start/resume, 'p' pause/stop, 'c' recalibrate, 't' hardware tests
/// - App also sends PID/SPEED/CFG? line commands (firmware patch included).
class AppState extends ChangeNotifier {
  AppState() {
    _initService(BleLinkService());
  }

  // --- Real BLE link ---
  RobotLinkService? _link;
  StreamSubscription? _statusSub;
  StreamSubscription? _msgSub;
  StreamSubscription? _logSub;
  StreamSubscription? _portsSub;

  ConnectionStatus _connectionStatus = ConnectionStatus.disconnected;
  String? _deviceName;
  String? _statusDetail;
  List<String> _ports = const <String>[];
  String? _selectedPort;
  final List<String> _logs = <String>[];

  ConnectionStatus get connectionStatus => _connectionStatus;
  String? get deviceName => _deviceName;
  String? get statusDetail => _statusDetail;
  List<String> get ports => List.unmodifiable(_ports);
  String? get selectedPort => _selectedPort;
  List<String> get logs => List.unmodifiable(_logs);
  Stream<String> get serialLogStream => _link?.logStream ?? const Stream<String>.empty();
  bool get isConnected => _connectionStatus == ConnectionStatus.connected;

  // --- Run / stopwatch ---
  RunState _runState = RunState.idle;
  Duration _elapsed = Duration.zero;
  DateTime? _runStartedAt;
  Timer? _tickTimer;
  Timer? _calTimer;
  DateTime? _calStartedAt;
  static const Duration _calibrationDuration = Duration(seconds: 5);
  DateTime _lastUiNotify = DateTime.fromMillisecondsSinceEpoch(0);

  RunState get runState => _runState;
  Duration get elapsed => _elapsed;
  bool get isRunning => _runState == RunState.running;

  // --- Calibration / tuning ---
  static const double kpStepFine = 0.001;
  static const double kpStepCoarse = 0.01;
  static const double kiStepFine = 0.0001;
  static const double kiStepCoarse = 0.001;
  static const double kdStepFine = 0.001;
  static const double kdStepCoarse = 0.01;
  static const int speedStep = 5;

  // Ground-truth defaults from TangentCode.cpp
  PidValues _pid = const PidValues(kp: 0.045, ki: 0.0, kd: 0.18);
  SpeedValues _speed = const SpeedValues(baseSpeed: 125, maxSpeed: 210);
  RobotConfig _config = const RobotConfig(
    blackGivesLowerReading: false,
    leftMotorReversed: false,
    rightMotorReversed: false,
    sensorCount: 16,
  );
  CalibrationStatus _calibration = const CalibrationStatus();

  PidValues get pid => _pid;
  SpeedValues get speed => _speed;
  RobotConfig get config => _config;
  CalibrationStatus get calibration => _calibration;

  // --- Telemetry / stats ---
  Telemetry _telemetry = Telemetry();
  final List<RunRecord> _history = <RunRecord>[];

  Telemetry get telemetry => _telemetry;
  List<RunRecord> get history => List.unmodifiable(_history.reversed);
  Duration? get bestLap => _history.isEmpty
      ? null
      : _history.map((r) => r.duration).reduce((a, b) => a < b ? a : b);

  // --- Public actions ---

  void setSelectedPort(String? port) {
    _selectedPort = (port == null || port.isEmpty) ? null : port;
    notifyListeners();
  }

  Future<void> scan() async => _link?.listPorts();
  Future<void> stopScan() async {}
  Future<void> connect({String? nameHint}) async => _link?.connect(port: _selectedPort);
  Future<void> disconnect() async => _link?.disconnect();

  Future<void> start() async {
    if (!isConnected) return;
    _runState = RunState.running;
    _runStartedAt = DateTime.now();
    _elapsed = Duration.zero;
    _startTicker();
    notifyListeners();
    await _send('s'); // real firmware command
  }

  Future<void> pause() async {
    if (!isConnected) return;
    if (_runState == RunState.running) {
      _runState = RunState.paused;
      _tickTimer?.cancel();
      notifyListeners();
      await _send('p');
    } else if (_runState == RunState.paused) {
      _runState = RunState.running;
      _runStartedAt = DateTime.now().subtract(_elapsed);
      _startTicker();
      notifyListeners();
      await _send('s'); // resume
    }
  }

  Future<void> stop() async {
    if (!isConnected) return;
    final finished = _elapsed;
    final wasActive = _runState == RunState.running || _runState == RunState.paused;
    _runState = RunState.stopped;
    _tickTimer?.cancel();
    notifyListeners();
    await _send('p'); // real firmware uses pause/stop command
    if (wasActive && finished.inMilliseconds > 0) {
      _recordRun(finished);
    }
  }

  Future<void> resetStats() async {
    _history.clear();
    notifyListeners();
  }

  Future<void> runHardwareTests() async {
    await _send('t');
  }

  void clearLastLap() {
    if (_history.isEmpty) return;
    _history.removeLast();
    notifyListeners();
  }

  // PID tuning (local-first; send to robot).
  void adjustKp(double delta) => _setPid(_pid.copyWith(kp: _clamp(_pid.kp + delta, 0, 5)));
  void adjustKi(double delta) => _setPid(_pid.copyWith(ki: _clamp(_pid.ki + delta, 0, 5)));
  void adjustKd(double delta) => _setPid(_pid.copyWith(kd: _clamp(_pid.kd + delta, 0, 5)));

  void setKp(double v) => _setPid(_pid.copyWith(kp: _clamp(v, 0, 5)));
  void setKi(double v) => _setPid(_pid.copyWith(ki: _clamp(v, 0, 5)));
  void setKd(double v) => _setPid(_pid.copyWith(kd: _clamp(v, 0, 5)));

  void adjustBaseSpeed(int delta) => _setSpeed(_speed.copyWith(baseSpeed: _speed.baseSpeed + delta));
  void adjustMaxSpeed(int delta) => _setSpeed(_speed.copyWith(maxSpeed: _speed.maxSpeed + delta));
  void setBaseSpeed(int v) => _setSpeed(_speed.copyWith(baseSpeed: v));
  void setMaxSpeed(int v) => _setSpeed(_speed.copyWith(maxSpeed: v));

  Future<void> beginCalibration() async {
    _calStartedAt = DateTime.now();
    _calibration = const CalibrationStatus(
      state: CalibrationState.running,
      message: 'Calibrating... sweep sensor over line (5s)',
      progressPercent: 0,
    );
    _startCalibrationTicker();
    notifyListeners();
    await _send('c'); // real firmware command
  }

  // Local fallback so the bar advances even if the flashed firmware only
  // sends CAL:RUNNING / CAL:READY (no percentage). Firmware percentages, when
  // present, take over and stop this ticker.
  void _startCalibrationTicker() {
    _calTimer?.cancel();
    _calTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!_calibration.isRunning || _calStartedAt == null) {
        _calTimer?.cancel();
        return;
      }
      final elapsed = DateTime.now().difference(_calStartedAt!);
      final pct = (elapsed.inMilliseconds * 100 /
              _calibrationDuration.inMilliseconds)
          .round()
          .clamp(0, 100);
      if (pct >= 100) {
        _calTimer?.cancel();
        _calStartedAt = null;
        _calibration = _calibration.copyWith(
          state: CalibrationState.ready,
          progressPercent: 100,
          message: 'Calibration ready (min/max captured)',
        );
      } else {
        _calibration = _calibration.copyWith(
          progressPercent: pct,
          message: 'Calibrating... $pct% (sweep over line)',
        );
      }
      notifyListeners();
    });
  }

  Future<void> saveCalibration() async {
    // Real firmware stores min/max in RAM during calibration sweep; no separate save command.
    _logs.add('SAVE: firmware calibration is captured during CALIBRATE (c). No separate save command.');
  }

  Future<void> requestConfig() async {
    await _send('CFG?');
  }

  // --- Internals ---

  void _initService(RobotLinkService service) {
    _link = service;
    _connectionStatus = service.status;
    _deviceName = service.deviceName;
    _statusDetail = service.statusDetail;
    _statusSub = service.statusStream.listen((s) {
      _connectionStatus = s;
      _deviceName = service.deviceName;
      _statusDetail = service.statusDetail;
      // BleLinkService requests CFG? itself once the UART link is ready.
      if (s != ConnectionStatus.connected && _runState == RunState.running) {
        _runState = RunState.paused;
        _tickTimer?.cancel();
        _statusDetail = '${_statusDetail ?? 'Disconnected'} (run paused locally)';
      }
      notifyListeners();
    });
    _msgSub = service.messageStream.listen(_handleMessage);
    _portsSub = service.portsStream.listen((p) {
      _ports = p;
      if (_selectedPort != null && !_ports.contains(_selectedPort)) {
        _selectedPort = _ports.isNotEmpty ? _ports.first : null;
      }
      if (_selectedPort == null && _ports.isNotEmpty) _selectedPort = _ports.first;
      notifyListeners();
    });
    _logSub = service.logStream.listen((l) {
      _logs.add(l);
      if (_logs.length > 200) _logs.removeRange(0, _logs.length - 200);
      // No notifyListeners: live console view subscribes to serialLogStream directly.
    });
  }

  void _handleMessage(RobotMessage msg) {
    switch (msg) {
      case TimeMessage(:final elapsed):
        _elapsed = elapsed;
        if (_runState == RunState.running || _runState == RunState.paused) {
          _tickTimer?.cancel();
          _runState = RunState.stopped;
          _recordRun(elapsed);
        }
        notifyListeners();
      case TelemMessage(:final runState, :final elapsed, :final position, :final error, :final pwmLeft, :final pwmRight, :final lineLost):
        final next = switch (runState.toUpperCase()) {
          'RUNNING' => RunState.running,
          'FINISHED' => RunState.stopped,
          _ => RunState.paused,
        };
        final wasRunning = _runState == RunState.running;
        if (next == RunState.running && _runState != RunState.running) {
          _runStartedAt = DateTime.now().subtract(elapsed);
          _startTicker();
        } else if (next != RunState.running) {
          _tickTimer?.cancel();
        }
        _runState = next;
        _elapsed = elapsed;
        _telemetry = _telemetry.copyWith(
          linePosition: position,
          lineError: lineLost ? 0 : error,
          pwmLeft: pwmLeft,
          pwmRight: pwmRight,
          packetHealth: 1.0,
          updatedAt: DateTime.now(),
        );
        if (wasRunning && next == RunState.stopped && elapsed.inMilliseconds > 0) {
          _recordRun(elapsed);
        }
        _notifyThrottled();
      case SensorMessage(:final sensors, :final position, :final error):
        _telemetry = _telemetry.copyWith(
          sensors: sensors,
          linePosition: position,
          lineError: error,
          updatedAt: DateTime.now(),
        );
        _notifyThrottled();
      case RawSensorsMessage(:final values):
        _telemetry = _telemetry.copyWith(rawValues: values, sensors: _maskFromRaw(values), updatedAt: DateTime.now());
        _notifyThrottled();
      case CalibratedSensorsMessage(:final values):
        _telemetry = _telemetry.copyWith(calibratedValues: values, updatedAt: DateTime.now());
        _notifyThrottled();
      case SensorMinMessage(:final values):
        _telemetry = _telemetry.copyWith(sensorMin: values, updatedAt: DateTime.now());
        _notifyThrottled();
      case SensorMaxMessage(:final values):
        _telemetry = _telemetry.copyWith(sensorMax: values, updatedAt: DateTime.now());
        _notifyThrottled();
      case StatMessage(:final position, :final error, :final loopHz, :final packetHealth, :final lineLost):
        _telemetry = _telemetry.copyWith(
          linePosition: position,
          lineError: lineLost ? 0 : error,
          loopHz: loopHz,
          packetHealth: packetHealth,
          updatedAt: DateTime.now(),
        );
        _notifyThrottled();
      case AckMessage(:final command):
        final c = command.toUpperCase();
        if (c == 'STOP' || c == 'PAUSE') {
          _tickTimer?.cancel();
          if (_runState == RunState.running) _runState = RunState.paused;
        } else if (c == 'START') {
          if (_runState != RunState.running) {
            _runStartedAt = DateTime.now().subtract(_elapsed);
            _runState = RunState.running;
            _startTicker();
          }
        }
        notifyListeners();
      case PidMessage(:final values):
        _pid = values;
        notifyListeners();
      case SpeedMessage(:final values):
        _speed = values;
        notifyListeners();
      case ConfigMessage(:final config, :final baseSpeed):
        _config = config;
        if (baseSpeed != null) {
          _speed = _speed.copyWith(baseSpeed: baseSpeed.clamp(0, _speed.maxSpeed));
        }
        notifyListeners();
      case CalMessage(:final state, :final progressPercent, :final secondsRemaining):
        // Once complete locally, ignore any stale CAL:RUNNING,99 lines that
        // may still be buffered over BLE.
        if (_calibration.state == CalibrationState.ready &&
            state == CalibrationState.running) {
          break;
        }
        if (state != CalibrationState.running || progressPercent != null) {
          // Ready/error/idle ends the sweep; firmware-reported progress means
          // the local fallback ticker is no longer needed.
          _calTimer?.cancel();
          _calStartedAt = null;
        }
        final effectiveState = state == CalibrationState.running &&
                progressPercent != null &&
                progressPercent >= 100
            ? CalibrationState.ready
            : state;
        final effectiveProgress =
            effectiveState == CalibrationState.ready ? 100 : progressPercent;
        _calibration = _calibration.copyWith(
          state: effectiveState,
          progressPercent: effectiveProgress,
          secondsRemaining: secondsRemaining,
          clearProgress: effectiveState == CalibrationState.error ||
              effectiveState == CalibrationState.idle,
          message: switch (effectiveState) {
            CalibrationState.running => progressPercent != null
                ? 'Calibrating... $progressPercent%'
                : 'Calibrating... sweep sensor over line',
            CalibrationState.ready => 'Calibration ready (min/max captured)',
            CalibrationState.saved => 'Calibration saved',
            CalibrationState.error => 'Calibration error',
            CalibrationState.idle => 'Not calibrated',
          },
        );
        notifyListeners();
      case UnknownMessage():
        break;
    }
  }

  List<bool> _maskFromRaw(List<int> raw) {
    // Best-effort mask for UI when only RAW is known (no NORM yet).
    return List<bool>.generate(16, (i) {
      final v = i < raw.length ? raw[i] : 0;
      final minV = (_telemetry.sensorMin != null && i < _telemetry.sensorMin!.length) ? _telemetry.sensorMin![i] : 0;
      final maxV = (_telemetry.sensorMax != null && i < _telemetry.sensorMax!.length) ? _telemetry.sensorMax![i] : 4095;
      final span = maxV - minV;
      if (span >= 150) {
        final mid = minV + (span ~/ 2);
        return _config.blackGivesLowerReading ? (v < mid) : (v > mid);
      }
      return _config.blackGivesLowerReading ? v < 1200 : v > 2000;
    });
  }

  void _startTicker() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_runState != RunState.running || _runStartedAt == null) return;
      _elapsed = DateTime.now().difference(_runStartedAt!);
      notifyListeners();
    });
  }

  void _notifyThrottled() {
    final now = DateTime.now();
    if (now.difference(_lastUiNotify).inMilliseconds < 250) return;
    _lastUiNotify = now;
    notifyListeners();
  }

  void _recordRun(Duration d) {
    if (d.inMilliseconds <= 0) return;
    _history.add(RunRecord(startedAt: DateTime.now(), duration: d));
    if (_history.length > 50) _history.removeAt(0);
  }

  Future<void> _setPid(PidValues v) async {
    _pid = v;
    notifyListeners();
    await _send(RobotProtocol.pid(_pid));
  }

  Future<void> _setSpeed(SpeedValues v) async {
    final max = v.maxSpeed.clamp(0, 255);
    final base = v.baseSpeed.clamp(0, max);
    _speed = SpeedValues(baseSpeed: base, maxSpeed: max);
    notifyListeners();
    await _send(RobotProtocol.speed(_speed));
  }

  Future<void> _send(String msg) async {
    try {
      await _link?.send(msg);
    } catch (e) {
      _logs.add('Send error: $e');
      notifyListeners();
    }
  }

  static double _clamp(double v, double min, double max) => v < min ? min : (v > max ? max : v);

  @override
  void dispose() {
    _tickTimer?.cancel();
    _calTimer?.cancel();
    _statusSub?.cancel();
    _msgSub?.cancel();
    _logSub?.cancel();
    _portsSub?.cancel();
    _link?.dispose();
    super.dispose();
  }
}



