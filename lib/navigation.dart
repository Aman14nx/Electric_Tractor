// lib/navigation.dart
import 'package:flutter/material.dart';

// Keep no-op callbacks for backward compatibility.
// (They’re unused now, but we keep the signature stable.)
void _noop() {}
void _noopSet(bool _) {}

class NavigationBarApp extends StatelessWidget {
  final int linkPct; // 0..100
  final int batteryPct; // 0..100
  final String mode;
  final VoidCallback onToggleMode;

  // Kept for API compatibility, but nav no longer manages connection state.
  final bool jsConnected;
  final VoidCallback onOpenController;

  // Kept for API compatibility; not used in the nav anymore.
  final VoidCallback onToggleControllerConnection;
  final ValueChanged<bool> onSetControllerConnected;

  const NavigationBarApp({
    super.key,
    required this.linkPct,
    required this.batteryPct,
    required this.mode,
    required this.onToggleMode,
    required this.jsConnected,
    required this.onOpenController,
    this.onToggleControllerConnection = _noop, // no-op now
    this.onSetControllerConnected = _noopSet,  // no-op now
  });

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('Electric Tractor'),
      actions: [
        // Link %
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              const Icon(Icons.settings_input_antenna, size: 20),
              const SizedBox(width: 6),
              Text('$linkPct%'),
            ],
          ),
        ),

        // Battery %
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              const Icon(Icons.battery_full, size: 20),
              const SizedBox(width: 6),
              Text('$batteryPct%'),
            ],
          ),
        ),

        // Mode chip
        const SizedBox(width: 8),
        _ModeChip(mode: mode, onTap: onToggleMode),
        const SizedBox(width: 8),

        // Simple controller button (opens config only; no connect/disconnect here)
        Stack(
          clipBehavior: Clip.none,
          children: [
            IconButton(
              tooltip: 'Controller settings',
              icon: const Icon(Icons.videogame_asset),
              onPressed: onOpenController,
            ),
            // Keep a tiny status dot for visual hint,
            // but it’s just reflecting jsConnected passed from main.
            Positioned(
              right: 6,
              top: 6,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: jsConnected ? Colors.green : Colors.red,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: (jsConnected ? Colors.green : Colors.red).withOpacity(0.5),
                      blurRadius: 6,
                      spreadRadius: 0.5,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        const SizedBox(width: 8),
      ],
    );
  }
}

class _ModeChip extends StatelessWidget {
  final String mode;
  final VoidCallback onTap;
  const _ModeChip({required this.mode, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: scheme.secondaryContainer,
        ),
        child: Row(
          children: [
            Icon(Icons.terrain, size: 18, color: scheme.onSecondaryContainer),
            const SizedBox(width: 6),
            Text(
              mode,
              style: TextStyle(color: scheme.onSecondaryContainer),
            ),
          ],
        ),
      ),
    );
  }
}
