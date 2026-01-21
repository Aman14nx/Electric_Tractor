// lib/navigation.dart
import 'package:flutter/material.dart';

// Keep no-op callbacks for backward compatibility.
void _noop() {}
void _noopSet(bool _) {}

class NavigationBarApp extends StatelessWidget {
  final int linkPct; // 0..100
  final int batteryPct; // 0..100
  final String mode;
  final VoidCallback onToggleMode;

  // Controller state passed from main
  final bool jsConnected;

  // Opens the bottom sheet config
  final VoidCallback onOpenController;

  // Toggle connection (main.dart already checks hardware)
  final VoidCallback onToggleControllerConnection;

  // Optional direct setter (also wired from main.dart)
  final ValueChanged<bool> onSetControllerConnected;

  const NavigationBarApp({
    super.key,
    required this.linkPct,
    required this.batteryPct,
    required this.mode,
    required this.onToggleMode,
    required this.jsConnected,
    required this.onOpenController,
    this.onToggleControllerConnection = _noop,
    this.onSetControllerConnected = _noopSet,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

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

        const SizedBox(width: 8),

        // ✅ MODE CHIP (tap)
        _ModeChip(mode: mode, onTap: onToggleMode),

        const SizedBox(width: 8),

        // ✅ MODE BUTTON (explicit) — in case you want a clear button too
        TextButton.icon(
          onPressed: onToggleMode,
          icon: const Icon(Icons.swap_horiz, size: 18),
          label: const Text('Mode'),
        ),

        const SizedBox(width: 8),

        // ✅ CONNECT / DISCONNECT BUTTON
        // Uses the callback from main.dart (which does hardware gating)
        FilledButton.tonalIcon(
          onPressed: () {
            // Prefer the existing toggle handler if provided.
            // If you want to force using the setter, swap these lines.
            onToggleControllerConnection();

            // Alternative:
            // onSetControllerConnected(!jsConnected);
          },
          icon: Icon(
            jsConnected ? Icons.link_off : Icons.link,
            size: 18,
          ),
          label: Text(jsConnected ? 'Disconnect' : 'Connect'),
        ),

        const SizedBox(width: 8),

        // ✅ CONTROLLER SETTINGS BUTTON (kept)
        Stack(
          clipBehavior: Clip.none,
          children: [
            IconButton(
              tooltip: 'Controller settings',
              icon: const Icon(Icons.videogame_asset),
              onPressed: onOpenController,
            ),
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
                      color: (jsConnected ? Colors.green : Colors.red)
                          .withOpacity(0.5),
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
