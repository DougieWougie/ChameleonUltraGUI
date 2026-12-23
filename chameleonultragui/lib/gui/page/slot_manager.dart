import 'dart:math';

import 'package:chameleonultragui/gui/component/card_picker.dart';
import 'package:chameleonultragui/gui/component/device_error.dart';
import 'package:chameleonultragui/gui/menu/dialogs/slot/settings.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/services/device_controller.dart';
import 'package:chameleonultragui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

class SlotManagerPage extends StatefulWidget {
  const SlotManagerPage({super.key});

  @override
  SlotManagerPageState createState() => SlotManagerPageState();
}

class SlotManagerPageState extends State<SlotManagerPage> {
  late final DeviceController _device;

  @override
  void initState() {
    super.initState();
    _device = context.read<ChameleonGUIState>().device;
    WidgetsBinding.instance.addPostFrameCallback((_) => _device.refresh());
  }

  Future<void> _load(Slot slot) async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);

    final card = await showCardPicker(
      context,
      appState.sharedPreferencesProvider.getCards(),
    );
    if (card == null || !mounted) return;

    final frequency = chameleonTagToFrequency(card.tag);
    if (slot.type(frequency) != TagType.unknown) {
      final previous = slot.name(frequency);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(localizations.replace_card_title),
          content: Text(
            localizations.replace_card_body(
              previous.isEmpty
                  ? chameleonTagToString(slot.type(frequency), localizations)
                  : previous,
              slot.index + 1,
              card.name.isEmpty ? localizations.no_name : card.name,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(localizations.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(localizations.replace),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    // A deep link must not switch pages in the middle of a write.
    appState.writeInProgress = true;
    try {
      await _device.writeCard(card, slot.index, unnamed: localizations.no_name);
    } catch (e) {
      appState.log!.e(e);
      messenger.showSnackBar(
        SnackBar(content: Text(localizations.write_failed(e.toString()))),
      );
    } finally {
      appState.writeInProgress = false;
      appState.changesMade();
    }
  }

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(title: Text(localizations.slot_manager)),
      body: ListenableBuilder(
        listenable: _device,
        builder: (context, _) {
          if (_device.error != null) {
            return DeviceError(controller: _device);
          }
          final status = _device.status;
          if (status == null) {
            return const Center(child: LoadingIndicator());
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              const gap = 12.0;
              const padding = 16.0;
              final columns = max(1, constraints.maxWidth ~/ 420);
              final width =
                  (constraints.maxWidth - 2 * padding - (columns - 1) * gap) /
                  columns;

              return SingleChildScrollView(
                padding: const EdgeInsets.all(padding),
                child: Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final slot in status.slots)
                      SizedBox(
                        width: width,
                        child: _SlotCard(
                          slot: slot,
                          active: slot.index == status.activeSlot,
                          progress: _device.writing?.slot == slot.index
                              ? _device.writing!.progress
                              : null,
                          busy: _device.writing != null,
                          onActivate: () => _device.activateSlot(slot.index),
                          onLoad: () => _load(slot),
                          onSettings: () async {
                            await showDialog<void>(
                              context: context,
                              builder: (_) => SlotSettings(
                                slot: slot.index,
                                refresh: _device.refresh,
                              ),
                            );
                            await _device.refresh();
                          },
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _SlotCard extends StatelessWidget {
  const _SlotCard({
    required this.slot,
    required this.active,
    required this.progress,
    required this.busy,
    required this.onActivate,
    required this.onLoad,
    required this.onSettings,
  });

  final Slot slot;
  final bool active;
  final double? progress;
  final bool busy;
  final VoidCallback onActivate;
  final VoidCallback onLoad;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      color: active ? scheme.primaryContainer : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadius),
        side: active
            ? BorderSide(color: scheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '${localizations.slot} ${slot.index + 1}',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(width: 12),
                if (active)
                  Chip(
                    avatar: const Icon(Icons.check, size: 16),
                    label: Text(localizations.slot_active),
                    visualDensity: VisualDensity.compact,
                  ),
                const Spacer(),
                IconButton(
                  tooltip: localizations.slot_settings,
                  onPressed: busy ? null : onSettings,
                  icon: const Icon(Icons.tune),
                ),
              ],
            ),
            _TagRow(slot: slot, frequency: TagFrequency.hf),
            _TagRow(slot: slot, frequency: TagFrequency.lf),
            const SizedBox(height: 8),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: LinearProgressIndicator(
                  value: progress,
                  semanticsLabel: localizations.uploading_dump,
                ),
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!active)
                    TextButton(
                      onPressed: busy ? null : onActivate,
                      child: Text(localizations.use_slot),
                    ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: busy ? null : onLoad,
                    icon: const Icon(Icons.upload),
                    label: Text(localizations.load_card),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The HF or LF side of a slot, with its state spelled out rather than shown
/// by colour alone.
class _TagRow extends StatelessWidget {
  const _TagRow({required this.slot, required this.frequency});

  final Slot slot;
  final TagFrequency frequency;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final type = slot.type(frequency);
    final empty = type == TagType.unknown;
    final name = slot.name(frequency);
    final faded = empty || !slot.isEnabled(frequency);
    final color = faded
        ? theme.colorScheme.onSurfaceVariant
        : theme.colorScheme.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Text(
              frequency == TagFrequency.hf
                  ? localizations.hf
                  : localizations.lf,
              style: theme.textTheme.labelLarge?.copyWith(color: color),
            ),
          ),
          Expanded(
            child: Text(
              empty
                  ? localizations.empty
                  : '${name.isEmpty ? localizations.no_name : name} · '
                        '${chameleonTagToString(type, localizations)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(color: color),
            ),
          ),
          if (!empty && !slot.isEnabled(frequency))
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                localizations.slot_off,
                style: theme.textTheme.labelLarge?.copyWith(color: color),
              ),
            ),
        ],
      ),
    );
  }
}
