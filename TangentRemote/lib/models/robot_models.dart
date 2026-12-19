import 'dart:math' as math;

/// PID constants used by the robot's line-following controller.
class PidValues {
  final double kp;
  final double ki;
  final double kd;

  const PidValues({required this.kp, required this.ki, required this.kd});

  PidValues copyWith({double? kp, double? ki, double? kd}) =>
      PidValues(kp: kp ?? this.kp, ki: ki ?? this.ki, kd: kd ?? this.kd);

  /// Compact wire format: PID:<kp>,<ki>,<kd>
  String toWire() =>
      'PID:${kp.toStringAsFixed(4)},${ki.toStringAsFixed(4)},${kd.toStringAsFixed(4)}';

  @override
  String toString() => 'Kp=${kp.toStringAsFixed(3)} Ki=${ki.toStringAsFixed(3)} Kd=${kd.toStringAsFixed(3)}';
}

/// Base/max speed (PWM 0-255).
class SpeedValues {
  final int baseSpeed;
  final int maxSpeed;

  const SpeedValues({required this.baseSpeed, required this.maxSpeed});

  SpeedValues copyWith({int? baseSpeed, int? maxSpeed}) => SpeedValues(
        baseSpeed: (baseSpeed ?? this.baseSpeed).clamp(0, 255),
        maxSpeed: (maxSpeed ?? this.maxSpeed).clamp(0, 255),
      );

  String toWire() => 'SPEED:$baseSpeed,$maxSpeed';
}

enum RunState { idle, running, paused, stopped }

enum ConnectionStatus { disconnected, scanning, connecting, connected }

class RunRecord {
  final DateTime startedAt;
  final Duration duration;
  final String note;

  const RunRecord({
    required this.startedAt,
    required this.duration,
    this.note = '',
  });
}

/// Calibration status reported by the robot.
enum CalibrationState { idle, running, ready, saved, error }

class CalibrationStatus {
  final CalibrationState state;
  final String message;
  final int? progressPercent; // 0-100 when known
  final int? secondsRemaining; // when known

  const CalibrationStatus({
    this.state = CalibrationState.idle,
    this.message = 'Not calibrated',
    this.progressPercent,
    this.secondsRemaining,
  });

  CalibrationStatus copyWith({
    CalibrationState? state,
    String? message,
    int? progressPercent,
    int? secondsRemaining,
    bool clearProgress = false,
  }) {
    return CalibrationStatus(
      state: state ?? this.state,
      message: message ?? this.message,
      progressPercent: clearProgress ? null : (progressPercent ?? this.progressPercent),
      secondsRemaining: clearProgress ? null : (secondsRemaining ?? this.secondsRemaining),
    );
  }

  bool get isRunning => state == CalibrationState.running;
}

/// Robot config that mirrors TangentCode.cpp constants (ground truth).
class RobotConfig {
  final bool blackGivesLowerReading;
  final bool leftMotorReversed;
  final bool rightMotorReversed;
  final int sensorCount;

  const RobotConfig({
    this.blackGivesLowerReading = false,
    this.leftMotorReversed = false,
    this.rightMotorReversed = false,
    this.sensorCount = 16,
  });

  RobotConfig copyWith({
    bool? blackGivesLowerReading,
    bool? leftMotorReversed,
    bool? rightMotorReversed,
    int? sensorCount,
  }) {
    return RobotConfig(
      blackGivesLowerReading: blackGivesLowerReading ?? this.blackGivesLowerReading,
      leftMotorReversed: leftMotorReversed ?? this.leftMotorReversed,
      rightMotorReversed: rightMotorReversed ?? this.rightMotorReversed,
      sensorCount: sensorCount ?? this.sensorCount,
    );
  }

  String get polarityLabel => blackGivesLowerReading
      ? 'BLACK = LOWER ADC'
      : 'BLACK = HIGHER ADC';
}

