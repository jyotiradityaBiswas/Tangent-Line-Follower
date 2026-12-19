import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/robot_models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'screens/calibration_screen.dart';
import 'screens/console_screen.dart';
import 'screens/main_screen.dart';
import 'screens/statistics_screen.dart';
import 'widgets/tactile_widgets.dart';

/// Root scaffold with a toggleable slide-out side menu (drawer) and compact
/// top bar. Navigation is between Main / Calibration / Statistics.
class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  int _index = 0;

  static const _items = [
    _NavItem(label: 'Main', subtitle: 'Run & stopwatch', icon: Icons.play_circle_outline),
    _NavItem(label: 'Calibration', subtitle: 'PID & sensors', icon: Icons.tune),
    _NavItem(label: 'Statistics', subtitle: 'IR array & telemetry', icon: Icons.insights),
    _NavItem(label: 'Console', subtitle: 'Live serial output', icon: Icons.terminal),
  ];

  void _toggleDrawer() {
    final state = _scaffoldKey.currentState;
    if (state == null) return;
    if (state.isDrawerOpen) {
      Navigator.of(context).pop();
    } else {
      state.openDrawer();
    }
  }

  void _select(int i) {
    setState(() => _index = i);
    Navigator.of(context).maybePop(); // close drawer on selection
  }

  @override
  Widget build(BuildContext context) {
    final title = _items[_index].label;
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AppColors.bg,
      drawer: _SideMenu(selectedIndex: _index, items: _items, onSelect: _select, onClose: () => Navigator.of(context).maybePop()),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(56),
        child: _TopBar(title: title, onMenuTap: _toggleDrawer),
      ),
      body: SafeArea(
        child: IndexedStack(
          index: _index,
          children: const [MainScreen(), CalibrationScreen(), StatisticsScreen(), ConsoleScreen()],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget implements PreferredSizeWidget {
  const _TopBar({required this.title, required this.onMenuTap});
  final String title;
  final VoidCallback onMenuTap;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: Color(0xFF0A0B0D), width: 1)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                SizedBox(width: 44, height: 44, child: TactileButton(label: '', icon: Icons.menu_rounded, onPressed: onMenuTap, height: 44, width: 44, radius: 8)),
                const SizedBox(width: 10),
                Expanded(child: Text(title.toUpperCase(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: 1.8, color: AppColors.text))),
                const _ConnectionPill(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionPill extends StatelessWidget {
  const _ConnectionPill();

  @override
  Widget build(BuildContext context) {
    final status = context.select<AppState, ConnectionStatus>((a) => a.connectionStatus);
    final name = context.select<AppState, String?>((a) => a.deviceName);
    final (label, color, on) = switch (status) {
      ConnectionStatus.connected => ('BLE', AppColors.good, true),
      ConnectionStatus.connecting => ('...', AppColors.warn, true),
      ConnectionStatus.scanning => ('SCAN', AppColors.warn, true),
      ConnectionStatus.disconnected => ('OFF', AppColors.textDim, false),
    };
    return GestureDetector(
      onTap: () => _showConnectionSheet(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: Tactile.recessed(radius: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          StatusLamp(on: on, color: color, size: 8),
          const SizedBox(width: 8),
          Text(status == ConnectionStatus.connected ? (name ?? label) : label,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.0, color: color)),
        ]),
      ),
    );
  }

  void _showConnectionSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => const _ConnectionSheet(),
    );
  }
}

