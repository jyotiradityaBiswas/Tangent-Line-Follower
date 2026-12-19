import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/tactile_widgets.dart';

class ConsoleScreen extends StatefulWidget {
  const ConsoleScreen({super.key});
  @override
  State<ConsoleScreen> createState() => _ConsoleScreenState();
}

class _ConsoleScreenState extends State<ConsoleScreen> {
  final List<String> _lines = <String>[];
  final ScrollController _scroll = ScrollController();
  StreamSubscription<String>? _sub;
  bool _autoScroll = true;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _lines.addAll(app.logs);
    _sub = app.serialLogStream.listen((line) {
      if (!mounted) return;
      setState(() {
        _lines.add(line);
        if (_lines.length > 500) _lines.removeRange(0, _lines.length - 500);
      });
      if (_autoScroll) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
        });
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: MattePanel(
        title: 'ROBOT CONSOLE (LIVE BLE)',
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('${_lines.length} lines', style: const TextStyle(fontSize: 10, color: AppColors.textMuted, fontWeight: FontWeight.w700)),
                const SizedBox(width: 12),
                _chip('AUTO-SCROLL', _autoScroll, () => setState(() => _autoScroll = !_autoScroll)),
                const Spacer(),
                SizedBox(width: 90, height: 34, child: TactileButton(label: 'CLEAR', height: 34, fontSize: 10, onPressed: () => setState(_lines.clear))),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: Tactile.recessed(radius: 8),
                child: _lines.isEmpty
                    ? const Center(child: Text('No output yet. Connect to Tangent-ESP32 over BLE.', style: TextStyle(color: AppColors.textDim, fontSize: 12)))
                    : ListView.builder(
                        controller: _scroll,
                        itemCount: _lines.length,
                        itemBuilder: (context, i) {
                          final line = _lines[i];
                          final isRx = line.startsWith('RX<');
                          final isTx = line.startsWith('TX>');
                          final color = isRx ? const Color(0xFF9FD3A5) : (isTx ? const Color(0xFFF0C987) : AppColors.textMuted);
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1),
                            child: Text(line, style: TextStyle(fontSize: 10, height: 1.25, color: color, fontFamily: 'monospace')),
                          );
                        },
                      ),
              ),
            ),
            const SizedBox(height: 6),
            const Text('Shows raw lines received from ESP32 over BLE notifications (and TX commands).', style: TextStyle(fontSize: 9, color: AppColors.textDim)),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback tap) {
    return GestureDetector(
      onTap: tap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: on ? const Color(0xFF1D2128) : AppColors.bg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: on ? AppColors.accent.withValues(alpha: 0.5) : const Color(0xFF23282F)),
        ),
        child: Text(label, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: on ? AppColors.accent : AppColors.textDim)),
      ),
    );
  }
}