/// Live telemetry snapshot from the robot / mock.
class Telemetry {
  /// 16 sensor bits/channels, index 0 = S0 (leftmost) ... 15 = S15 (rightmost).
  final List<bool> sensors;
  /// Raw ADC readings per channel (0-4095), if reported.
  final List<int>? rawValues;
  /// Calibrated/normalized strength per channel (0-1000, higher = more line), if reported.
  final List<int>? calibratedValues;
  /// Calibration min per channel (ADC), if reported.
  final List<int>? sensorMin;
  /// Calibration max per channel (ADC), if reported.
  final List<int>? sensorMax;
  /// Raw/normalized line position estimate (weighted, -7500..+7500). 99999 means lost, 88888 means cross-section hold.
  final double linePosition;
  /// Signed error relative to center (0 = centered). Mirrors position when available.
  final double lineError;
  /// Motor PWM commanded by firmware (-255..255).
  final int pwmLeft;
  final int pwmRight;
  /// ESP32 control loop rate (Hz) if reported.
  final double loopHz;
  /// Link/packet health indicator 0..1.
  final double packetHealth;
  /// Last message timestamp (for UI freshness).
  final DateTime updatedAt;

  Telemetry({
    List<bool>? sensors,
    this.rawValues,
    this.calibratedValues,
    this.sensorMin,
    this.sensorMax,
    this.linePosition = 0,
    this.lineError = 0,
    this.pwmLeft = 0,
    this.pwmRight = 0,
    this.loopHz = 0,
    this.packetHealth = 1.0,
    DateTime? updatedAt,
  })  : sensors = sensors ?? List<bool>.filled(16, false),
        updatedAt = updatedAt ?? DateTime.now();

