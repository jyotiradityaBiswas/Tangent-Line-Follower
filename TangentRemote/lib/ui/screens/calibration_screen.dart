import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/robot_models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/seven_segment_display.dart';
import '../widgets/tactile_widgets.dart';

class CalibrationScreen extends StatefulWidget {
  const CalibrationScreen({super.key});

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          _SubTabs(
            labels: const ['PID', 'SPEED', 'SENSOR CAL'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                _PidTab(app: app),
                _SpeedTab(app: app),
                _CalTab(app: app),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SubTabs extends StatelessWidget {
  const _SubTabs({required this.labels, required this.index, required this.onChanged});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (int i = 0; i < labels.length; i++) ...[
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: Container(
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == index ? const Color(0xFF1D2128) : AppColors.surface,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: i == index ? AppColors.accent.withValues(alpha: 0.5) : const Color(0xFF23282F)),
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                    color: i == index ? AppColors.accent : AppColors.textMuted,
                  ),
                ),
              ),
            ),
          ),
          if (i != labels.length - 1) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

class _PidTab extends StatelessWidget {
  const _PidTab({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    return MattePanel(
      title: 'PID TUNING',
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Expanded(child: _PidRow(label: 'Kp', value: app.pid.kp, decimals: 4,
            onMM: () => app.adjustKp(-AppState.kpStepCoarse),
            onM: () => app.adjustKp(-AppState.kpStepFine),
            onP: () => app.adjustKp(AppState.kpStepFine),
            onPP: () => app.adjustKp(AppState.kpStepCoarse),
            onEdit: () => _editNumber(context, title: 'Set Kp', initial: app.pid.kp, min: 0, max: 5, decimals: 4, onApply: app.setKp))),
          const SizedBox(height: 6),
          Expanded(child: _PidRow(label: 'Ki', value: app.pid.ki, decimals: 4,
            onMM: () => app.adjustKi(-AppState.kiStepCoarse),
            onM: () => app.adjustKi(-AppState.kiStepFine),
            onP: () => app.adjustKi(AppState.kiStepFine),
            onPP: () => app.adjustKi(AppState.kiStepCoarse),
            onEdit: () => _editNumber(context, title: 'Set Ki', initial: app.pid.ki, min: 0, max: 5, decimals: 4, onApply: app.setKi))),
          const SizedBox(height: 6),
          Expanded(child: _PidRow(label: 'Kd', value: app.pid.kd, decimals: 4,
            onMM: () => app.adjustKd(-AppState.kdStepCoarse),
            onM: () => app.adjustKd(-AppState.kdStepFine),
            onP: () => app.adjustKd(AppState.kdStepFine),
            onPP: () => app.adjustKd(AppState.kdStepCoarse),
            onEdit: () => _editNumber(context, title: 'Set Kd', initial: app.pid.kd, min: 0, max: 5, decimals: 4, onApply: app.setKd))),
          const SizedBox(height: 6),
          const Text('Tap value to type. Steps: Kp 0.001/0.01  Ki 0.0001/0.001  Kd 0.001/0.01',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 9, color: AppColors.textDim)),
        ],
      ),
    );
  }
}

