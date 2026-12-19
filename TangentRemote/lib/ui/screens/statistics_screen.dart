import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/robot_models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/tactile_widgets.dart';

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final t = app.telemetry;
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          _SubTabs(labels: const ['SENSORS', 'STATUS', 'HISTORY'], index: _tab, onChanged: (i) => setState(() => _tab = i)),
          const SizedBox(height: 8),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                _SensorsTab(telemetry: t),
                _StatusTab(app: app),
                _HistoryTab(app: app),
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
                child: Text(labels[i], style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.1, color: i == index ? AppColors.accent : AppColors.textMuted)),
              ),
            ),
          ),
          if (i != labels.length - 1) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

class _SensorsTab extends StatelessWidget {
  const _SensorsTab({required this.telemetry});
  final Telemetry telemetry;
  @override
  Widget build(BuildContext context) {
    final t = telemetry;
    return MattePanel(
      title: 'IR ARRAY (S0-S15)',
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _IrArray(sensors: t.sensors, strengths: t.calibratedValues),
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 6, children: const [
            _Legend(color: AppColors.accent, label: 'LINE'),
            _Legend(color: Color(0xFF2B2F36), label: 'EMPTY'),
            _Legend(color: AppColors.warn, label: 'BAR = STRENGTH'),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _SectionLabel('RAW / CALIBRATED / MIN-MAX'),
                  const SizedBox(height: 6),
                  _SensorTable(telemetry: t),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusTab extends StatelessWidget {
  const _StatusTab({required this.app});
  final AppState app;
  @override
  Widget build(BuildContext context) {
    final t = app.telemetry;
    final cfg = app.config;
    return MattePanel(
      title: 'LINE / ROBOT STATUS',
      padding: const EdgeInsets.all(10),
      child: SingleChildScrollView(
        child: Column(
          children: [
            _MetricRow(label: 'LINE POSITION', value: t.lineLost ? 'LOST (99999)' : t.linePosition.toStringAsFixed(0), accent: t.lineLost ? AppColors.danger : null),
            _MetricRow(label: 'ERROR (CENTER=0)', value: t.lineLost ? '---' : t.lineError.toStringAsFixed(0), accent: t.lineLost ? AppColors.danger : (t.lineError.abs() < 600 ? AppColors.good : AppColors.warn)),
            _MetricRow(label: 'SENSORS ACTIVE', value: '${t.activeCount} / 16'),
            _MetricRow(label: 'LOOP RATE', value: t.loopHz > 0 ? '${t.loopHz.toStringAsFixed(0)} Hz' : '--'),
            _MetricRow(label: 'BLE HEALTH', value: '${(t.packetHealth * 100).clamp(0, 100).toStringAsFixed(0)} %',
                accent: t.packetHealth > 0.8 ? AppColors.good : (t.packetHealth > 0.4 ? AppColors.warn : AppColors.danger)),
            const Divider(height: 18),
            _MetricRow(label: 'POLARITY', value: cfg.polarityLabel),
            _MetricRow(label: 'LEFT MOTOR REV', value: cfg.leftMotorReversed ? 'YES' : 'NO'),
            _MetricRow(label: 'RIGHT MOTOR REV', value: cfg.rightMotorReversed ? 'YES' : 'NO'),
            _MetricRow(label: 'CALIBRATION', value: app.calibration.state.name.toUpperCase(),
                accent: app.calibration.state == CalibrationState.ready || app.calibration.state == CalibrationState.saved ? AppColors.good : (app.calibration.state == CalibrationState.running ? AppColors.warn : AppColors.textMuted)),
            const SizedBox(height: 10),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Note: Raw/strength/min/max need firmware messages (SRAW/SCAL/SMIN/SMAX). SENS/STAT works with the compact protocol.',
                style: TextStyle(fontSize: 9, color: AppColors.textDim, height: 1.3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({required this.app});
  final AppState app;
  @override
  Widget build(BuildContext context) {
    return MattePanel(
      title: 'RUN HISTORY',
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          _MetricRow(label: 'BEST LAP', value: app.bestLap == null ? '--:--.---' : formatElapsed(app.bestLap!)),
          _MetricRow(label: 'RUNS', value: '${app.history.length}'),
          const SizedBox(height: 6),
          Expanded(
            child: app.history.isEmpty
                ? const Center(child: Text('No runs yet', style: TextStyle(color: AppColors.textDim, fontSize: 12)))
                : ListView.builder(
                    itemCount: app.history.length,
                    itemBuilder: (context, i) {
                      final r = app.history[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Text('#${app.history.length - i}', style: const TextStyle(color: AppColors.textDim, fontSize: 10, fontWeight: FontWeight.w700)),
                            const SizedBox(width: 10),
                            Expanded(child: Text(formatElapsed(r.duration), style: const TextStyle(fontSize: 13, color: AppColors.text, fontWeight: FontWeight.w600))),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TactileButton(
                  label: 'CLEAR LAST',
                  height: 40,
                  fontSize: 10,
                  accent: AppColors.warn,
                  onPressed: app.history.isEmpty ? null : () => context.read<AppState>().clearLastLap(),
                  enabled: app.history.isNotEmpty,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TactileButton(
                  label: 'CLEAR ALL',
                  height: 40,
                  fontSize: 10,
                  onPressed: app.history.isEmpty ? null : () => context.read<AppState>().resetStats(),
                  enabled: app.history.isNotEmpty,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    return Text(text, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: AppColors.textMuted));
  }
}

class _SensorTable extends StatelessWidget {
  const _SensorTable({required this.telemetry});
  final Telemetry telemetry;

  @override
  Widget build(BuildContext context) {
    final raw = telemetry.rawValues;
    final cal = telemetry.calibratedValues;
    final minV = telemetry.sensorMin;
    final maxV = telemetry.sensorMax;
    return Container(
      decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFF23282F))),
      child: Column(
        children: [
          for (int i = 0; i < 16; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(border: i == 15 ? null : const Border(bottom: BorderSide(color: Color(0xFF1A1F26)))),
              child: Row(
                children: [
                  SizedBox(width: 28, child: Text('S$i', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: telemetry.sensors[i] ? AppColors.accent : AppColors.textDim))),
                  Expanded(child: _cell('RAW', raw != null && i < raw.length ? '${raw[i]}' : '--')),
                  Expanded(child: _cell('STR', cal != null && i < cal.length ? '${cal[i]}' : (telemetry.sensors[i] ? 'ON' : 'OFF'))),
                  Expanded(child: _cell('MIN', minV != null && i < minV.length ? '${minV[i]}' : '--')),
                  Expanded(child: _cell('MAX', maxV != null && i < maxV.length ? '${maxV[i]}' : '--')),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _cell(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          Text('$label ', style: const TextStyle(fontSize: 8, color: AppColors.textDim, fontWeight: FontWeight.w700)),
          Flexible(child: Text(value, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, color: AppColors.text, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}

class _IrArray extends StatelessWidget {
  const _IrArray({required this.sensors, this.strengths});
  final List<bool> sensors;
  final List<int>? strengths;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
      decoration: Tactile.recessed(radius: 8),
      child: Column(
        children: [
          LayoutBuilder(builder: (context, constraints) {
            const gap = 4.0;
            const totalGap = gap * 15;
            final raw = (constraints.maxWidth - totalGap) / 16.0;
            final dot = raw.clamp(14.0, 28.0);
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (int i = 0; i < 16; i++)
                  _SensorDot(index: i, active: i < sensors.length ? sensors[i] : false, size: dot),
              ],
            );
          }),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, constraints) {
            const gap = 4.0;
            const totalGap = gap * 15;
            final raw = (constraints.maxWidth - totalGap) / 16.0;
            final w = raw.clamp(14.0, 28.0);
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (int i = 0; i < 16; i++)
                  SizedBox(
                    width: w,
                    child: Column(
                      children: [
                        Container(
                          height: 24,
                          width: 6,
                          decoration: BoxDecoration(color: const Color(0xFF1A1D22), borderRadius: BorderRadius.circular(2)),
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            height: 24 * _strengthFor(i),
                            width: 6,
                            decoration: BoxDecoration(
                              color: (i < sensors.length && sensors[i]) ? AppColors.accent : const Color(0xFF3A3F47),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text('S$i', style: const TextStyle(fontSize: 7, color: AppColors.textDim, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }

  double _strengthFor(int i) {
    if (strengths != null && i < strengths!.length) {
      return (strengths![i].clamp(0, 1000) / 1000.0);
    }
    if (i < sensors.length && sensors[i]) return 1.0;
    return 0.08;
  }
}

class _SensorDot extends StatelessWidget {
  const _SensorDot({required this.index, required this.active, required this.size});
  final int index;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.accent : const Color(0xFF2B2F36);
    return SizedBox(
      width: size,
      child: Column(
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: const Color(0xFF0A0A0A), width: 1),
              boxShadow: active
                  ? [BoxShadow(color: AppColors.accent.withValues(alpha: 0.5), blurRadius: 8, spreadRadius: 0.5)]
                  : const [BoxShadow(color: Colors.black54, offset: Offset(0, 1), blurRadius: 2)],
              gradient: RadialGradient(
                center: const Alignment(-0.3, -0.3),
                colors: active
                    ? [const Color(0xFFFFC08A), AppColors.accent, const Color(0xFF6A2F12)]
                    : const [Color(0xFF3A3F47), Color(0xFF20242A)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textMuted, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
      ],
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.label, required this.value, this.accent});
  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textMuted, letterSpacing: 0.8))),
          Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: accent ?? AppColors.text)),
        ],
      ),
    );
  }
}

