// lib/controller_setup.dart
import 'package:flutter/material.dart';
import 'controller_store.dart';
import 'gamepad_service.dart'; // ControllerFlavor + GamepadService.instance

/// Controller mapping sheet.
class ControllerSetupSheet extends StatefulWidget {
  const ControllerSetupSheet({super.key});

  @override
  State<ControllerSetupSheet> createState() => _ControllerSetupSheetState();
}

class _ControllerSetupSheetState extends State<ControllerSetupSheet> {
  // === Actions available to assign ===
  final List<String> _actions = const [
    // Safety / global
    'E-STOP',
    'Mode Toggle',

    // Analog controls
    'Steering (L)',
    'Speed (R)',

    // Speed (throttle nudges via buttons)
    'Throttle +',
    'Throttle −',

    // Presets
    'Preset +',
    'Preset −',

    // Link mock actions
    'Boost Link',
    'Drop Link',

    // Camera
    'Camera Angle +',
    'Camera Angle −',
    'Flip Camera',

    // Servo (typically D-Pad)
    'Servo ↑',
    'Servo ↓',
    'Servo ←',
    'Servo →',
  ];

  // action -> canonical input (store canonical, not label)
  late Map<String, String?> _mapping;

  bool _saving = false;
  bool _loadedFromStore = false;

  // Defaults (canonical values)
  Map<String, String?> get _defaultMap => {
        // Safety/global
        'E-STOP': 'X',
        'Mode Toggle': 'CIRCLE',

        // Analog defaults
        'Steering (L)': 'LEFT_X',
        'Speed (R)': 'RIGHT_Y',

        // Button nudges / presets
        'Throttle +': 'R2',
        'Throttle −': 'L2',
        'Preset +': 'R1',
        'Preset −': 'L1',

        // Link mock
        'Boost Link': 'TRIANGLE',
        'Drop Link': 'SQUARE',

        // Camera & Servo
        'Camera Angle +': 'DPAD_UP',
        'Camera Angle −': 'DPAD_DOWN',
        'Flip Camera': 'DPAD_RIGHT',
        'Servo ↑': 'DPAD_UP',
        'Servo ↓': 'DPAD_DOWN',
        'Servo ←': 'DPAD_LEFT',
        'Servo →': 'DPAD_RIGHT',
      };

  // ✅ Use effectiveFlavor so Auto (detected) also changes the UI
  bool get _isXboxStyle {
    final flavor = GamepadService.instance.effectiveFlavor.value;
    return flavor == ControllerFlavor.xboxLike ||
        flavor == ControllerFlavor.logitechLike;
  }

  /// Build the button/axis options list based on current controller flavor.
  List<_BtnOption> get _btnOptions {
    final xbox = _isXboxStyle;

    return [
      // D-Pad
      const _BtnOption(label: 'D-Pad ↑', canonical: 'DPAD_UP'),
      const _BtnOption(label: 'D-Pad ↓', canonical: 'DPAD_DOWN'),
      const _BtnOption(label: 'D-Pad ←', canonical: 'DPAD_LEFT'),
      const _BtnOption(label: 'D-Pad →', canonical: 'DPAD_RIGHT'),

      // Shoulders / triggers
      _BtnOption(label: xbox ? 'LB' : 'L1', canonical: 'L1'),
      _BtnOption(label: xbox ? 'RB' : 'R1', canonical: 'R1'),
      _BtnOption(label: xbox ? 'LT' : 'L2', canonical: 'L2'),
      _BtnOption(label: xbox ? 'RT' : 'R2', canonical: 'R2'),

      // Sticks pressed
      _BtnOption(label: xbox ? 'LS (Press)' : 'L3', canonical: 'L3'),
      _BtnOption(label: xbox ? 'RS (Press)' : 'R3', canonical: 'R3'),

      // System
      _BtnOption(label: xbox ? 'Back' : 'Share', canonical: 'SHARE'),
      _BtnOption(label: xbox ? 'Start' : 'Options', canonical: 'OPTIONS'),

      // Face (PS vs Xbox/Logitech labels)
      _BtnOption(label: xbox ? 'A' : '✕ Cross', canonical: 'X'),
      _BtnOption(label: xbox ? 'B' : '◯ Circle', canonical: 'CIRCLE'),
      _BtnOption(label: xbox ? 'X' : '□ Square', canonical: 'SQUARE'),
      _BtnOption(label: xbox ? 'Y' : '△ Triangle', canonical: 'TRIANGLE'),

      // Analog axes
      const _BtnOption(label: 'L.X', canonical: 'LEFT_X'),
      const _BtnOption(label: 'L.Y', canonical: 'LEFT_Y'),
      const _BtnOption(label: 'R.X', canonical: 'RIGHT_X'),
      const _BtnOption(label: 'R.Y', canonical: 'RIGHT_Y'),
    ];
  }