class _SpeedTab extends StatelessWidget {
  const _SpeedTab({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    return MattePanel(
      title: 'SPEED / DRIVE',
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: _SpeedBlock(label: 'BASE SPEED', value: app.speed.baseSpeed, min: 0, max: app.speed.maxSpeed,
                  onMinus: () => app.adjustBaseSpeed(-AppState.speedStep), onPlus: () => app.adjustBaseSpeed(AppState.speedStep),
                  onEdit: () => _editInt(context, title: 'Set Base Speed', initial: app.speed.baseSpeed, min: 0, max: app.speed.maxSpeed, onApply: app.setBaseSpeed))),
                const SizedBox(width: 10),
                Expanded(child: _SpeedBlock(label: 'MAX SPEED', value: app.speed.maxSpeed, min: app.speed.baseSpeed, max: 255,
                  onMinus: () => app.adjustMaxSpeed(-AppState.speedStep), onPlus: () => app.adjustMaxSpeed(AppState.speedStep),
                  onEdit: () => _editInt(context, title: 'Set Max Speed', initial: app.speed.maxSpeed, min: app.speed.baseSpeed, max: 255, onApply: app.setMaxSpeed))),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _InfoStrip(config: app.config),
          const SizedBox(height: 8),
          const Text(
            'Motor control is automatic PID line-follow only. No manual steering (competition rule).',
            style: TextStyle(fontSize: 9, color: AppColors.textDim, height: 1.3),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _CalTab extends StatelessWidget {
  const _CalTab({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    return MattePanel(
      title: 'LFS-16A CALIBRATION',
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: Tactile.recessed(radius: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      StatusLamp(
                        on: app.calibration.isRunning || app.calibration.state == CalibrationState.ready || app.calibration.state == CalibrationState.saved,
                        color: app.calibration.state == CalibrationState.error
                            ? AppColors.danger
                            : (app.calibration.isRunning ? AppColors.warn : AppColors.good),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          app.calibration.message,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _CalBar(progress: app.calibration.progressPercent, running: app.calibration.isRunning),
                  const SizedBox(height: 10),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Text(
                        _calDetail(app),
                        style: const TextStyle(fontSize: 10, color: AppColors.textMuted, height: 1.4),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TactileButton(
                  label: 'CALIBRATE',
                  subLabel: "SEND 'c'",
                  accent: AppColors.warn,
                  height: 52,
                  fontSize: 13,
                  onPressed: app.isConnected && !app.calibration.isRunning ? () => context.read<AppState>().beginCalibration() : null,
                  enabled: app.isConnected && !app.calibration.isRunning,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TactileButton(
                  label: 'TESTS',
                  subLabel: "SEND 't'",
                  accent: AppColors.accent,
                  height: 52,
                  fontSize: 13,
                  onPressed: app.isConnected ? () => context.read<AppState>().runHardwareTests() : null,
                  enabled: app.isConnected,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('SAVE not needed: TangentCode.cpp captures min/max during calibration sweep (RAM).', style: TextStyle(fontSize: 9, color: AppColors.textDim, height: 1.3)), 
        ],
      ),
    );
  }

  static String _calDetail(AppState app) {
    final t = app.telemetry;
    final hasMinMax = t.sensorMin != null && t.sensorMax != null;
    final minMax = hasMinMax ? 'Min/max received for all 16 channels.' : 'Min/max not received yet (firmware may not send SMIN/SMAX).';
    return '1) Press CALIBRATE (sends CAL:BEGIN).\n2) Sweep the sensor array over white surface and the black line so each channel sees both.\n3) Press SAVE (sends CAL:SAVE) to store min/max.\n\n$minMax';
  }
}

class _CalBar extends StatelessWidget {
  const _CalBar({required this.progress, required this.running});
  final int? progress;
  final bool running;

  @override
  Widget build(BuildContext context) {
    // While running with no percentage yet, show a small sliver (not a full
    // bar) so it is clear the sweep has started but progress is not known yet.
    final p = (progress ?? (running ? 2 : 0)).clamp(0, 100) / 100.0;
    return Container(
      height: 10,
      decoration: BoxDecoration(color: const Color(0xFF15181D), borderRadius: BorderRadius.circular(4), border: Border.all(color: const Color(0xFF2A2F36))),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: p == 0 ? 0.02 : p,
        child: Container(
          decoration: BoxDecoration(
            color: running ? AppColors.warn : AppColors.good,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
    );
  }
}

class _InfoStrip extends StatelessWidget {
  const _InfoStrip({required this.config});
  final RobotConfig config;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, String value) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFF23282F))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: AppColors.textDim, letterSpacing: 0.8)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.text)),
          ],
        ),
      );
    }

    return Row(
      children: [
        Expanded(child: chip('POLARITY', config.blackGivesLowerReading ? 'BLACK=LOW' : 'BLACK=HIGH')),
        const SizedBox(width: 8),
        Expanded(child: chip('L MOTOR REV', config.leftMotorReversed ? 'YES' : 'NO')),
        const SizedBox(width: 8),
        Expanded(child: chip('R MOTOR REV', config.rightMotorReversed ? 'YES' : 'NO')),
      ],
    );
  }
}

class _PidRow extends StatelessWidget {
  const _PidRow({
    required this.label,
    required this.value,
    required this.decimals,
    required this.onMM,
    required this.onM,
    required this.onP,
    required this.onPP,
    required this.onEdit,
  });

  final String label;
  final double value;
  final int decimals;
  final VoidCallback onMM;
  final VoidCallback onM;
  final VoidCallback onP;
  final VoidCallback onPP;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      // Account for container padding/border to avoid overflow on small phones.
      final innerW = (constraints.maxWidth - 14).clamp(120.0, constraints.maxWidth);
      final sideW = (innerW * 0.24).clamp(72.0, 112.0);
      const gap = 4.0;

