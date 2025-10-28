// lib/gamepad_indicator.dart
import 'package:flutter/material.dart';
import 'gamepad_service.dart';

class GamepadIndicator extends StatelessWidget {
  const GamepadIndicator({
    super.key,
    this.alignment = Alignment.topCenter, // put it in the middle top by default
    this.showWaitAfter = const Duration(seconds: 4),
    this.padding = const EdgeInsets.all(12),
    this.allowPointerEvents = false, // true if you want to tap the chip
  });

  final Alignment alignment;
  final Duration showWaitAfter;
  final EdgeInsets padding;
  final bool allowPointerEvents;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Align(
      alignment: alignment,
      child: Padding(
        padding: padding,
        child: IgnorePointer(
          ignoring: !allowPointerEvents, // <- lets clicks go to the nav bar
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(12),
            color: scheme.surface.withOpacity(0.90),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.videogame_asset_outlined, size: 18),
                  const SizedBox(width: 8),
                  // Name / waiting text
                  ValueListenableBuilder<DateTime>(
                    valueListenable: GamepadService.instance.lastEventAt,
                    builder: (context, lastAt, _) {
                      final idle = DateTime.now().difference(lastAt) > showWaitAfter;
                      return ValueListenableBuilder<String?>(
                        valueListenable: GamepadService.instance.connectedName,
                        builder: (context, name, __) => Text(
                          idle ? 'Waiting for controller…' : (name ?? 'Controller'),
                          style: TextStyle(
                            color: idle ? scheme.onSurfaceVariant : scheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 12),
                  // Last button pressed
                  ValueListenableBuilder<String?>(
                    valueListenable: GamepadService.instance.lastPressed,
                    builder: (context, btn, _) {
                      final showing = btn != null;
                      return AnimatedOpacity(
                        duration: const Duration(milliseconds: 120),
                        opacity: showing ? 1 : 0.25,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: scheme.outline),
                          ),
                          child: Text(
                            showing ? btn! : 'Press a button',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
