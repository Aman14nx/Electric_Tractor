// lib/controller_setup.dart
import 'package:flutter/material.dart';
import 'controller_store.dart';
import 'gamepad_service.dart'; // for ControllerFlavor + GamepadService.instance

/// Controller mapping sheet.
/// - Stores canonical keys (e.g., DPAD_UP, L3, SHARE, LEFT_X) in ControllerStore
/// - Displays pretty labels (e.g., "D-Pad ↑", "L3", "Share", "L.X") in the UI
///
/// Canonical keys this page supports:
/// Face: X, CIRCLE, SQUARE, TRINANGLE
/// Shoulders/Triggers: L1, R1, L2, R2
/// Sticks (buttons): L3, R3
/// System: SHARE, OPTIONS
/// D-Pad: DPAD_UP, DPAD_DOWN, DPAD_LEFT, DPAD_RIGHT
/// Axes (analog): LEFT_X, LEFT_Y, RIGHT_X, RIGHT_Y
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

  // === Canonical buttons/axes with pretty labels ===
  // We store canonical in the mapping, but show the labels in UI.
  final List<_BtnOption> _btnOptions = const [
    // D-Pad
    _BtnOption(label: 'D-Pad ↑', canonical: 'DPAD_UP'),
    _BtnOption(label: 'D-Pad ↓', canonical: 'DPAD_DOWN'),
    _BtnOption(label: 'D-Pad ←', canonical: 'DPAD_LEFT'),
    _BtnOption(label: 'D-Pad →', canonical: 'DPAD_RIGHT'),

    // Shoulders / triggers
    _BtnOption(label: 'L1', canonical: 'L1'),
    _BtnOption(label: 'R1', canonical: 'R1'),
    _BtnOption(label: 'L2', canonical: 'L2'),
    _BtnOption(label: 'R2', canonical: 'R2'),

    // Sticks pressed
    _BtnOption(label: 'L3', canonical: 'L3'),
    _BtnOption(label: 'R3', canonical: 'R3'),

    // System
    _BtnOption(label: 'Share',   canonical: 'SHARE'),
    _BtnOption(label: 'Options', canonical: 'OPTIONS'),

    // Face (PS-style labels; canonical keys work for both PS & Xbox/Logitech)
    _BtnOption(label: '□ Square',   canonical: 'SQUARE'),
    _BtnOption(label: '△ Triangle', canonical: 'TRIANGLE'),
    _BtnOption(label: '✕ Cross',    canonical: 'X'),
    _BtnOption(label: '◯ Circle',   canonical: 'CIRCLE'),

    // Analog axes
    _BtnOption(label: 'L.X', canonical: 'LEFT_X'),
    _BtnOption(label: 'L.Y', canonical: 'LEFT_Y'),
    _BtnOption(label: 'R.X', canonical: 'RIGHT_X'),
    _BtnOption(label: 'R.Y', canonical: 'RIGHT_Y'),
  ];

  // quick lookup maps
  late final Map<String, String> _canonicalToLabel = {
    for (final b in _btnOptions) b.canonical: b.label
  };
  late final Map<String, String> _labelToCanonical = {
    for (final b in _btnOptions) b.label: b.canonical
  };

  // action -> canonical input (store canonical, not label)
  late Map<String, String?> _mapping;

  bool _saving = false;
  bool _loadedFromStore = false;

  // Defaults (canonical values)
  Map<String, String?> get _defaultMap => {
        // Safety/global
        'E-STOP': 'X',               // ✕ Cross (or A on Xbox/F310)
        'Mode Toggle': 'CIRCLE',     // ◯ Circle (or B)

        // Analog defaults
        'Steering (L)': 'LEFT_X',    // left stick X for steering
        'Speed (R)':    'RIGHT_Y',   // right stick Y for throttle

        // Button nudges / presets
        'Throttle +': 'R2',
        'Throttle −': 'L2',
        'Preset +': 'R1',
        'Preset −': 'L1',

        // Link mock
        'Boost Link': 'TRIANGLE',    // △ (or Y)
        'Drop Link':  'SQUARE',      // □ (or X)

        // Camera & Servo
        'Camera Angle +': 'DPAD_UP',
        'Camera Angle −': 'DPAD_DOWN',
        'Flip Camera':     'DPAD_RIGHT',
        'Servo ↑': 'DPAD_UP',
        'Servo ↓': 'DPAD_DOWN',
        'Servo ←': 'DPAD_LEFT',
        'Servo →': 'DPAD_RIGHT',
      };

  @override
  void initState() {
    super.initState();
    _mapping = {for (final a in _actions) a: null};
    _preloadFromStoreOrDefaults();
  }

  void _preloadFromStoreOrDefaults() {
    // Load whatever is stored. If older saves used pretty labels, convert them to canonical.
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

    // If it's already one of our canonical keys, return as-is.
    const canonSet = {
      'X', 'CIRCLE', 'SQUARE', 'TRIANGLE',
      'L1', 'R1', 'L2', 'R2', 'L3', 'R3',
      'SHARE', 'OPTIONS',
      'DPAD_UP', 'DPAD_DOWN', 'DPAD_LEFT', 'DPAD_RIGHT',
      'LEFT_X', 'LEFT_Y', 'RIGHT_X', 'RIGHT_Y',
    };
    if (canonSet.contains(s)) return s;

    // Otherwise try to map from pretty labels to canonical.
    if (_labelToCanonical.containsKey(s)) {
      return _labelToCanonical[s]!;
    }

    // Legacy "POV" variants
    final up = s.toUpperCase();
    if (up.contains('POV')) {
      if (up.contains('UP') || s.contains('↑')) return 'DPAD_UP';
      if (up.contains('DOWN') || s.contains('↓')) return 'DPAD_DOWN';
      if (up.contains('LEFT') || s.contains('←')) return 'DPAD_LEFT';
      if (up.contains('RIGHT') || s.contains('→')) return 'DPAD_RIGHT';
    }

    // Legacy "D-Pad" wording
    if (up.contains('D-PAD') || up.contains('DPAD')) {
      if (up.contains('UP') || s.contains('↑')) return 'DPAD_UP';
      if (up.contains('DOWN') || s.contains('↓')) return 'DPAD_DOWN';
      if (up.contains('LEFT') || s.contains('←')) return 'DPAD_LEFT';
      if (up.contains('RIGHT') || s.contains('→')) return 'DPAD_RIGHT';
    }

    // If unknown, keep original string (so user sees something).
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
        _mapping[a] = null; // first one wins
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
      // Ensure uniqueness
      for (final a in _actions) {
        if (_mapping[a] == chosenCanonical) _mapping[a] = null;
      }
      _mapping[action] = chosenCanonical;
    });
  }

  Map<String, String> _cleanedMappingForStore() {
    // Persist canonical values only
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

      // Save canonical keys to the store
      await ControllerStore.instance.setMapping(cleaned);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved ${cleaned.length} binding(s).')),
      );

      // Pretty labels for display
      final pretty = {
        for (final e in _mapping.entries)
          e.key: (e.value == null ? null : _canonicalToLabel[e.value!] ?? e.value!)
      };

      // 👇 This shape matches what right_body.dart expects (Map with connected + mapping)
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
                  children: [
                    const Icon(Icons.videogame_asset),
                    const SizedBox(width: 8),
                    const Text(
                      'Controller Setup',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),

                    // Controller flavor selector (Auto / PS / Xbox/Logitech)
                    ValueListenableBuilder<ControllerFlavor>(
                      valueListenable: GamepadService.instance.controllerFlavor,
                      builder: (context, flavor, _) {
                        return DropdownButton<ControllerFlavor>(
                          value: flavor,
                          underline: const SizedBox.shrink(),
                          onChanged: (newFlavor) {
                            if (newFlavor == null) return;
                            GamepadService.instance.setControllerFlavor(newFlavor);
                            setState(() {});
                          },
                          items: const [
                            DropdownMenuItem(
                              value: ControllerFlavor.auto,
                              child: Text('Auto'),
                            ),
                            DropdownMenuItem(
                              value: ControllerFlavor.psLike,
                              child: Text('PS-style'),
                            ),
                            DropdownMenuItem(
                              value: ControllerFlavor.xboxLike,
                              child: Text('Xbox / Logitech'),
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _clearAll,
                      icon: const Icon(Icons.clear),
                      label: const Text('Unassign All'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _applyDefaults,
                      icon: const Icon(Icons.restore),
                      label: const Text('Restore Defaults'),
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
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, i) {
                            final action = _actions[i];
                            final canonical = _mapping[action];
                            final label = canonical == null
                                ? null
                                : (_canonicalToLabel[canonical] ?? canonical);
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
        children: [
          Expanded(
            child: Text(
              action,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (buttonLabel != null) ...[
            Chip(
              label: Text(buttonLabel!),
              deleteIcon: const Icon(Icons.close),
              onDeleted: onUnassign,
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onAssign,
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Reassign'),
            ),
          ] else ...[
            FilledButton.icon(
              onPressed: onAssign,
              icon: const Icon(Icons.add),
              label: const Text('Assign'),
            ),
          ],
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
    final takenCanonicals = currentMappingCanonical.values.whereType<String>().toSet();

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
