import 'package:chameleonultragui/gui/component/cancel_recovery.dart';
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';
import 'package:chameleonultragui/gui/component/key_check_marks.dart';
import 'package:chameleonultragui/gui/component/card_button.dart';
import 'package:chameleonultragui/gui/component/section.dart';
import 'package:chameleonultragui/gui/menu/dialogs/dictionary/export.dart';
import 'package:chameleonultragui/gui/page/read_card.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/recovery.dart';
import 'package:chameleonultragui/helpers/mifare_classic/value_blocks.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class MifareValueBlocksTool extends StatefulWidget {
  const MifareValueBlocksTool({super.key});

  @override
  State<MifareValueBlocksTool> createState() => _MifareValueBlocksToolState();
}

class _MifareValueBlocksToolState extends State<MifareValueBlocksTool> {
  final _amount = TextEditingController(text: '1');
  final _recoveryController = ExpansibleController();
  bool _dictionaryChecked = false;
  bool _copyMode = false;
  MifareValueBlocks? _card;
  HFCardInfo? _info;
  bool _busy = false;
  bool _skipDefault = false;
  bool _chooseDestination = false;
  int? _source;
  int? _destination;
  String? _error;
  String? _result;

  AppLocalizations get l => AppLocalizations.of(context)!;

  @override
  void dispose() {
    _amount.dispose();
    _recoveryController.dispose();
    super.dispose();
  }

