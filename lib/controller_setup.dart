// lib/controller_setup.dart
import 'package:flutter/material.dart';

/// Controller mapping sheet (PS5-focused).
/// Includes: L1/R1/L2/R2, D-Pad (↑ ↓ ← →), □ △ ✕ ◯
/// Actions: Throttle +/−, Servo ↑/↓/←/→, Camera Angle +/−, Flip Camera,
/// Mode Toggle, Boost Link, Drop Link, Preset +/−, E-STOP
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
    // Speed (throttle nudges)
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
    // Servo (via D-Pad)
    'Servo ↑',
    'Servo ↓',
    'Servo ←',
    'Servo →',
  ];

  // === PS5 button set (exactly what you requested) ===
  // Note: using glyphs for clarity
  final List<String> _ps5Buttons = const [
    'L1',
    'R1',
    'L2',
    'R2',
    'D-Pad ↑',
    'D-Pad ↓',
    'D-Pad ←',
    'D-Pad →',
    '□ Square',
    '△ Triangle',
    '✕ Cross',
    '◯ Circle',
  ];

  // action -> button
  late Map<String, String?> _mapping;

  // Defaults (a sensible layout to start with)
  Map<String, String?> get _defaultMap => {
        'E-STOP': '✕ Cross',
        'Mode Toggle': '◯ Circle',
        'Throttle +': 'R2',
        'Throttle −': 'L2',
        'Preset +': 'R1',
        'Preset −': 'L1',
        'Boost Link': '△ Triangle',
        'Drop Link': '□ Square',
        'Camera Angle +': 'D-Pad ↑',
        'Camera Angle −': 'D-Pad ↓',
        'Flip Camera': 'D-Pad →',
        'Servo ↑': 'D-Pad ↑', // you can reassign freely
        'Servo ↓': 'D-Pad ↓',
        'Servo ←': 'D-Pad ←',
        'Servo →': 'D-Pad →',
      };

  @override
  void initState() {
    super.initState();
    _mapping = {for (final a in _actions) a: null};
    _applyDefaults();
  }

  void _applyDefaults() {
    setState(() {
      for (final a in _actions) {
        _mapping[a] = _defaultMap[a];
      }
      // Enforce uniqueness across defaults (right side wins)
      final used = <String>{};
      for (final a in _actions) {
        final b = _mapping[a];
        if (b == null) continue;
        if (used.contains(b)) {
          _mapping[a] = null; // drop conflicting default
        } else {
          used.add(b);
        }
      }
    });
  }

  void _clearAll() {
    setState(() {
      for (final a in _actions) {
        _mapping[a] = null;
      }
    });
  }

  Future<void> _assign(String action) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => _ButtonPicker(
        buttons: _ps5Buttons,
        currentMapping: _mapping,
      ),
    );

    if (chosen == null) return;

    // Ensure uniqueness: remove this button from any other action first
    setState(() {
      for (final a in _actions) {
        if (_mapping[a] == chosen) _mapping[a] = null;
      }
      _mapping[action] = chosen;
    });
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
                    height: 4, width: 44,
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
                    const Text('Controller Setup (PS5)',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const Spacer(),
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
                  child: ListView.separated(
                    controller: scrollController,
                    itemCount: _actions.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final action = _actions[i];
                      final button = _mapping[action];
                      return _MappingRow(
                        action: action,
                        button: button,
                        onAssign: () => _assign(action),
                        onUnassign: button == null
                            ? null
                            : () => setState(() => _mapping[action] = null),
                      );
                    },
                  ),
                ),

                // close
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(context, _mapping),
                    icon: const Icon(Icons.check),
                    label: const Text('Done'),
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

// --- A single mapping row (action ↔ button) ---
class _MappingRow extends StatelessWidget {
  final String action;
  final String? button;
  final VoidCallback onAssign;
  final VoidCallback? onUnassign;

  const _MappingRow({
    required this.action,
    required this.button,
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
            child: Text(action, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          if (button != null) ...[
            Chip(
              label: Text(button!),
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

// --- Button picker list (PS5 buttons only) ---
class _ButtonPicker extends StatelessWidget {
  final List<String> buttons;
  final Map<String, String?> currentMapping;

  const _ButtonPicker({
    required this.buttons,
    required this.currentMapping,
  });

  @override
  Widget build(BuildContext context) {
    final taken = currentMapping.values.whereType<String>().toSet();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Select PS5 Button',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: buttons.length,
                itemBuilder: (context, i) {
                  final btn = buttons[i];
                  final isTaken = taken.contains(btn);
                  return ListTile(
                    title: Text(btn),
                    subtitle: isTaken ? const Text('Currently assigned') : null,
                    trailing: isTaken ? const Icon(Icons.link, size: 18) : null,
                    onTap: () => Navigator.pop(context, btn),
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