  /// Canonical → label for current flavor, used in the mapping rows
  String? _labelForCanonical(String? canonical) {
    if (canonical == null) return null;
    final xbox = _isXboxStyle;

    if (xbox) {
      switch (canonical) {
        case 'X':
          return 'A';
        case 'CIRCLE':
          return 'B';
        case 'SQUARE':
          return 'X';
        case 'TRIANGLE':
          return 'Y';
        case 'L1':
          return 'LB';
        case 'R1':
          return 'RB';
        case 'L2':
          return 'LT';
        case 'R2':
          return 'RT';
        case 'L3':
          return 'LS (Press)';
        case 'R3':
          return 'RS (Press)';
        case 'SHARE':
          return 'Back';
        case 'OPTIONS':
          return 'Start';
        case 'DPAD_UP':
          return 'D-Pad ↑';
        case 'DPAD_DOWN':
          return 'D-Pad ↓';
        case 'DPAD_LEFT':
          return 'D-Pad ←';
        case 'DPAD_RIGHT':
          return 'D-Pad →';
        case 'LEFT_X':
          return 'L.X';
        case 'LEFT_Y':
          return 'L.Y';
        case 'RIGHT_X':
          return 'R.X';
        case 'RIGHT_Y':
          return 'R.Y';
        default:
          return canonical;
      }
    } else {
      // PS-style
      switch (canonical) {
        case 'X':
          return '✕ Cross';
        case 'CIRCLE':
          return '◯ Circle';
        case 'SQUARE':
          return '□ Square';
        case 'TRIANGLE':
          return '△ Triangle';
        case 'L1':
          return 'L1';
        case 'R1':
          return 'R1';
        case 'L2':
          return 'L2';
        case 'R2':
          return 'R2';
        case 'L3':
          return 'L3';
        case 'R3':
          return 'R3';
        case 'SHARE':
          return 'Share';
        case 'OPTIONS':
          return 'Options';
        case 'DPAD_UP':
          return 'D-Pad ↑';
        case 'DPAD_DOWN':
          return 'D-Pad ↓';
        case 'DPAD_LEFT':
          return 'D-Pad ←';
        case 'DPAD_RIGHT':
          return 'D-Pad →';
        case 'LEFT_X':
          return 'L.X';
        case 'LEFT_Y':
          return 'L.Y';
        case 'RIGHT_X':
          return 'R.X';
        case 'RIGHT_Y':
          return 'R.Y';
        default:
          return canonical;
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _mapping = {for (final a in _actions) a: null};

    // ✅ set dropdown to saved flavor ASAP
    _preloadFlavorFromStore();

    // preload mapping
    _preloadFromStoreOrDefaults();

    // ✅ when detected flavor changes (Auto mode), refresh labels/options
    GamepadService.instance.effectiveFlavor.addListener(_onFlavorChanged);
  }

  void _onFlavorChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    GamepadService.instance.effectiveFlavor.removeListener(_onFlavorChanged);
    super.dispose();
  }

  // ✅ Load saved controller flavor and apply it to GamepadService
  void _preloadFlavorFromStore() {
    try {
      final raw = ControllerStore.instance.getFlavorRaw(); // 'auto'|'psLike'|'xboxLike'|'logitechLike'
      final flavor = _flavorFromRaw(raw);
      GamepadService.instance.setControllerFlavor(flavor);
    } catch (_) {
      GamepadService.instance.setControllerFlavor(ControllerFlavor.auto);
    }
  }

  ControllerFlavor _flavorFromRaw(String raw) {
    switch (raw.trim()) {
      case 'psLike':
        return ControllerFlavor.psLike;
      case 'xboxLike':
        return ControllerFlavor.xboxLike;
      case 'logitechLike':
        return ControllerFlavor.logitechLike;
      case 'auto':
      default:
        return ControllerFlavor.auto;
    }
  }

  void _preloadFromStoreOrDefaults() {
    final saved = ControllerStore.instance.mapping; // Map<String,String>
    if (saved.isNotEmpty) {
      setState(() {
        for (final a in _actions) {
          final raw = saved[a];
          if (raw == null) {
            _mapping[a] = null;
            continue;
          }
          final canonical = _translateToCanonical(raw);
          _mapping[a] = canonical;
        }
        _enforceUniqueness();
        _loadedFromStore = true;
      });
    } else {
      _applyDefaults();
      _loadedFromStore = true;
    }
  }

  String _translateToCanonical(String stored) {
    final s = stored.trim();

    const canonSet = {
      'X',
      'CIRCLE',
      'SQUARE',
      'TRIANGLE',
      'L1',
      'R1',
      'L2',
      'R2',
      'L3',
      'R3',
      'SHARE',
      'OPTIONS',
      'DPAD_UP',
      'DPAD_DOWN',
      'DPAD_LEFT',
      'DPAD_RIGHT',
      'LEFT_X',
      'LEFT_Y',
      'RIGHT_X',
      'RIGHT_Y',
    };
    if (canonSet.contains(s)) return s;

    // Legacy pretty labels -> canonical
    switch (s) {
      case 'D-Pad ↑':
        return 'DPAD_UP';
      case 'D-Pad ↓':
        return 'DPAD_DOWN';
      case 'D-Pad ←':
        return 'DPAD_LEFT';
      case 'D-Pad →':
        return 'DPAD_RIGHT';
      case 'L1':
        return 'L1';
      case 'R1':
        return 'R1';
      case 'L2':
        return 'L2';
      case 'R2':
        return 'R2';
      case 'L3':
        return 'L3';
      case 'R3':
        return 'R3';
      case 'Share':
        return 'SHARE';
      case 'Options':
        return 'OPTIONS';
      case '✕ Cross':
        return 'X';
      case '◯ Circle':
        return 'CIRCLE';
      case '□ Square':
        return 'SQUARE';
      case '△ Triangle':
        return 'TRIANGLE';
      case 'L.X':
        return 'LEFT_X';
      case 'L.Y':
        return 'LEFT_Y';
      case 'R.X':
        return 'RIGHT_X';
      case 'R.Y':
        return 'RIGHT_Y';
    }

    final up = s.toUpperCase();
    if (up.contains('POV')) {
      if (up.contains('UP') || s.contains('↑')) return 'DPAD_UP';
      if (up.contains('DOWN') || s.contains('↓')) return 'DPAD_DOWN';
      if (up.contains('LEFT') || s.contains('←')) return 'DPAD_LEFT';
      if (up.contains('RIGHT') || s.contains('→')) return 'DPAD_RIGHT';
    }

    if (up.contains('D-PAD') || up.contains('DPAD')) {
      if (up.contains('UP') || s.contains('↑')) return 'DPAD_UP';
      if (up.contains('DOWN') || s.contains('↓')) return 'DPAD_DOWN';
      if (up.contains('LEFT') || s.contains('←')) return 'DPAD_LEFT';
      if (up.contains('RIGHT') || s.contains('→')) return 'DPAD_RIGHT';
    }

    return s;
  }

  void _applyDefaults() {
    setState(() {
      for (final a in _actions) {
        _mapping[a] = _defaultMap[a];
      }
      _enforceUniqueness();
    });
  }

  void _clearAll() {
    setState(() {
      for (final a in _actions) {
        _mapping[a] = null;
      }
    });
  }

  void _enforceUniqueness() {
    final seen = <String>{};
    for (final a in _actions) {
      final b = _mapping[a];
      if (b == null) continue;
      if (seen.contains(b)) {
        _mapping[a] = null;
      } else {
        seen.add(b);
      }
    }
  }

  Future<void> _assign(String action) async {
    final chosenCanonical = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => _ButtonPicker(
        options: _btnOptions,
        currentMappingCanonical: _mapping,
      ),
    );

    if (chosenCanonical == null) return;

    setState(() {
      for (final a in _actions) {
        if (_mapping[a] == chosenCanonical) _mapping[a] = null;
      }
      _mapping[action] = chosenCanonical;
    });
  }

