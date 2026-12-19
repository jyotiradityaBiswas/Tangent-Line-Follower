import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/robot_models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/seven_segment_display.dart';
import '../widgets/tactile_widgets.dart';

class MainScreen extends StatelessWidget {
  const MainScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final running = app.runState == RunState.running;
    final paused = app.runState == RunState.paused;
    final canStart = app.isConnected && !running;
    final canPause = app.isConnected && (running || paused);
    final canStop = app.isConnected && (running || paused);

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 6,
            child: MattePanel(
              title: 'RUN TIMER',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SevenSegmentDisplay(value: formatElapsed(app.elapsed), height: 92, label: 'MM:SS.mmm'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    _Tag('MAX 03:00'),
                    const SizedBox(width: 8),
                    _Tag(app.runState.name.toUpperCase()),
                    const Spacer(),
                    _Tag(app.isConnected ? 'BLE LIVE' : 'OFFLINE'),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: TactileButton(label: 'START', subLabel: 'RUN', accent: AppColors.good, height: 72, fontSize: 20, onPressed: canStart ? () => context.read<AppState>().start() : null, enabled: canStart)),
                    const SizedBox(width: 10),
                    Expanded(child: TactileButton(label: paused ? 'RESUME' : 'PAUSE', subLabel: 'HOLD', accent: AppColors.warn, height: 72, fontSize: 16, onPressed: canPause ? () => context.read<AppState>().pause() : null, enabled: canPause)),
                    const SizedBox(width: 10),
                    Expanded(child: TactileButton(label: 'STOP', subLabel: 'END', accent: AppColors.danger, height: 72, fontSize: 20, onPressed: canStop ? () => context.read<AppState>().stop() : null, enabled: canStop)),
                  ]),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: Column(
              children: [
                Expanded(
                  child: MattePanel(
                    title: 'STATUS',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _InfoRow('ROBOT', app.deviceName ?? 'Tangent'),
                        _InfoRow('MODE', app.isConnected ? 'Real BLE' : 'Disconnected'),
                        _InfoRow('PWM L/R', '${app.telemetry.pwmLeft} / ${app.telemetry.pwmRight}'),
                        _InfoRow('BEST', app.bestLap == null ? '--:--.---' : formatElapsed(app.bestLap!)),
                        _InfoRow('RUNS', '${app.history.length}'),
                        const Spacer(),
                        const Text('Real hardware controls: s/p/c/t over BLE. No manual steering.', style: TextStyle(fontSize: 10, color: AppColors.textDim, height: 1.4)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.t);
  final String t;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(4), border: Border.all(color: const Color(0xFF22262D))),
      child: Text(t, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: AppColors.textMuted)),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.k, this.v);
  final String k; final String v;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        SizedBox(width: 64, child: Text(k, style: Tactile.engravedLabel.copyWith(fontSize: 9))),
        Expanded(child: Text(v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text), overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}