      Widget btn(String t, VoidCallback onTap) => Expanded(
            child: SizedBox(
              height: 40,
              child: TactileButton(label: t, onPressed: onTap, height: 40, fontSize: 12, radius: 8),
            ),
          );

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFF23282F))),
        child: Row(
          children: [
            SizedBox(
              width: sideW,
              child: Row(children: [btn('--', onMM), const SizedBox(width: 4), btn('-', onM)]),
            ),
            const SizedBox(width: gap),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: AppColors.text)),
                  const SizedBox(height: 2),
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SevenSegmentDisplay(value: value.toStringAsFixed(decimals), height: 28, onTap: onEdit),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: gap),
            SizedBox(
              width: sideW,
              child: Row(children: [btn('+', onP), const SizedBox(width: 4), btn('++', onPP)]),
            ),
          ],
        ),
      );
    });
  }
}

class _SpeedBlock extends StatelessWidget {
  const _SpeedBlock({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onMinus,
    required this.onPlus,
    required this.onEdit,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFF23282F))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Tactile.engravedLabel.copyWith(fontSize: 10)),
          const SizedBox(height: 8),
          Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: SevenSegmentDisplay(value: value.toString().padLeft(3, ' '), height: 38, onTap: onEdit)))),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: TactileButton(label: '-', onPressed: value > min ? onMinus : null, enabled: value > min, height: 42, fontSize: 18)),
              const SizedBox(width: 10),
              Expanded(child: TactileButton(label: '+', onPressed: value < max ? onPlus : null, enabled: value < max, height: 42, fontSize: 18)),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _editNumber(
  BuildContext context, {
  required String title,
  required double initial,
  required double min,
  required double max,
  required int decimals,
  required ValueChanged<double> onApply,
}) async {
  final controller = TextEditingController(text: '');
  final result = await showDialog<double>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(title, style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w800, fontSize: 16)),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: false),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          style: const TextStyle(color: AppColors.text, fontSize: 20, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            hintText: initial.toStringAsFixed(decimals),
            hintStyle: const TextStyle(color: AppColors.textDim),
            filled: true,
            fillColor: AppColors.bg,
            enabledBorder: OutlineInputBorder(borderSide: const BorderSide(color: AppColors.bezel), borderRadius: BorderRadius.circular(8)),
            focusedBorder: OutlineInputBorder(borderSide: const BorderSide(color: AppColors.accent), borderRadius: BorderRadius.circular(8)),
            helperText: 'Range ${min.toStringAsFixed(decimals)} - ${max.toStringAsFixed(decimals)}',
            helperStyle: const TextStyle(color: AppColors.textDim),
          ),
          onSubmitted: (_) => Navigator.of(ctx).pop(double.tryParse(controller.text.trim())),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('CANCEL')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(double.tryParse(controller.text.trim())),
            child: const Text('APPLY'),
          ),
        ],
      );
    },
  );
  if (result == null) return;
  final clamped = result.clamp(min, max).toDouble();
  onApply(clamped);
}

Future<void> _editInt(
  BuildContext context, {
  required String title,
  required int initial,
  required int min,
  required int max,
  required ValueChanged<int> onApply,
}) async {
  final controller = TextEditingController(text: '');
  final result = await showDialog<int>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(title, style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w800, fontSize: 16)),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(color: AppColors.text, fontSize: 20, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            hintText: '$initial',
            hintStyle: const TextStyle(color: AppColors.textDim),
            filled: true,
            fillColor: AppColors.bg,
            enabledBorder: OutlineInputBorder(borderSide: const BorderSide(color: AppColors.bezel), borderRadius: BorderRadius.circular(8)),
            focusedBorder: OutlineInputBorder(borderSide: const BorderSide(color: AppColors.accent), borderRadius: BorderRadius.circular(8)),
            helperText: 'Range $min - $max',
            helperStyle: const TextStyle(color: AppColors.textDim),
          ),
          onSubmitted: (_) => Navigator.of(ctx).pop(int.tryParse(controller.text.trim())),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('CANCEL')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(int.tryParse(controller.text.trim())),
            child: const Text('APPLY'),
          ),
        ],
      );
    },
  );
  if (result == null) return;
  final clamped = result.clamp(min, max);
  onApply(clamped);
}