  Map<String, String> _cleanedMappingForStore() {
    final out = <String, String>{};
    for (final a in _actions) {
      final c = _mapping[a];
      if (a.trim().isNotEmpty && (c != null) && c.trim().isNotEmpty) {
        out[a.trim()] = c.trim();
      }
    }
    return out;
  }

  Future<void> _onDone() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final cleaned = _cleanedMappingForStore();
      await ControllerStore.instance.setMapping(cleaned);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved ${cleaned.length} binding(s).')),
      );

      final pretty = {
        for (final e in _mapping.entries) e.key: _labelForCanonical(e.value)
      };

      Navigator.pop(context, {
        'connected': true,
        'mapping': pretty,
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return DraggableScrollableSheet(
      initialChildSize: 0.8,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Material(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              children: [
                // grabber
                Center(
                  child: Container(
                    height: 4,
                    width: 44,
                    decoration: BoxDecoration(
                      color: Theme.of(context).dividerColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // header
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          Icon(Icons.videogame_asset),
                          SizedBox(width: 8),
                          Text(
                            'Controller Setup',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            // ✅ dropdown shows user setting (controllerFlavor)
                            ValueListenableBuilder<ControllerFlavor>(
                              valueListenable:
                                  GamepadService.instance.controllerFlavor,
                              builder: (context, flavor, _) {
                                return DropdownButton<ControllerFlavor>(
                                  value: flavor,
                                  isDense: true,
                                  underline: const SizedBox.shrink(),
                                  onChanged: (newFlavor) {
                                    if (newFlavor == null) return;
                                    GamepadService.instance
                                        .setControllerFlavor(newFlavor);
                                    setState(() {}); // update picker labels immediately
                                  },
                                  items: const [
                                    DropdownMenuItem(
                                      value: ControllerFlavor.auto,
                                      child: Text('Auto'),
                                    ),
                                    DropdownMenuItem(
                                      value: ControllerFlavor.psLike,
                                      child: Text('PlayStation'),
                                    ),
                                    DropdownMenuItem(
                                      value: ControllerFlavor.xboxLike,
                                      child: Text('Xbox'),
                                    ),
                                    DropdownMenuItem(
                                      value: ControllerFlavor.logitechLike,
                                      child: Text('Logitech'),
                                    ),
                                  ],
                                );
                              },
                            ),
                            OutlinedButton.icon(
                              onPressed: _clearAll,
                              icon: const Icon(Icons.clear, size: 18),
                              label: const Text('Unassign'),
                            ),
                            FilledButton.icon(
                              onPressed: _applyDefaults,
                              icon: const Icon(Icons.restore, size: 18),
                              label: const Text('Defaults'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),
                const Divider(height: 1),
                const SizedBox(height: 8),

                // mappings
                Expanded(
                  child: !_loadedFromStore
                      ? const Center(child: CircularProgressIndicator())
                      : ListView.separated(
                          controller: scrollController,
                          itemCount: _actions.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, i) {
                            final action = _actions[i];
                            final canonical = _mapping[action];
                            final label = _labelForCanonical(canonical);
                            return _MappingRow(
                              action: action,
                              buttonLabel: label,
                              onAssign: () => _assign(action),
                              onUnassign: canonical == null
                                  ? null
                                  : () => setState(() => _mapping[action] = null),
                            );
                          },
                        ),
                ),

                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _onDone,
                    icon: _saving
                        ? const Icon(Icons.sync)
                        : const Icon(Icons.check),
                    label: Text(_saving ? 'Saving...' : 'Done'),
                  ),
                )
              ],
            ),
          ),
        );
      },
    );
  }
}

