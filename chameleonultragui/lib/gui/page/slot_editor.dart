import 'package:chameleonultragui/bridge/chameleon.dart';
import 'package:chameleonultragui/gui/component/error_page.dart';
import 'package:chameleonultragui/gui/component/section.dart';
import 'package:chameleonultragui/gui/menu/pages/mfkey32.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/general.dart';
import 'package:chameleonultragui/helpers/mifare_ultralight/general.dart';
import 'package:chameleonultragui/helpers/validators.dart';
import 'package:chameleonultragui/main.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

/// The name, identity and behaviour of one side of a slot. The slot must be
/// active while this page is open. Nothing changes until Save.
class SlotEditorPage extends StatefulWidget {
  const SlotEditorPage({
    super.key,
    required this.slot,
    required this.frequency,
    required this.name,
    required this.slotType,
  });

  final int slot; // 0-7
  final TagFrequency frequency;
  final String name;
  final TagType slotType;

  @override
  State<SlotEditorPage> createState() => _SlotEditorPageState();
}

/// The options a reader can notice, as far as this card family has them.
typedef _Behaviour = ({
  bool gen1a,
  bool magic,
  bool fromBlock0,
  bool detection,
  MifareWriteMode write,
  Mf1PrngType? prng,
});

class _SlotEditorPageState extends State<SlotEditorPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  final _uid = TextEditingController();
  final _sak = TextEditingController();
  final _atqa = TextEditingController();
  final _ats = TextEditingController();
  final _version = TextEditingController();
  final _signature = TextEditingController();
  final _counters = <TextEditingController>[];
  final _facility = TextEditingController();
  final _issue = TextEditingController();
  final _oem = TextEditingController();
  int _hidType = 1;

  late TagType _type = widget.slotType;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  Object? _error;

  // As read from the slot; null or false where the firmware did not say.
  _Behaviour? _saved;
  _Behaviour? _edited;
  bool _hasVersion = false;
  bool _hasSignature = false;
  bool _hasCounters = false;
  int _collected = 0;

  ChameleonCommunicator get _device =>
      context.read<ChameleonGUIState>().communicator!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _uid,
      _sak,
      _atqa,
      _ats,
      _version,
      _signature,
      _facility,
      _issue,
      _oem,
      ..._counters,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Runs a read that older firmware may not support.
  Future<bool> _optional(Future<void> Function() read) async {
    try {
      await read();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _load() async {
    final device = _device;
    final type = widget.slotType;
    try {
      await device.activateSlot(widget.slot);
      if (isEM410X(type)) {
        _uid.text = bytesToHexSpace(await device.getEM410XEmulatorID());
      } else if (type == TagType.hidProx) {
        final card = await device.getHIDProxEmulatorID();
        _uid.text = bytesToHexSpace(card.uid);
        _hidType = card.hidType;
        _facility.text = card.facilityCode.toString();
        _issue.text = card.issueLevel.toString();
        _oem.text = card.oem.toString();
      } else if (type == TagType.viking) {
        _uid.text = bytesToHexSpace((await device.getVikingEmulatorID()).uid);
      } else if (type == TagType.jablotron) {
        _uid.text = bytesToHexSpace(
          (await device.getJablotronEmulatorID()).uid,
        );
      } else if (type == TagType.pac) {
        _uid.text = bytesToHexSpace((await device.getPacEmulatorID()).uid);
      } else if (type == TagType.ioProx) {
        _uid.text = bytesToHexSpace((await device.getIoProxEmulatorID()).uid);
      } else if (type == TagType.idteck) {
        _uid.text = bytesToHexSpace((await device.getIdteckEmulatorID()).uid);
      } else if (widget.frequency == TagFrequency.hf) {
        final data = await device.mf1GetAntiCollData();
        _uid.text = bytesToHexSpace(data.uid);
        _sak.text = bytesToHex(u8ToBytes(data.sak));
        _atqa.text = bytesToHexSpace(data.atqa);
        _ats.text = bytesToHexSpace(data.ats);
        if (isMifareClassic(type)) await _loadClassic(device);
        if (isMifareUltralight(type)) await _loadUltralight(device);
      }
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadClassic(ChameleonCommunicator device) =>
      _optional(() async {
        final settings = await device.getMf1EmulatorSettings();
        Mf1PrngType? prng;
        await _optional(() async => prng = await device.getMf1PrngType());
        if (settings.isDetectionEnabled) {
          await _optional(
            () async => _collected = await device.getMf1DetectionCount(),
          );
        }
        _saved = _edited = (
          gen1a: settings.isGen1a,
          magic: settings.isGen2,
          fromBlock0: settings.isAntiColl,
          detection: settings.isDetectionEnabled,
          write: settings.writeMode,
          prng: prng,
        );
      });

  Future<void> _loadUltralight(ChameleonCommunicator device) async {
    final type = widget.slotType;
    _hasVersion = await _optional(
      () async => _version.text = bytesToHexSpace(
        await device.mf0EmulatorGetVersionData(),
      ),
    );
    _hasSignature = await _optional(
      () async => _signature.text = bytesToHexSpace(
        await device.mf0EmulatorGetSignatureData(),
      ),
    );
    if (mfUltralightHasCounters(type)) {
      _hasCounters = await _optional(() async {
        for (var i = 0; i < mfUltralightGetCounterCount(type); i++) {
          final (value, _) = await device.mf0EmulatorGetCounterData(i);
          _counters.add(TextEditingController(text: value.toString()));
        }
      });
    }
    await _optional(() async {
      final settings = await device.mf0NtagGetEmulatorConfig();
      if (settings.isDetectionEnabled) {
        await _optional(
          () async => _collected = await device.mf0NtagGetDetectionCount(),
        );
      }
      _saved = _edited = (
        gen1a: false,
        magic: settings.isGen2,
        fromBlock0: false,
        detection: settings.isDetectionEnabled,
        write: settings.writeMode,
        prng: null,
      );
    });
  }

  bool _sameFamily(TagType a, TagType b) =>
      a == b ||
      (isMifareClassic(a) && isMifareClassic(b)) ||
      (isMifareUltralight(a) && isMifareUltralight(b));

  int get _counterCount =>
      isMifareUltralight(_type) && mfUltralightHasCounters(_type)
      ? mfUltralightGetCounterCount(_type)
      : 0;

  void _setType(TagType type) => setState(() {
    _type = type;
    _dirty = true;
    while (_counters.length < _counterCount) {
      _counters.add(TextEditingController(text: '0'));
    }
  });

  void _change(_Behaviour behaviour) => setState(() {
    _edited = behaviour;
    _dirty = true;
  });

  _Behaviour _with({
    bool? gen1a,
    bool? magic,
    bool? fromBlock0,
    bool? detection,
    MifareWriteMode? write,
    Mf1PrngType? prng,
  }) {
    final now = _edited!;
    return (
      gen1a: gen1a ?? now.gen1a,
      magic: magic ?? now.magic,
      fromBlock0: fromBlock0 ?? now.fromBlock0,
      detection: detection ?? now.detection,
      write: write ?? now.write,
      prng: prng ?? now.prng,
    );
  }

  Future<void> _writeIdentity(ChameleonCommunicator device) async {
    Uint8List bytes(TextEditingController field) =>
        hexToBytes(field.text.replaceAll(' ', ''));

    if (isEM410X(_type)) {
      await device.setEM410XEmulatorID(bytes(_uid));
    } else if (_type == TagType.hidProx) {
      final card = HIDCard(
        hidType: _hidType,
        facilityCode: int.parse(_facility.text),
        uid: bytes(_uid),
        issueLevel: int.parse(_issue.text),
        oem: int.parse(_oem.text),
      );
      await device.setHIDProxEmulatorID(hexToBytes(card.toString()));
    } else if (_type == TagType.viking) {
      await device.setVikingEmulatorID(bytes(_uid));
    } else if (_type == TagType.jablotron) {
      await device.setJablotronEmulatorID(bytes(_uid));
    } else if (_type == TagType.pac) {
      await device.setPacEmulatorID(bytes(_uid));
    } else if (_type == TagType.ioProx) {
      await device.setIoProxEmulatorID(bytes(_uid));
    } else if (_type == TagType.idteck) {
      await device.setIdteckEmulatorID(bytes(_uid));
    } else if (widget.frequency == TagFrequency.hf) {
      await device.setMf1AntiCollision(
        CardData(
          uid: bytes(_uid),
          atqa: bytes(_atqa),
          sak: bytesToU8(bytes(_sak)),
          ats: bytes(_ats),
        ),
      );
      if (!isMifareUltralight(_type)) return;
      if (_hasVersion || _version.text.isNotEmpty) {
        await device.mf0EmulatorSetVersionData(bytes(_version));
      }
      if (_hasSignature || _signature.text.isNotEmpty) {
        await device.mf0EmulatorSetSignatureData(bytes(_signature));
      }
      // Counters that could not be read are left alone.
      if (_hasCounters || _type != widget.slotType) {
        for (var i = 0; i < _counterCount; i++) {
          await device.mf0EmulatorSetCounterData(
            i,
            int.tryParse(_counters[i].text) ?? 0,
            true,
          );
        }
      }
    }
  }

  /// Sends only the options that differ from what the slot had.
  Future<void> _writeBehaviour(ChameleonCommunicator device) async {
    final old = _saved;
    final now = _edited;
    if (old == null || now == null || !_sameFamily(widget.slotType, _type)) {
      return;
    }
    final classic = isMifareClassic(_type);

    if (now.gen1a != old.gen1a) await device.setMf1Gen1aMode(now.gen1a);
    if (now.magic != old.magic) {
      classic
          ? await device.setMf1Gen2Mode(now.magic)
          : await device.mf0SetMagicMode(now.magic);
    }
    if (now.prng != old.prng) await device.setMf1PrngType(now.prng!);
    if (now.fromBlock0 != old.fromBlock0) {
      await device.setMf1UseFirstBlockColl(now.fromBlock0);
    }
    if (now.detection != old.detection) {
      classic
          ? await device.setMf1DetectionStatus(now.detection)
          : await device.mf0NtagSetDetectionEnable(now.detection);
    }
    if (now.write != old.write) {
      classic
          ? await device.setMf1WriteMode(now.write)
          : await device.mf0NtagSetWriteMode(now.write);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final device = _device;

    setState(() => _saving = true);
    try {
      await device.activateSlot(widget.slot);
      if (_type != widget.slotType) {
        await device.setSlotType(widget.slot, _type);
        if (!_sameFamily(widget.slotType, _type)) {
          await device.setDefaultDataToSlot(widget.slot, _type);
        }
      }
      await _writeIdentity(device);
      await device.setSlotTagName(widget.slot, _name.text, widget.frequency);
      await _writeBehaviour(device);
      await device.saveSlotData();
      _dirty = false;
      navigator.pop();
    } catch (e) {
      appState.log!.e(e);
      messenger.showSnackBar(
        SnackBar(content: Text(localizations.slot_action_failed(e.toString()))),
      );
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDiscard() async {
    final localizations = AppLocalizations.of(context)!;
    final navigator = Navigator.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(localizations.discard_title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(localizations.keep_editing),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(localizations.discard),
          ),
        ],
      ),
    );
    if (discard == true && mounted) navigator.pop();
  }

  Future<void> _showPasswords() async {
    final localizations = AppLocalizations.of(context)!;
    final passwords = await _device.mf0NtagGetDetectionLog(0);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(localizations.detected_passwords),
        content: SelectableText(
          passwords.join('\n').toUpperCase(),
          style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(localizations.close),
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? help,
    String? Function(String?)? validator,
    List<TextInputFormatter>? formatters,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: TextFormField(
      controller: controller,
      validator: validator,
      inputFormatters: formatters,
      decoration: InputDecoration(
        labelText: label,
        helperText: help,
        helperMaxLines: 3,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  List<Widget> _identity(AppLocalizations localizations) {
    final hf = widget.frequency == TagFrequency.hf;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final types = [
      ...getTagTypesByFrequency(widget.frequency),
      if (!getTagTypesByFrequency(widget.frequency).contains(widget.slotType))
        widget.slotType,
    ];

    return [
      _field(
        _name,
        localizations.name,
        validator: (value) => validateName(value, localizations),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: localizations.card_type,
            border: const OutlineInputBorder(),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<TagType>(
              value: _type,
              isDense: true,
              isExpanded: true,
              items: [
                for (final type in types)
                  DropdownMenuItem(
                    value: type,
                    child: Text(chameleonTagToString(type, localizations)),
                  ),
              ],
              onChanged: (type) => _setType(type!),
            ),
          ),
        ),
      ),
      _field(
        _uid,
        localizations.uid,
        help: localizations.uid_help,
        formatters: hexFormatter,
        validator: (value) => validateUid(value, localizations, _type),
      ),
      if (hf) ...[
        _field(
          _sak,
          localizations.sak,
          help: localizations.sak_help,
          formatters: hexFormatter,
          validator: (value) => validateHex(
            value,
            localizations,
            exactBytes: 1,
            fieldName: localizations.sak,
            required: true,
          ),
        ),
        _field(
          _atqa,
          localizations.atqa,
          help: localizations.atqa_help,
          formatters: hexFormatter,
          validator: (value) => validateHex(
            value,
            localizations,
            exactBytes: 2,
            fieldName: localizations.atqa,
            required: true,
          ),
        ),
        _field(
          _ats,
          localizations.ats,
          help: localizations.ats_help,
          formatters: hexFormatter,
          validator: (value) => validateHex(value, localizations),
        ),
      ],
      if (isMifareUltralight(_type)) ...[
        _field(
          _version,
          localizations.ultralight_version,
          validator: (value) => validateHex(value, localizations),
        ),
        _field(
          _signature,
          localizations.ultralight_signature,
          validator: (value) => validateHex(value, localizations),
        ),
        for (var i = 0; i < _counterCount && i < _counters.length; i++)
          _field(
            _counters[i],
            localizations.ultralight_counter(i),
            formatters: digits,
            validator: (value) => validateIntRange(
              value,
              localizations,
              min: 0,
              max: 16777215,
              emptyMessage: localizations.counter_value_empty,
            ),
          ),
      ],
      if (_type == TagType.hidProx) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: DropdownButton<int>(
            value: _hidType,
            isExpanded: true,
            items: [
              for (final type in hidProxFormats.keys)
                DropdownMenuItem(
                  value: type,
                  child: Text(getNameForHIDProxType(type)),
                ),
            ],
            onChanged: (type) => setState(() {
              _hidType = type!;
              _dirty = true;
            }),
          ),
        ),
        _field(
          _facility,
          localizations.facility_code,
          formatters: digits,
          validator: (value) =>
              validateIntRange(value, localizations, min: 0, max: 4294967295),
        ),
        _field(
          _issue,
          localizations.issue_level,
          formatters: digits,
          validator: (value) =>
              validateIntRange(value, localizations, min: 0, max: 255),
        ),
        _field(
          _oem,
          'OEM',
          formatters: digits,
          validator: (value) =>
              validateIntRange(value, localizations, min: 0, max: 65535),
        ),
      ],
      const SizedBox(height: 16),
    ];
  }

  Widget _switch(
    String title,
    String hint,
    bool value,
    _Behaviour Function(bool) change,
  ) => SwitchListTile(
    title: Text(title),
    subtitle: Text(hint),
    value: value,
    onChanged: (value) => _change(change(value)),
  );

  List<Widget> _behaviour(AppLocalizations localizations) {
    final options = _edited!;
    final theme = Theme.of(context);
    final classic = isMifareClassic(_type);

    return [
      Section(
        title: localizations.editor_behaviour_section,
        children: [
          ListTile(
            title: Text(
              localizations.on_write_title,
              style: theme.textTheme.titleMedium,
            ),
          ),
          for (final (mode, title, hint) in [
            (
              MifareWriteMode.normal,
              localizations.write_keep,
              localizations.write_keep_hint,
            ),
            (
              MifareWriteMode.denied,
              localizations.write_refuse,
              localizations.write_refuse_hint,
            ),
            (
              MifareWriteMode.deceive,
              localizations.write_pretend,
              localizations.write_pretend_hint,
            ),
            (
              MifareWriteMode.shadow,
              localizations.write_temporary,
              localizations.write_temporary_hint,
            ),
          ])
            Semantics(
              inMutuallyExclusiveGroup: true,
              checked: options.write == mode,
              child: ListTile(
                leading: Icon(
                  options.write == mode
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: options.write == mode
                      ? theme.colorScheme.primary
                      : null,
                ),
                title: Text(title),
                subtitle: Text(hint),
                onTap: () => _change(_with(write: mode)),
              ),
            ),
          const Divider(height: 1),
          if (classic) ...[
            _switch(
              localizations.gen1a_title,
              localizations.gen1a_hint,
              options.gen1a,
              (value) => _with(gen1a: value),
            ),
            _switch(
              localizations.gen2_title,
              localizations.gen2_hint,
              options.magic,
              (value) => _with(magic: value),
            ),
            _switch(
              localizations.block0_title,
              localizations.block0_hint,
              options.fromBlock0,
              (value) => _with(fromBlock0: value),
            ),
          ] else
            _switch(
              localizations.page_magic_title,
              localizations.page_magic_hint,
              options.magic,
              (value) => _with(magic: value),
            ),
          if (options.prng != null) ...[
            ListTile(
              title: Text(localizations.prng_title),
              subtitle: Text(localizations.prng_hint),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final (type, label) in [
                    (Mf1PrngType.static, localizations.prng_type_static),
                    (Mf1PrngType.weak, localizations.prng_type_weak),
                    (Mf1PrngType.hard, localizations.prng_type_hard),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: options.prng == type,
                      onSelected: (_) => _change(_with(prng: type)),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
      if (_type != TagType.ultralightC)
        Section(
          title: localizations.editor_reader_section,
          children: [
            _switch(
              classic
                  ? localizations.collect_keys_title
                  : localizations.collect_passwords_title,
              classic
                  ? localizations.collect_keys_hint
                  : localizations.collect_passwords_hint,
              options.detection,
              (value) => _with(detection: value),
            ),
            if (options.detection && !(_saved!.detection && _collected > 0))
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(localizations.collect_next),
              ),
            if (options.detection && _saved!.detection && _collected > 0)
              ListTile(
                leading: Icon(classic ? Icons.lock_open : Icons.visibility),
                title: Text(
                  classic
                      ? localizations.recover_keys
                      : localizations.view_passwords,
                ),
                subtitle: Text(localizations.collected_count(_collected)),
                trailing: const Icon(Icons.chevron_right),
                // Stays on top of this page so that the slot stays active.
                onTap: classic
                    ? () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const Mfkey32Menu(),
                        ),
                      )
                    : _showPasswords,
              ),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    final ready = !_loading && _error == null;
    final hasOptions = isMifareClassic(_type) || isMifareUltralight(_type);

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(localizations.slot_editor_title),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                onPressed: ready && !_saving ? _save : null,
                child: Text(localizations.save),
              ),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? ErrorPage(errorMessage: _error.toString())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Form(
                      key: _form,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      onChanged: () {
                        if (!_dirty) setState(() => _dirty = true);
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Section(
                            title: localizations.editor_card_section,
                            children: _identity(localizations),
                          ),
                          if (!_sameFamily(widget.slotType, _type) &&
                              hasOptions)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(localizations.behaviour_after_save),
                            )
                          else if (_edited != null && hasOptions)
                            ..._behaviour(localizations),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
