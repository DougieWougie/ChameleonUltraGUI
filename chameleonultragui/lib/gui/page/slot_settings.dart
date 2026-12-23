import 'dart:convert';

import 'package:chameleonultragui/gui/component/card_picker.dart';
import 'package:chameleonultragui/gui/component/device_error.dart';
import 'package:chameleonultragui/gui/component/section.dart';
import 'package:chameleonultragui/gui/component/slot_load.dart';
import 'package:chameleonultragui/gui/menu/dialogs/slot/edit.dart';
import 'package:chameleonultragui/gui/menu/pages/dump_editor.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/general.dart';
import 'package:chameleonultragui/helpers/mifare_ultralight/general.dart';
import 'package:chameleonultragui/helpers/slot_dump.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/services/device_controller.dart';
import 'package:chameleonultragui/services/slot_reader.dart';
import 'package:chameleonultragui/services/slot_writer.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

enum _CopyTarget { newCard, savedCard, file }

/// Everything about one slot. Opening it does not change the active slot, and
/// actions that need this slot selected switch back afterwards.
class SlotSettingsPage extends StatefulWidget {
  const SlotSettingsPage({super.key, required this.slot});

  final int slot; // 0-7

  @override
  State<SlotSettingsPage> createState() => _SlotSettingsPageState();
}

class _SlotSettingsPageState extends State<SlotSettingsPage> {
  late final DeviceController _device;
  bool _busy = false;

  ChameleonGUIState get _appState => context.read<ChameleonGUIState>();
  AppLocalizations get _localizations => AppLocalizations.of(context)!;

  @override
  void initState() {
    super.initState();
    _device = _appState.device;
  }

  void _notify(ScaffoldMessengerState messenger, String message) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs one action at a time, reporting failures.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    final appState = _appState;
    final localizations = _localizations;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      appState.log!.e(e);
      _notify(messenger, localizations.slot_action_failed(e.toString()));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Runs [action] with this slot active, then restores the one that was.
  Future<void> _onThisSlot(Future<void> Function() action) async {
    final previous = _device.status!.activeSlot;
    if (previous != widget.slot) {
      await _device.activateSlot(widget.slot);
    }
    try {
      await action();
    } finally {
      if (previous != widget.slot) {
        await _device.activateSlot(previous);
      } else {
        await _device.refresh();
      }
    }
  }

  Future<void> _setEnabled(TagFrequency frequency, bool value) =>
      _run(() async {
        await _device.device.enableSlot(widget.slot, frequency, value);
        await _device.device.saveSlotData();
        await _device.refresh();
      });

  Future<void> _editDetails(Slot slot, TagFrequency frequency) => _run(
    () => _onThisSlot(
      () => showDialog<void>(
        context: context,
        builder: (_) => SlotEditMenu(
          name: slot.name(frequency),
          isEnabled: slot.isEnabled(frequency),
          slotType: slot.type(frequency),
          frequency: frequency,
          slot: widget.slot,
          // The page reloads from the device once the editor closes.
          update: (String name, TagFrequency frequency, TagType type) {},
        ),
      ),
    ),
  );