class _ConnectionSheet extends StatelessWidget {
  const _ConnectionSheet();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final busy = app.connectionStatus == ConnectionStatus.scanning || app.connectionStatus == ConnectionStatus.connecting;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom + MediaQuery.viewPaddingOf(context).bottom;
    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 12, 14, 14 + bottomInset),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.bezel, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 10),
          const Text('BLE CONNECTION (REAL HARDWARE)', style: Tactile.panelTitle),
          const SizedBox(height: 6),
          const Text(
            'Connects directly to Tangent-ESP32 over Bluetooth LE (service FFE0). No mock data.',
            style: TextStyle(fontSize: 10, color: AppColors.textMuted, height: 1.25),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: Tactile.recessed(radius: 8),
            child: Row(
              children: [
                StatusLamp(on: app.isConnected, color: app.isConnected ? AppColors.good : AppColors.textDim),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(app.connectionStatus.name.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.text)),
                      const SizedBox(height: 2),
                      Text(app.statusDetail ?? (app.deviceName ?? 'No device'), style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFF23282F))),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: app.selectedPort,
                      isExpanded: true,
                      dropdownColor: AppColors.surface,
                      hint: const Text('Select BLE device (or auto-detect Tangent)', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                      items: [for (final p in app.ports) DropdownMenuItem(value: p, child: Text(p, style: const TextStyle(color: AppColors.text)))],
                      onChanged: busy ? null : (v) => context.read<AppState>().setSelectedPort(v),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(width: 84, height: 36, child: TactileButton(label: 'REFRESH', fontSize: 10, height: 36, onPressed: busy ? null : () => context.read<AppState>().scan(), enabled: !busy)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TactileButton(
                  label: 'CONNECT',
                  subLabel: 'PAIR BLE',
                  height: 48,
                  fontSize: 12,
                  accent: AppColors.good,
                  onPressed: busy || app.isConnected ? null : () => context.read<AppState>().connect(),
                  enabled: !busy && !app.isConnected,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TactileButton(
                  label: 'DISCONNECT',
                  subLabel: 'DROP BLE',
                  height: 48,
                  fontSize: 11,
                  accent: AppColors.danger,
                  onPressed: app.isConnected || busy ? () => context.read<AppState>().disconnect() : null,
                  enabled: app.isConnected || busy,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text('Tip: power ESP32 ? REFRESH ? select Tangent-ESP32 ? CONNECT. Live output is in Console.', style: TextStyle(fontSize: 9, color: AppColors.textDim, height: 1.25)),
        ],
      ),
      ),
    );
  }
}

class _SideMenu extends StatelessWidget {
  const _SideMenu({
    required this.selectedIndex,
    required this.items,
    required this.onSelect,
    required this.onClose,
  });

  final int selectedIndex;
  final List<_NavItem> items;
  final ValueChanged<int> onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: AppColors.surface,
      width: 290,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(right: Radius.circular(0))),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
              decoration: const BoxDecoration(
                color: AppColors.panel,
                border: Border(bottom: BorderSide(color: Color(0xFF0A0B0D))),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: Tactile.recessed(radius: 8),
                    child: const Center(child: Text('T', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.accent))),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('TANGENT', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 2.4, color: AppColors.text)),
                        SizedBox(height: 2),
                        Text('ESP32-WROOM-32 â€¢ LFS-16A', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.textMuted, letterSpacing: 1.0)),
                      ],
                    ),
                  ),
                  IconButton(onPressed: onClose, icon: const Icon(Icons.close, color: AppColors.textMuted)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text('SECTIONS', style: Tactile.engravedLabel),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 12),
                children: [
                  for (int i = 0; i < items.length; i++)
                    _MenuTile(
                      item: items[i],
                      selected: i == selectedIndex,
                      onTap: () => onSelect(i),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.item, required this.selected, required this.onTap});
  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: selected ? const Color(0xFF1D2128) : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: selected ? AppColors.accent.withOpacity(0.35) : Colors.transparent),
            ),
            child: Row(
              children: [
                Icon(item.icon, size: 20, color: selected ? AppColors.accent : AppColors.textMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: selected ? AppColors.text : AppColors.textMuted)),
                      const SizedBox(height: 2),
                      Text(item.subtitle, style: const TextStyle(fontSize: 10, color: AppColors.textDim)),
                    ],
                  ),
                ),
                if (selected)
                  Container(width: 4, height: 24, decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  final String label;
  final String subtitle;
  final IconData icon;
  const _NavItem({required this.label, required this.subtitle, required this.icon});
}