  void _update() {
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() => _run(() async {
    setState(() {
      _card = null;
      _info = null;
      _source = null;
      _destination = null;
      _chooseDestination = false;
      _copyMode = false;
      _dictionaryChecked = false;
    });
    final appState = context.read<ChameleonGUIState>();
    final communicator = appState.communicator!;
    final (info, mfc, _) = await readHFInfo(context, _update);
    if (!mounted) return;
    if (!info.cardExist ||
        mfc.type == MifareClassicType.none ||
        mfc.recovery == null) {
      throw StateError(l.value_block_scan_classic);
    }
    final capabilities = await communicator.getDeviceCapabilities();
    if (!mounted) return;
    mfc.recovery!.dictionaries = [
      Dictionary(id: '', name: l.empty, keys: []),
      ...appState.sharedPreferencesProvider.getDictionaries(keyLength: 12),
    ];
    mfc.recovery!.selectedDictionary = mfc.recovery!.dictionaries.first;
    setState(() {
      _info = info;
      _card = MifareValueBlocks(
        communicator: communicator,
        recovery: mfc.recovery!,
        uid: info.uid,
        capabilities: capabilities.toSet(),
      );
    });
  });

  Future<void> _recover({required bool dictionary}) => _run(() async {
    final card = _card!;
    await card.ensureCard();
    card.recovery.error = '';
    if (dictionary) {
      try {
        await card.recovery.checkKeys(skipDefaultDictionary: _skipDefault);
        if (card.recovery.operation.wasCancelled) return;
        _dictionaryChecked = true;
      } catch (_) {
        for (var index = 0; index < card.recovery.checkMarks.length; index++) {
          if (card.recovery.checkMarks[index] ==
              ChameleonKeyCheckmark.checking) {
            card.recovery.checkMarks[index] = ChameleonKeyCheckmark.none;
          }
        }
        rethrow;
      }
    } else {
      await card.recovery.recoverKeys();
    }
    if (card.recovery.operation.wasCancelled) return;
    if (card.recovery.error.isNotEmpty) throw StateError(card.recovery.error);
    if (mounted && card.recovery.allKeysExists) {
      _recoveryController.collapse();
    }
    await _readLayout(card);
  });

  Future<void> _readLayout(MifareValueBlocks card) async {
    if (!card.capabilities.contains(ChameleonCommand.mf1ReadBlock.value)) {
      throw StateError(l.value_block_unsupported);
    }
    await card.refresh();
    if (!mounted) return;
    _source ??= List.generate(card.blockCount, (index) => index)
        .where((block) => card.isDataBlock(block) && card.value(block) != null)
        .firstOrNull;
    _result = null;
  }

  Future<void> _apply(ValueBlockOperation operation) async {
    final card = _card!;
    final source = _source;
    final copying = operation == ValueBlockOperation.transfer;
    if (copying != _copyMode) return;
    final destination = copying ? _destination : source;
    if (_busy || source == null || destination == null) return;
    final amount = operation == ValueBlockOperation.transfer
        ? 0
        : int.tryParse(_amount.text);
    final minimum = operation == ValueBlockOperation.write ? -0x80000000 : 0;
    if (amount == null || amount < minimum || amount > 0x7FFFFFFF) {
      setState(() => _error = '$minimum … 2147483647');
      return;
    }
    await _run(() async {
      await card.apply(operation, source, destination, amount);
      if (!mounted) return;
      _result = l.value_block_done;
      // A successful transfer must not look like a failed mutation if readback
      // is forbidden or the card was removed afterward.
      try {
        final data = await card.readBlock(destination);
        if (data == null) _result = l.value_block_done_unverified;
      } catch (_) {
        _result = l.value_block_done_unverified;
      }
    });
  }

  Widget _recovery(MifareValueBlocks card) {
    final recovery = card.recovery;
    final appState = context.read<ChameleonGUIState>();
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        key: ObjectKey(card),
        controller: _recoveryController,
        initiallyExpanded: !recovery.allKeysExists,
        title: Text(l.value_block_keys),
        subtitle: recovery.allKeysExists ? null : Text(l.value_block_keys_hint),
        childrenPadding: const EdgeInsets.all(16),
        children: [
          AbsorbPointer(
            absorbing: _busy,
            child: KeyCheckMarks(
              checkmarkCount: card.sectorCount,
              checkmarkPerRow: MediaQuery.sizeOf(context).width < 600 ? 8 : 16,
              checkMarks: recovery.checkMarks,
              validKeys: recovery.validKeys,
              onCheckmarkChanged: (index, state) => setState(() {
                recovery.checkMarks[index] = state;
                recovery.allKeysExists =
                    [
                      for (var sector = 0; sector < card.sectorCount; sector++)
                        for (var keyType = 0; keyType < 2; keyType++)
                          recovery.getSectorState(sector, keyType),
                    ].every(
                      (state) =>
                          state == ChameleonKeyCheckmark.found ||
                          state == ChameleonKeyCheckmark.disabled,
                    );
              }),
            ),
          ),
          if (!_dictionaryChecked) ...[
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.skip_default_dictionary),
              value: _skipDefault,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _skipDefault = value!),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            DropdownButtonFormField<String>(
              key: ObjectKey(recovery),
              initialValue: recovery.selectedDictionary!.id,
              decoration: InputDecoration(labelText: l.additional_key_dict),
              items: recovery.dictionaries
                  .map(
                    (dictionary) => DropdownMenuItem(
                      value: dictionary.id,
                      child: Text(
                        '${dictionary.name} (${dictionary.keys.length})',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: _busy
                  ? null
                  : (id) => setState(() {
                      recovery.selectedDictionary = recovery.dictionaries
                          .firstWhere((entry) => entry.id == id);
                    }),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              style: customCardButtonStyle(appState),
              onPressed: _busy ? null : () => _recover(dictionary: true),
              child: Text(l.check_keys_dict),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!recovery.allKeysExists)
                  ElevatedButton(
                    style: customCardButtonStyle(appState),
                    onPressed: _busy ? null : () => _recover(dictionary: false),
                    child: Text(l.recover_keys),
                  ),
                ElevatedButton(
                  style: customCardButtonStyle(appState),
                  onPressed: _busy
                      ? null
                      : () => showDialog(
                          context: context,
                          builder: (_) =>
                              DictionaryExportMenu(keys: recovery.validKeys),
                        ),
                  child: Text(l.export_to_dictionary),
                ),
              ],
            ),
          ],
          if (recovery.operation.isRunning)
            CancelRecovery(operation: recovery.operation),
          if (recovery.state.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(recovery.state),
          ],
          if (recovery.keyCheckProgress != null) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: recovery.keyCheckProgress),
          ],
          if (recovery.hardnestedProgress != null) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: recovery.hardnestedProgress),
          ],
        ],
      ),
    );
  }

  Widget _block(MifareValueBlocks card, int block) {
    final isData = card.isDataBlock(block);
    final knownKey = card.keyTypeFor(block, 0) != null;
    final value = card.value(block);
    final selected = block == (_chooseDestination ? _destination : _source);
    final colors = Theme.of(context).colorScheme;
    final label = block == 0
        ? l.value_block_manufacturer
        : !isData
        ? l.sector_trailer
        : !knownKey
        ? l.value_block_locked
        : card.blocks[block] == null
        ? l.value_block_unread
        : value == null
        ? l.value_block_data
        : '$value';
    return SizedBox(
      height: 84,
      child: Tooltip(
        message: '${l.block} $block • $label',
        child: Card(
          margin: EdgeInsets.zero,
          color: selected
              ? colors.primaryContainer
              : value != null
              ? colors.secondaryContainer
              : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected ? colors.primary : colors.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: InkWell(
            key: ValueKey('value-block-$block'),
            borderRadius: BorderRadius.circular(12),
            onTap: _busy || !isData || !knownKey
                ? null
                : () => setState(() {
                    if (_chooseDestination) {
                      _destination = block;
                    } else {
                      _source = block;
                    }
                    _error = null;
                    _result = null;
                  }),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$block',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                      if (!isData || !knownKey)
                        const Icon(Icons.lock_outline, size: 14),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    // Locked and reserved blocks show only the padlock.
                    !isData || !knownKey ? '' : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: value != null
                        ? Theme.of(context).textTheme.titleMedium
                        : null,
                  ),
                  Row(
                    children: [
                      if (_copyMode && _source == block)
                        const Icon(Icons.output, size: 14),
                      if (_copyMode && _destination == block)
                        const Icon(Icons.input, size: 14),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The blocks that hold a number, which is what most people are after.
  Widget _values(MifareValueBlocks card) {
    final blocks = [
      for (var block = 0; block < card.blockCount; block++)
        if (card.isDataBlock(block) && card.value(block) != null) block,
    ];
    final selected = _chooseDestination ? _destination : _source;

    return Section(
      title: l.value_blocks_found,
      children: [
        if (blocks.isEmpty)
          ListTile(title: Text(l.value_block_none_found))
        else
          for (final block in blocks)
            ListTile(
              key: ValueKey('value-row-$block'),
              selected: block == selected,
              leading: Icon(
                block == selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(
                '${card.value(block)}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              subtitle: Text('${l.block} $block'),
              onTap: _busy
                  ? null
                  : () => setState(() {
                      if (_chooseDestination) {
                        _destination = block;
                      } else {
                        _source = block;
                      }
                      _error = null;
                      _result = null;
                    }),
            ),
      ],
    );
  }

  Widget _sector(MifareValueBlocks card, int sector) {
    final first = mfClassicGetFirstBlockCountBySector(sector);
    final count = mfClassicGetBlockCountBySector(sector);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Text(
          '${l.sector} $sector',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        for (var row = 0; row < count; row += 4)
          Row(
            spacing: 4,
            children: [
              for (var offset = row; offset < row + 4; offset++)
                Expanded(child: _block(card, first + offset)),
            ],
          ),
      ],
    );
  }

  Widget _layout(MifareValueBlocks card) => Card(
    child: ExpansionTile(
      key: ValueKey('all-blocks-${identityHashCode(card)}'),
      shape: const Border(),
      title: Text(l.value_block_layout),
      // With nothing to list, the grid is the only way to pick a block.
      initiallyExpanded: !List.generate(
        card.blockCount,
        (block) => block,
      ).any((block) => card.isDataBlock(block) && card.value(block) != null),
      childrenPadding: const EdgeInsets.all(12),
      children: [
        Column(
          spacing: 12,
          children: [
            for (var sector = 0; sector < card.sectorCount; sector++)
              _sector(card, sector),
          ],
        ),
      ],
    ),
  );

  Widget _selection(
    String title,
    int? block,
    MifareValueBlocks card,
    bool destination,
  ) => Expanded(
    child: ChoiceChip(
      showCheckmark: false,
      selected: _chooseDestination == destination,
      onSelected: _busy
          ? null
          : (_) => setState(() => _chooseDestination = destination),
      label: Column(
        children: [
          Text(title),
          Text(block == null ? '—' : '${l.block} $block'),
          if (block != null) Text(card.value(block)?.toString() ?? '—'),
        ],
      ),
    ),
  );

  Widget _actions(MifareValueBlocks card) {
    final source = _source;
    bool canApply(ValueBlockOperation op) =>
        !_busy &&
        source != null &&
        card.canApply(
          op,
          source,
          op == ValueBlockOperation.transfer ? _destination ?? -1 : source,
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_copyMode) ...[
              Row(
                children: [
                  _selection(l.value_block_select_source, source, card, false),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(Icons.arrow_forward),
                  ),
                  _selection(
                    l.value_block_select_destination,
                    _destination,
                    card,
                    true,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: canApply(ValueBlockOperation.transfer)
                    ? () => _apply(ValueBlockOperation.transfer)
                    : null,
                icon: const Icon(Icons.arrow_forward),
                label: Text(l.value_block_copy),
              ),
            ] else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    source == null
                        ? l.value_block_select_block
                        : '${l.block} $source',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (source != null && card.value(source) != null)
                    Text(
                      '${card.value(source)}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: l.amount,
                  border: const OutlineInputBorder(),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  signed: true,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: canApply(ValueBlockOperation.increment)
                        ? () => _apply(ValueBlockOperation.increment)
                        : null,
                    icon: const Icon(Icons.add),
                    label: Text(l.value_block_increment),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: canApply(ValueBlockOperation.decrement)
                        ? () => _apply(ValueBlockOperation.decrement)
                        : null,
                    icon: const Icon(Icons.remove),
                    label: Text(l.value_block_decrement),
                  ),
                  OutlinedButton.icon(
                    onPressed: canApply(ValueBlockOperation.write)
                        ? () => _apply(ValueBlockOperation.write)
                        : null,
                    icon: const Icon(Icons.edit),
                    label: Text(l.value_block_write),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.value_block_copy_mode),
              value: _copyMode,
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      _copyMode = value;
                      _destination = null;
                      _chooseDestination = value && _source != null;
                      _error = null;
                      _result = null;
                    }),
            ),
            if (_result != null) Text(_result!),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }

  Widget _intro(bool connected) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        spacing: 12,
        children: [
          Icon(
            Icons.account_balance_wallet_outlined,
            size: 48,
            color: Theme.of(context).colorScheme.primary,
          ),
          Text(l.value_block_intro, textAlign: TextAlign.center),
          Text(l.value_block_scan_classic, textAlign: TextAlign.center),
          FilledButton.icon(
            onPressed: _busy || !connected ? null : _scan,
            icon: const Icon(Icons.nfc),
            label: Text(l.value_block_scan),
          ),
          if (!connected) Text(l.device_required),
        ],
      ),
    ),
  );

  Widget _summary(MifareValueBlocks card, bool connected) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(_info!.tech, style: Theme.of(context).textTheme.titleMedium),
          Text('${l.uid}: ${_info!.uid}'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: _busy || !connected ? null : _scan,
                icon: const Icon(Icons.nfc),
                label: Text(l.value_block_scan),
              ),
              if (_dictionaryChecked)
                OutlinedButton.icon(
                  onPressed: _busy || !connected
                      ? null
                      : () => _run(() => _readLayout(card)),
                  icon: const Icon(Icons.refresh),
                  label: Text(l.value_block_refresh),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final connected = context.watch<ChameleonGUIState>().communicator != null;
    final card = _card;
    // Nothing to show until the keys have opened at least one block.
    final read = card != null && card.blocks.any((block) => block != null);

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(l.live_value_blocks)),
        body: Column(
          children: [
            SizedBox(
              key: const ValueKey('value-progress'),
              height: 4,
              child: _busy ? const LinearProgressIndicator() : null,
            ),
            Expanded(
              // A scroll view rather than a lazy list, so the typed amount
              // and open sections survive scrolling.
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        if (card == null)
                          _intro(connected)
                        else
                          _summary(card, connected),
                        if (card == null && _error != null)
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        if (card != null) _recovery(card),
                        if (read) ...[
                          _values(card),
                          _actions(card),
                          _layout(card),
                        ] else if (card != null && _error != null)
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
