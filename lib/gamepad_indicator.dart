// lib/gamepad_indicator.dart
import 'package:flutter/material.dart';
import 'gamepad_service.dart';

class GamepadIndicator extends StatelessWidget {
  const GamepadIndicator({
    super.key,
    this.alignment = Alignment.topCenter,
    this.showWaitAfter = const Duration(seconds: 4),
    this.padding = const EdgeInsets.all(12),
    this.allowPointerEvents = false,
    this.showFlavorLine = true,
  });

  final Alignment alignment;
  final Duration showWaitAfter;
  final EdgeInsets padding;
  final bool allowPointerEvents;

  /// ✅ Shows: Setting / Detected (Auto) / Effective
  final bool showFlavorLine;

  String _shortFlavor(ControllerFlavor f) {
    switch (f) {
      case ControllerFlavor.auto:
        return 'Auto';
      case ControllerFlavor.psLike:
        return 'PlayStation';
      case ControllerFlavor.xboxLike:
        return 'Xbox';
      case ControllerFlavor.logitechLike:
        return 'Logitech';
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Align(
      alignment: alignment,
      child: Padding(
        padding: padding,
        child: IgnorePointer(
          ignoring: !allowPointerEvents,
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

                  // LEFT BLOCK: Name + (optional) flavor line
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Name / waiting text
                      ValueListenableBuilder<DateTime>(
                        valueListenable: GamepadService.instance.lastEventAt,
                        builder: (context, lastAt, _) {
                          final idle =
                              DateTime.now().difference(lastAt) > showWaitAfter;

                          return ValueListenableBuilder<String?>(
                            valueListenable:
                                GamepadService.instance.connectedName,
                            builder: (context, name, __) => Text(
                              idle
                                  ? 'Waiting for controller…'
                                  : (name ?? 'Controller'),
                              style: TextStyle(
                                color: idle
                                    ? scheme.onSurfaceVariant
                                    : scheme.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          );
                        },
                      ),

                      if (showFlavorLine) ...[
                        const SizedBox(height: 2),

                        // Flavor line: Setting / Detected (if Auto) / Effective
                        ValueListenableBuilder<ControllerFlavor>(
                          valueListenable:
                              GamepadService.instance.controllerFlavor,
                          builder: (context, setting, _) {
                            return ValueListenableBuilder<ControllerFlavor>(
                              valueListenable:
                                  GamepadService.instance.detectedFlavor,
                              builder: (context, detected, __) {
                                return ValueListenableBuilder<ControllerFlavor>(
                                  valueListenable:
                                      GamepadService.instance.effectiveFlavor,
                                  builder: (context, effective, ___) {
                                    final settingTxt = _shortFlavor(setting);
                                    final detectedTxt = _shortFlavor(detected);
                                    final effectiveTxt = _shortFlavor(effective);

                                    final text = (setting ==
                                            ControllerFlavor.auto)
                                        ? 'Mode: $settingTxt • Detected: $detectedTxt'
                                        : 'Mode: $settingTxt';

                                    // small hint if forced mode != effective (rare)
                                    final showEffective =
                                        (setting == ControllerFlavor.auto &&
                                            effective != detected) ||
                                            (setting != ControllerFlavor.auto &&
                                                effective != setting);

                                    return Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          text,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: scheme.onSurfaceVariant,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (showEffective) ...[
                                          const SizedBox(width: 6),
                                          Text(
                                            '• UI: $effectiveTxt',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: scheme.onSurfaceVariant,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ],
                                    );
                                  },
                                );
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),

                  const SizedBox(width: 12),

                  // RIGHT BLOCK: Last button pressed
                  ValueListenableBuilder<String?>(
                    valueListenable: GamepadService.instance.lastPressed,
                    builder: (context, btn, _) {
                      final showing = btn != null;
                      return AnimatedOpacity(
                        duration: const Duration(milliseconds: 120),
                        opacity: showing ? 1 : 0.25,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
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