  Future<void> _editData(Slot slot) => _run(
    () => _onThisSlot(() async {
      final localizations = _localizations;
      final navigator = Navigator.of(context);
      final type = slot.type(TagFrequency.hf);

      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Expanded(child: Text(localizations.please_wait)),
            ],
          ),
        ),
      );
      final CardSave card;
      try {
        card = await readHfDumpFromSlot(
          _device.device,
          slot.name(TagFrequency.hf),
          type,
        );
      } finally {
        navigator.pop();
      }
      if (!mounted) return;

      List<Uint8List>? edited;
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              DumpEditor(cardSave: card, onSave: (data) => edited = data),
        ),
      );
      if (edited == null || !mounted) return;

      final progress = ValueNotifier<double>(0);
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(localizations.uploading_dump),
              const SizedBox(height: 16),
              ValueListenableBuilder<double>(
                valueListenable: progress,
                builder: (_, value, _) => LinearProgressIndicator(value: value),
              ),
            ],
          ),
        ),
      );
      try {
        await writeHfDumpToSlot(
          _device.device,
          widget.slot,
          type,
          edited!,
          onProgress: (percent) => progress.value = percent / 100,
        );
      } finally {
        navigator.pop();
      }
    }),
  );

  Future<void> _saveCopy(Slot slot, TagFrequency frequency) async {
    final localizations = _localizations;
    final target = await showModalBottomSheet<_CopyTarget>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (value, icon, label) in [
              (
                _CopyTarget.newCard,
                Icons.add_card,
                localizations.save_as_new_card,
              ),
              (
                _CopyTarget.savedCard,
                Icons.sync,
                localizations.update_saved_card,
              ),
              (_CopyTarget.file, Icons.save_alt, localizations.save_to_file),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(sheetContext, value),
              ),
          ],
        ),
      ),
    );
    if (target == null || !mounted) return;

    await _run(() async {
      final preferences = _appState.sharedPreferencesProvider;
      final messenger = ScaffoldMessenger.of(context);
      final type = slot.type(frequency);
      final name = slot.name(frequency).isEmpty
          ? localizations.no_name
          : slot.name(frequency);

      CardSave? card;
      await _onThisSlot(() async {
        card = await readSlotCard(_device.device, type, name);
      });
      final copy = card;
      if (copy == null || !mounted) return;

      switch (target) {
        case _CopyTarget.file:
          final path = await FilePicker.saveFile(
            dialogTitle: '${localizations.output_file}:',
            fileName: '${copy.name}.json',
            bytes: const Utf8Encoder().convert(copy.toJson()),
          );
          if (path != null) _notify(messenger, localizations.card_saved);
        case _CopyTarget.newCard:
          final chosen = await _askName(copy.name);
          if (chosen == null) return;
          copy.name = chosen;
          preferences.setCards([...preferences.getCards(), copy]);
          _notify(messenger, localizations.card_saved);
        case _CopyTarget.savedCard:
          final existing = await showCardPicker(
            context,
            preferences.getCards(),
            offer: (tag) => chameleonTagToFrequency(tag) == frequency,
          );
          if (existing == null) return;
          final cards = preferences.getCards();
          final index = cards.indexWhere((card) => card.id == existing.id);
          if (index == -1) return;
          // Keep the name, colour and folder; take the contents from the slot.
          cards[index]
            ..uid = copy.uid
            ..tag = copy.tag
            ..sak = copy.sak
            ..atqa = copy.atqa
            ..ats = copy.ats
            ..data = copy.data;
          preferences.setCards(cards);
          _notify(messenger, localizations.card_saved);
      }
    });
  }

  Future<String?> _askName(String initial) {
    final localizations = _localizations;
    var name = initial;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(localizations.enter_name_of_card),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          onChanged: (value) => name = value,
          decoration: InputDecoration(labelText: localizations.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(localizations.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, name),
            child: Text(localizations.save),
          ),
        ],
      ),
    );
  }

  Future<void> _replace(Slot slot, TagFrequency frequency) => _run(
    () => _onThisSlot(
      () => loadCardIntoSlot(context, _device, slot, frequency: frequency),
    ),
  );

  /// Loading into an empty side follows the Slots page and uses the slot.
  Future<void> _fill(Slot slot, TagFrequency frequency) => _run(
    () => loadCardIntoSlot(context, _device, slot, frequency: frequency),
  );

  Future<void> _remove(Slot slot, TagFrequency frequency) async {
    final localizations = _localizations;
    if (_appState.sharedPreferencesProvider.getConfirmDelete()) {
      final name = slot.name(frequency);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(localizations.remove_from_slot_title),
          content: Text(
            localizations.remove_from_slot_body(
              name.isEmpty
                  ? chameleonTagToString(slot.type(frequency), localizations)
                  : name,
              widget.slot + 1,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(localizations.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(localizations.remove_action),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    await _run(() async {
      await _device.device.deleteSlotInfo(widget.slot, frequency);
      await _device.device.setSlotTagName(
        widget.slot,
        localizations.empty,
        frequency,
      );
      await _device.device.saveSlotData();
      await _device.refresh();
    });
  }

  Widget _side(Slot slot, TagFrequency frequency) {
    final localizations = _localizations;
    final theme = Theme.of(context);
    final type = slot.type(frequency);
    final title = frequency == TagFrequency.hf
        ? localizations.read_hf
        : localizations.read_lf;

    if (type == TagType.unknown) {
      return Section(
        title: title,
        children: [
          ListTile(
            title: Text(localizations.slot_no_card),
            trailing: FilledButton.tonalIcon(
              onPressed: _busy ? null : () => _fill(slot, frequency),
              icon: const Icon(Icons.upload),
              label: Text(localizations.load_card),
            ),
          ),
        ],
      );
    }

    final name = slot.name(frequency);
    Widget action(
      IconData icon,
      String label,
      VoidCallback onTap, {
      Color? color,
    }) => ListTile(
      leading: Icon(icon, color: color),
      title: Text(label, style: TextStyle(color: color)),
      trailing: color == null ? const Icon(Icons.chevron_right) : null,
      enabled: !_busy,
      onTap: onTap,
    );

    return Section(
      title: title,
      children: [
        ListTile(
          title: Text(
            name.isEmpty ? localizations.no_name : name,
            style: theme.textTheme.titleLarge,
          ),
          subtitle: Text(chameleonTagToString(type, localizations)),
        ),
        SwitchListTile(
          title: Text(localizations.slot_turned_on),
          subtitle: Text(localizations.slot_turned_on_hint),
          value: slot.isEnabled(frequency),
          onChanged: _busy ? null : (value) => _setEnabled(frequency, value),
        ),
        const Divider(height: 1),
        action(
          Icons.badge_outlined,
          localizations.slot_edit_details,
          () => _editDetails(slot, frequency),
        ),
        if (isMifareClassic(type) || isMifareUltralight(type))
          action(
            Icons.data_object,
            localizations.slot_edit_data,
            () => _editData(slot),
          ),
        if (SlotWriter.canWrite(type))
          action(
            Icons.save_outlined,
            localizations.slot_save_copy,
            () => _saveCopy(slot, frequency),
          ),
        action(
          Icons.swap_horiz,
          localizations.slot_replace_card,
          () => _replace(slot, frequency),
        ),
        action(
          Icons.delete_outline,
          localizations.remove_from_slot,
          () => _remove(slot, frequency),
          color: theme.colorScheme.error,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<ChameleonGUIState>();
    final localizations = _localizations;

    return Scaffold(
      appBar: AppBar(title: Text('${localizations.slot} ${widget.slot + 1}')),
      body: ListenableBuilder(
        listenable: _device,
        builder: (context, _) {
          if (appState.communicator == null) {
            return Center(child: Text(localizations.device_required));
          }
          if (_device.error != null) {
            return DeviceError(controller: _device);
          }
          final slot = _device.status!.slots[widget.slot];
          final writing = _device.writing?.slot == widget.slot
              ? _device.writing!.progress
              : null;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (writing != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: LinearProgressIndicator(
                          value: writing,
                          semanticsLabel: localizations.uploading_dump,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _device.status!.activeSlot == widget.slot
                          ? Align(
                              alignment: Alignment.centerLeft,
                              child: Chip(
                                avatar: const Icon(Icons.check, size: 16),
                                label: Text(localizations.slot_active),
                              ),
                            )
                          : FilledButton(
                              onPressed: _busy
                                  ? null
                                  : () => _run(
                                      () => _device.activateSlot(widget.slot),
                                    ),
                              child: Text(localizations.use_this_slot),
                            ),
                    ),
                    _side(slot, TagFrequency.hf),
                    _side(slot, TagFrequency.lf),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