// --- A single mapping row (action ↔ input) ---
class _MappingRow extends StatelessWidget {
  final String action;
  final String? buttonLabel; // pretty label for chip
  final VoidCallback onAssign;
  final VoidCallback? onUnassign;

  const _MappingRow({
    required this.action,
    required this.buttonLabel,
    required this.onAssign,
    required this.onUnassign,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              action,
              style: const TextStyle(fontWeight: FontWeight.w600),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Align(
              alignment: Alignment.centerRight,
              child: buttonLabel != null
                  ? Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      alignment: WrapAlignment.end,
                      children: [
                        Chip(
                          label: Text(buttonLabel!),
                          deleteIcon: const Icon(Icons.close),
                          onDeleted: onUnassign,
                        ),
                        OutlinedButton.icon(
                          onPressed: onAssign,
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('Reassign'),
                        ),
                      ],
                    )
                  : FilledButton.icon(
                      onPressed: onAssign,
                      icon: const Icon(Icons.add),
                      label: const Text('Assign'),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// --- Button/axis picker (shows pretty labels, returns canonical) ---
class _ButtonPicker extends StatelessWidget {
  final List<_BtnOption> options;
  final Map<String, String?> currentMappingCanonical;

  const _ButtonPicker({
    required this.options,
    required this.currentMappingCanonical,
  });

  @override
  Widget build(BuildContext context) {
    final takenCanonicals =
        currentMappingCanonical.values.whereType<String>().toSet();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Select Input',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, i) {
                  final opt = options[i];
                  final isTaken = takenCanonicals.contains(opt.canonical);
                  return ListTile(
                    title: Text(opt.label),
                    subtitle: isTaken ? const Text('Currently assigned') : null,
                    trailing: isTaken ? const Icon(Icons.link, size: 18) : null,
                    onTap: () => Navigator.pop(context, opt.canonical),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Simple value object for picker options
class _BtnOption {
  final String label;
  final String canonical;
  const _BtnOption({required this.label, required this.canonical});
}