  Telemetry copyWith({
    List<bool>? sensors,
    List<int>? rawValues,
    List<int>? calibratedValues,
    List<int>? sensorMin,
    List<int>? sensorMax,
    double? linePosition,
    double? lineError,
    int? pwmLeft,
    int? pwmRight,
    double? loopHz,
    double? packetHealth,
    DateTime? updatedAt,
  }) {
    return Telemetry(
      sensors: sensors ?? this.sensors,
      rawValues: rawValues ?? this.rawValues,
      calibratedValues: calibratedValues ?? this.calibratedValues,
      sensorMin: sensorMin ?? this.sensorMin,
      sensorMax: sensorMax ?? this.sensorMax,
      linePosition: linePosition ?? this.linePosition,
      lineError: lineError ?? this.lineError,
      pwmLeft: pwmLeft ?? this.pwmLeft,
      pwmRight: pwmRight ?? this.pwmRight,
      loopHz: loopHz ?? this.loopHz,
      packetHealth: packetHealth ?? this.packetHealth,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static const double lineLostSentinel = 99999;

  bool get lineLost => linePosition.abs() >= lineLostSentinel - 1;

  int get activeCount => sensors.where((s) => s).length;

  /// Compute a simple weighted position from the 16-bit sensor array.
  /// Matches the -7500..+7500 weight convention from TangentCode.cpp.
  static double computeWeightedPosition(List<bool> sensors) {
    const weights = [
      -7500, -6500, -5500, -4500, -3500, -2500, -1500, -500,
      500, 1500, 2500, 3500, 4500, 5500, 6500, 7500,
    ];
    int count = 0;
    double sum = 0;
    for (int i = 0; i < 16 && i < sensors.length; i++) {
      if (sensors[i]) {
        sum += weights[i];
        count++;
      }
    }
    if (count == 0) return lineLostSentinel; // line lost
    return sum / count;
  }

  static List<bool> fromBitmask(int mask) {
    return List<bool>.generate(16, (i) => (mask & (1 << (15 - i))) != 0);
  }

  static List<bool> fromCsv(String csv) {
    final parts = csv.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    return List<bool>.generate(16, (i) {
      if (i >= parts.length) return false;
      final v = int.tryParse(parts[i]) ?? 0;
      // Accept either 0/1 or analog thresholded values.
      return v > 0;
    });
  }

  static List<int>? parseIntList(String payload, {int expected = 16}) {
    final parts = payload.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    final out = <int>[];
    for (int i = 0; i < expected && i < parts.length; i++) {
      final v = int.tryParse(parts[i]);
      if (v == null) return null;
      out.add(v);
    }
    if (out.length < expected) {
      // pad to expected length to keep UI stable
      while (out.length < expected) {
        out.add(0);
      }
    }
    return out;
  }
}

/// Compact BLE protocol messages used by the app.
/// Keeping messages short reduces BLE congestion on ESP32.
class RobotProtocol {
  static const cmdStart = 'START';
  static const cmdStop = 'STOP';
  static const cmdPause = 'PAUSE';
  static const cmdCalBegin = 'CAL:BEGIN';
  static const cmdCalSave = 'CAL:SAVE';
  static const cmdStatsReset = 'STATS:RESET';

  static String pid(PidValues v) => v.toWire();
  static String speed(SpeedValues v) => v.toWire();
  static String config(RobotConfig c) =>
      'CFG:${c.blackGivesLowerReading ? 1 : 0},${c.leftMotorReversed ? 1 : 0},${c.rightMotorReversed ? 1 : 0}';

  /// Parse an incoming line/message from ESP32.
  /// Supports compact app protocol and real USB-serial telemetry from TangentCode.cpp:
  ///   TELEM:<RUNNING|PAUSED|FINISHED>,<elapsedMs>,<pos>,<err>,<pwmA>,<pwmB>
  ///   RAW:<16 csv raw ADC>   NORM:<16 csv 0-1000>   SMIN/SMAX:<16 csv>
  ///   CFG:<blackLower>,<leftRev>,<rightRev>,<baseSpeed>  PID/SPEED/ACK/CAL
  /// Human boot/calibration logs are ignored (return null).
  static RobotMessage? parse(String raw) {
    final msg = raw.trim();
    if (msg.isEmpty) return null;
    final upper = msg.toUpperCase();

    if (upper.startsWith('TIME:')) {
      final ms = int.tryParse(msg.substring(5).trim());
      if (ms != null) return TimeMessage(Duration(milliseconds: ms));
    }
    if (upper.startsWith('SENS:')) {
      final payload = msg.substring(5).trim();
      List<bool> sensors;
      if (payload.contains(',')) {
        sensors = Telemetry.fromCsv(payload);
      } else {
        final cleaned = payload.toLowerCase().startsWith('0x') ? payload.substring(2) : payload;
        final mask = int.tryParse(cleaned, radix: payload.toLowerCase().startsWith('0x') ? 16 : 10);
        sensors = Telemetry.fromBitmask(mask ?? 0);
      }
      final pos = Telemetry.computeWeightedPosition(sensors);
      return SensorMessage(sensors: sensors, position: pos, error: pos == Telemetry.lineLostSentinel ? 0 : pos);
    }
    if (upper.startsWith('SRAW:') || upper.startsWith('RAW:')) {
      final prefixLen = upper.startsWith('SRAW:') ? 5 : 4;
      final values = Telemetry.parseIntList(msg.substring(prefixLen).trim());
      if (values != null) return RawSensorsMessage(values);
    }
    if (upper.startsWith('SCAL:') || upper.startsWith('NORM:')) {
      final prefixLen = upper.startsWith('SCAL:') ? 5 : 5; // NORM: is also 5 chars
      final values = Telemetry.parseIntList(msg.substring(prefixLen).trim());
      if (values != null) return CalibratedSensorsMessage(values);
    }
    if (upper.startsWith('TELEM:')) {
      final p = msg.substring(6).split(',').map((e) => e.trim()).toList();
      if (p.length >= 6) {
        final state = p[0].toUpperCase();
        final elapsedMs = int.tryParse(p[1]) ?? 0;
        final pos = double.tryParse(p[2]) ?? Telemetry.lineLostSentinel;
        final err = double.tryParse(p[3]) ?? 0;
        final pwmA = int.tryParse(p[4]) ?? 0;
        final pwmB = int.tryParse(p[5]) ?? 0;
        final lost = pos.abs() >= Telemetry.lineLostSentinel - 1 || pos.abs() == 88888;
        return TelemMessage(
          runState: state,
          elapsed: Duration(milliseconds: elapsedMs),
          position: lost ? Telemetry.lineLostSentinel : pos,
          error: lost ? 0 : err,
          pwmLeft: pwmA,
          pwmRight: pwmB,
          lineLost: lost,
        );
      }
    }
    if (upper.startsWith('SMIN:')) {
      final values = Telemetry.parseIntList(msg.substring(5).trim());
      if (values != null) return SensorMinMessage(values);
    }
    if (upper.startsWith('SMAX:')) {
      final values = Telemetry.parseIntList(msg.substring(5).trim());
      if (values != null) return SensorMaxMessage(values);
    }
    if (upper.startsWith('STAT:')) {
      final p = msg.substring(5).split(',').map((e) => e.trim()).toList();
      double f(int i) => i < p.length ? (double.tryParse(p[i]) ?? 0) : 0;
      final pos = f(0);
      final err = f(1);
      final lostFlag = p.length >= 5 ? ((int.tryParse(p[4]) ?? 0) != 0) : pos.abs() >= Telemetry.lineLostSentinel - 1;
      return StatMessage(
        position: lostFlag ? Telemetry.lineLostSentinel : pos,
        error: lostFlag ? 0 : err,
        loopHz: f(2),
        packetHealth: f(3).clamp(0, 1),
        lineLost: lostFlag,
      );
    }
    if (upper.startsWith('ACK:')) {
      return AckMessage(msg.substring(4).trim());
    }
    if (upper.startsWith('PID:')) {
      final p = msg.substring(4).split(',');
      if (p.length >= 3) {
        final kp = double.tryParse(p[0].trim());
        final ki = double.tryParse(p[1].trim());
        final kd = double.tryParse(p[2].trim());
        if (kp != null && ki != null && kd != null) {
          return PidMessage(PidValues(kp: kp, ki: ki, kd: kd));
        }
      }
    }
    if (upper.startsWith('SPEED:')) {
      final p = msg.substring(6).split(',');
      if (p.length >= 2) {
        final b = int.tryParse(p[0].trim());
        final m = int.tryParse(p[1].trim());
        if (b != null && m != null) return SpeedMessage(SpeedValues(baseSpeed: b, maxSpeed: m));
      }
    }
    if (upper.startsWith('CFG:')) {
      final p = msg.substring(4).split(',').map((e) => e.trim()).toList();
      bool b(int i, bool def) {
        if (i >= p.length) return def;
        final v = p[i].toLowerCase();
        if (v == '1' || v == 'true' || v == 'yes') return true;
        if (v == '0' || v == 'false' || v == 'no') return false;
        return def;
      }
      final baseSpeed = p.length >= 4 ? int.tryParse(p[3]) : null;
      return ConfigMessage(RobotConfig(
        blackGivesLowerReading: b(0, false),
        leftMotorReversed: b(1, false),
        rightMotorReversed: b(2, false),
      ), baseSpeed: baseSpeed);
    }
    if (upper.startsWith('CAL:')) {
      final payload = msg.substring(4).trim();
      final parts = payload.split(',').map((e) => e.trim()).toList();
      final stateRaw = (parts.isNotEmpty ? parts[0] : '').toUpperCase();
      final state = switch (stateRaw) {
        'RUNNING' => CalibrationState.running,
        'READY' => CalibrationState.ready,
        'SAVED' => CalibrationState.saved,
        'ERROR' => CalibrationState.error,
        'IDLE' => CalibrationState.idle,
        _ => CalibrationState.idle,
      };
      int? progress;
      int? seconds;
      if (parts.length > 1) {
        final n = int.tryParse(parts[1]);
        if (n != null) {
          if (state == CalibrationState.running && n <= 100) {
            progress = n.clamp(0, 100);
          } else {
            seconds = n;
          }
        }
      }
      return CalMessage(state: state, progressPercent: progress, secondsRemaining: seconds, raw: stateRaw);
    }
    // Some firmwares may just send a bare millis number on stop.
    final bareMs = int.tryParse(msg);
    if (bareMs != null && bareMs >= 0 && bareMs < 1000 * 60 * 60) {
      return TimeMessage(Duration(milliseconds: bareMs));
    }
    return UnknownMessage(msg);
  }
}

sealed class RobotMessage {
  const RobotMessage();
}

class TimeMessage extends RobotMessage {
  final Duration elapsed;
  const TimeMessage(this.elapsed);
}

class SensorMessage extends RobotMessage {
  final List<bool> sensors;
  final double position;
  final double error;
  const SensorMessage({required this.sensors, required this.position, required this.error});
}

class RawSensorsMessage extends RobotMessage {
  final List<int> values;
  const RawSensorsMessage(this.values);
}

class CalibratedSensorsMessage extends RobotMessage {
  final List<int> values;
  const CalibratedSensorsMessage(this.values);
}

class SensorMinMessage extends RobotMessage {
  final List<int> values;
  const SensorMinMessage(this.values);
}

class SensorMaxMessage extends RobotMessage {
  final List<int> values;
  const SensorMaxMessage(this.values);
}

class StatMessage extends RobotMessage {
  final double position;
  final double error;
  final double loopHz;
  final double packetHealth;
  final bool lineLost;
  const StatMessage({required this.position, required this.error, required this.loopHz, required this.packetHealth, this.lineLost = false});
}

class AckMessage extends RobotMessage {
  final String command;
  const AckMessage(this.command);
}

class PidMessage extends RobotMessage {
  final PidValues values;
  const PidMessage(this.values);
}

class SpeedMessage extends RobotMessage {
  final SpeedValues values;
  const SpeedMessage(this.values);
}

class ConfigMessage extends RobotMessage {
  final RobotConfig config;
  final int? baseSpeed; // optional (firmware CFG may include base speed)
  const ConfigMessage(this.config, {this.baseSpeed});
}

class TelemMessage extends RobotMessage {
  final String runState; // RUNNING|PAUSED|FINISHED
  final Duration elapsed;
  final double position;
  final double error;
  final int pwmLeft;
  final int pwmRight;
  final bool lineLost;
  const TelemMessage({
    required this.runState,
    required this.elapsed,
    required this.position,
    required this.error,
    required this.pwmLeft,
    required this.pwmRight,
    required this.lineLost,
  });
}

class CalMessage extends RobotMessage {
  final CalibrationState state;
  final int? progressPercent;
  final int? secondsRemaining;
  final String raw;
  const CalMessage({required this.state, this.progressPercent, this.secondsRemaining, this.raw = ''});
}

class UnknownMessage extends RobotMessage {
  final String raw;
  const UnknownMessage(this.raw);
}

/// Utility for formatting stopwatch as a seven-segment-friendly string.
String formatElapsed(Duration d) {
  final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  final millis = d.inMilliseconds.remainder(1000).toString().padLeft(3, '0');
  // For a 3-minute max run, MM:SS.mmm is clear and competition-friendly.
  return '$minutes:$seconds.$millis';
}

String formatElapsedShort(Duration d) {
  final seconds = d.inSeconds;
  final millis = d.inMilliseconds.remainder(1000).toString().padLeft(3, '0');
  return '${seconds.toString().padLeft(2, '0')}.$millis';
}

double clampDouble(double v, double min, double max) => math.max(min, math.min(max, v));







