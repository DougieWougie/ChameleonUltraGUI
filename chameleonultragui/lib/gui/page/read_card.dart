import 'package:chameleonultragui/gui/component/mifare/classic.dart';
import 'package:chameleonultragui/gui/component/error_message.dart';
import 'package:chameleonultragui/gui/component/section.dart';
import 'package:chameleonultragui/gui/component/mifare/ultralight.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/recovery.dart';
import 'package:chameleonultragui/helpers/mifare_ultralight/general.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:chameleonultragui/connector/serial_abstract.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'dart:async';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

enum MifareClassicState {
  none,
  checkKeys,
  checkKeysOngoing,
  recovery,
  recoveryOngoing,
  dump,
  dumpOngoing,
  save,
}

// cardExist true because we don't show error to user if nothing is done
class HFCardInfo {
  String uid;
  String sak;
  String atqa;
  String tech;
  String ats;
  TagType type;
  bool cardExist;

  HFCardInfo({
    this.uid = '',
    this.sak = '',
    this.atqa = '',
    this.tech = '',
    this.ats = '',
    this.type = TagType.unknown,
    this.cardExist = true,
  });
}

class LFCardInfo {
  LFCard? card;
  bool cardExist;

  LFCardInfo({this.cardExist = true});
}

class MifareClassicInfo {
  bool isEV1;
  MifareClassicRecovery? recovery;
  MifareClassicType type;
  MifareClassicState state;
  NTLevel? ntLevel;
  bool? hasBackdoor;

  MifareClassicInfo({
    MifareClassicRecovery? recovery,
    this.isEV1 = false,
    this.type = MifareClassicType.none,
    this.state = MifareClassicState.none,
    NTLevel? ntLevel,
    bool? hasBackdoor,
  });
}

class MifareUltralightInfo {
  Uint8List? version;
  Uint8List? signature;

  MifareUltralightInfo();
}

class ReadCardPage extends StatefulWidget {
  const ReadCardPage({super.key});

  @override
  ReadCardPageState createState() => ReadCardPageState();
}

class ReadCardPageState extends State<ReadCardPage> {
  String dumpName = "";
  HFCardInfo hfInfo = HFCardInfo();
  LFCardInfo lfInfo = LFCardInfo();
  MifareClassicInfo mfcInfo = MifareClassicInfo();
  MifareUltralightInfo mfuInfo = MifareUltralightInfo();

  bool isContinuousHFScan = false;
  bool isContinuousLFScan = false;
  bool scanInProgress = false;
  bool _showLF = false;
  Timer? hfScanTimer;
  Timer? lfScanTimer;

  void updateMifareClassicRecovery() {
    setState(() {
      mfcInfo.recovery = mfcInfo.recovery;
    });
  }

  void updateMifareClassicInfo() {
    setState(() {
      mfcInfo = mfcInfo;
    });
  }

  Future<void> readLFInfo() async {
    var appState = Provider.of<ChameleonGUIState>(context, listen: false);

    setState(() {
      lfInfo = LFCardInfo();
    });

    if (!await appState.communicator!.isReaderDeviceMode()) {
      await appState.communicator!.setReaderDeviceMode(true);
    }

    LFCard? card = await appState.communicator!.readEM410X();
    card ??= await appState.communicator!.readHIDProx();
    card ??= await appState.communicator!.readViking();
    card ??= await appState.communicator!.readPac();
    card ??= await appState.communicator!.readIoProx();
    card ??= await appState.communicator!.readJablotron();

    if (!mounted) return;
    setState(() {
      if (card != null) {
        lfInfo.card = card;
      } else {
        lfInfo.cardExist = false;
      }
    });
  }

  Future<void> scanHF() async {
    final info = await readHFInfo(context, updateMifareClassicRecovery);
    if (!mounted) return;
    setState(() {
      hfInfo = info.$1;
      mfcInfo = info.$2;
      mfuInfo = info.$3;
    });
  }

  Future<void> startContinuousHFScan() async {
    if (isContinuousHFScan) return;

    setState(() {
      isContinuousHFScan = true;
    });

    const scanInterval = Duration(seconds: 2);
    const maxDuration = Duration(minutes: 1);

    DateTime startTime = DateTime.now();

    hfScanTimer = Timer.periodic(scanInterval, (timer) async {
      if (DateTime.now().difference(startTime) > maxDuration || !mounted) {
        stopContinuousHFScan();
        return;
      }

      await scanHF();
      if (hfInfo.cardExist && hfInfo.uid.isNotEmpty) {
        stopContinuousHFScan();
      }
    });

    await scanHF();
    if (hfInfo.cardExist && hfInfo.uid.isNotEmpty) {
      stopContinuousHFScan();
    }
  }

  void stopContinuousHFScan() {
    if (hfScanTimer != null) {
      hfScanTimer?.cancel();
      hfScanTimer = null;

      if (mounted) {
        setState(() {
          isContinuousHFScan = false;
        });
      }
    }
  }

  Future<void> startContinuousLFScan() async {
    if (isContinuousLFScan) return;

    setState(() {
      isContinuousLFScan = true;
    });

    const scanInterval = Duration(seconds: 2);
    const maxDuration = Duration(minutes: 1);

    DateTime startTime = DateTime.now();

    lfScanTimer = Timer.periodic(scanInterval, (timer) async {
      if (DateTime.now().difference(startTime) > maxDuration || !mounted) {
        stopContinuousLFScan();
        return;
      }

      await readLFInfo();

      if (lfInfo.cardExist && lfInfo.card != null) {
        stopContinuousLFScan();
      }
    });

    await readLFInfo();
    if (lfInfo.cardExist && lfInfo.card != null) {
      stopContinuousLFScan();
    }
  }

  void stopContinuousLFScan() {
    if (lfScanTimer != null) {
      lfScanTimer?.cancel();
      lfScanTimer = null;

      if (mounted) {
        setState(() {
          isContinuousLFScan = false;
        });
      }
    }
  }

  @override
  void dispose() {
    // Cancel directly: the widget can no longer be rebuilt.
    hfScanTimer?.cancel();
    lfScanTimer?.cancel();
    super.dispose();
  }

  Future<void> saveHFCard() async {
    var appState = Provider.of<ChameleonGUIState>(context, listen: false);
    var localizations = AppLocalizations.of(context)!;

    var tags = appState.sharedPreferencesProvider.getCards();
    tags.add(
      CardSave(
        uid: hfInfo.uid,
        sak: hexToBytes(hfInfo.sak)[0],
        atqa: hexToBytes(hfInfo.atqa),
        name: dumpName,
        tag: hfInfo.type != TagType.unknown ? hfInfo.type : TagType.mifare1K,
        data: [],
        ats: (hfInfo.ats != localizations.no)
            ? hexToBytes(hfInfo.ats)
            : Uint8List(0),
        extraData: CardSaveExtra(
          ultralightSignature: mfuInfo.signature,
          ultralightVersion: mfuInfo.version,
          ultralightCounters: [],
        ),
      ),
    );

    appState.sharedPreferencesProvider.setCards(tags);
  }

  Future<void> saveLFCard() async {
    var appState = Provider.of<ChameleonGUIState>(context, listen: false);

    var tags = appState.sharedPreferencesProvider.getCards();
    tags.add(
      CardSave(
        uid: lfInfo.card.toString(),
        name: dumpName,
        tag: lfInfo.card!.type,
      ),
    );
    appState.sharedPreferencesProvider.setCards(tags);
  }

  /// Runs [scan] on an Ultra; a Lite has no reader.
  Future<void> _scan(Future<void> Function() scan) async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);

    if (appState.connector!.device == ChameleonDevice.lite) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(localizations.no_supported),
          content: Text(localizations.lite_no_read),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(localizations.ok),
            ),
          ],
        ),
      );
      return;
    }
    if (appState.connector!.device != ChameleonDevice.ultra) {
      appState.changesMade();
      return;
    }

    setState(() => scanInProgress = true);
    try {
      await scan();
    } catch (e) {
      appState.log!.e(e);
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => scanInProgress = false);
    }
  }

  Future<void> _askNameAndSave(Future<void> Function() save) async {
    final localizations = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    dumpName = '';

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(localizations.enter_name_of_card),
        content: TextField(
          autofocus: true,
          onChanged: (value) => dumpName = value,
          decoration: InputDecoration(labelText: localizations.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(localizations.cancel),
          ),
          FilledButton(
            onPressed: () async {
              await save();
              messenger.showSnackBar(
                SnackBar(content: Text(localizations.card_saved)),
              );
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: Text(localizations.save),
          ),
        ],
      ),
    );
  }

  Future<void> _overrideType() async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;

    final type = await showDialog<TagType>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(localizations.override_card_type),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(localizations.override_card_type_description),
          ),
          for (final type in [
            ...getTagTypesByFrequency(TagFrequency.hf),
            TagType.unknown,
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, type),
              child: Text(chameleonTagToString(type, localizations)),
            ),
        ],
      ),
    );
    if (type == null || !mounted) return;

    setState(() {
      hfInfo.type = type;
      hfInfo.tech = chameleonTagToString(type, localizations);
    });
    if (isMifareClassic(type)) {
      final info = await performMifareClassicScan(
        appState.communicator!,
        mfcInfo,
        context,
        updateMifareClassicRecovery,
        override: type,
      );
      if (mounted) setState(() => mfcInfo = info.$2);
    } else if (isMifareUltralight(type)) {
      final info = await performMifareUltralightScan(
        appState.communicator!,
        mfuInfo,
        override: type,
      );
      if (mounted) setState(() => mfuInfo = info.$2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(title: Text(localizations.read_card)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<bool>(
                  style: const ButtonStyle(
                    minimumSize: WidgetStatePropertyAll(Size.fromHeight(48)),
                  ),
                  segments: [
                    ButtonSegment(
                      value: false,
                      icon: const Icon(Icons.contactless),
                      label: Text(localizations.read_hf),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.sensors),
                      label: Text(localizations.read_lf),
                    ),
                  ],
                  selected: {_showLF},
                  onSelectionChanged: (value) =>
                      setState(() => _showLF = value.first),
                ),
                const SizedBox(height: 16),
                // Both stay built, so a key recovery survives switching.
                IndexedStack(
                  index: _showLF ? 1 : 0,
                  children: [_buildHF(localizations), _buildLF(localizations)],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHF(AppLocalizations localizations) {
    final found = hfInfo.uid.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _ScanButtons(
          busy: scanInProgress,
          continuous: isContinuousHFScan,
          onScan: () => _scan(scanHF),
          onContinuous: () => _scan(startContinuousHFScan),
          onStop: stopContinuousHFScan,
        ),
        if (!hfInfo.cardExist)
          ErrorMessage(errorMessage: localizations.no_card_found),
        if (!found && hfInfo.cardExist) const _ScanHint(),
        if (found)
          _ResultCard(
            type: hfInfo.tech,
            uid: hfInfo.uid,
            onEditType: _overrideType,
            details: {
              localizations.sak: hfInfo.sak,
              localizations.atqa: hfInfo.atqa,
              localizations.ats: hfInfo.ats,
              if (isMifareClassic(hfInfo.type) && mfcInfo.ntLevel != null)
                localizations.prng_type: mfClassicGetPrngType(
                  mfcInfo.ntLevel!,
                  localizations,
                ),
              if (isMifareClassic(hfInfo.type) && mfcInfo.hasBackdoor != null)
                localizations.has_backdoor_support: mfcInfo.hasBackdoor!
                    ? localizations.yes
                    : localizations.no,
            },
            saveLabel: localizations.save_only_uid,
            onSave: () => _askNameAndSave(saveHFCard),
          ),
        if (isMifareClassic(hfInfo.type))
          _keysCard(
            localizations,
            MifareClassicHelper(
              mfcInfo: mfcInfo,
              hfInfo: hfInfo,
              showTitle: false,
            ),
          ),
        if (isMifareUltralight(hfInfo.type))
          _keysCard(localizations, MifareUltralightHelper(hfInfo: hfInfo)),
      ],
    );
  }

  Widget _keysCard(AppLocalizations localizations, Widget child) => Section(
    title: localizations.keys,
    children: [Padding(padding: const EdgeInsets.all(16), child: child)],
  );

  Widget _buildLF(AppLocalizations localizations) {
    final card = lfInfo.card;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _ScanButtons(
          busy: scanInProgress,
          continuous: isContinuousLFScan,
          onScan: () => _scan(readLFInfo),
          onContinuous: () => _scan(startContinuousLFScan),
          onStop: stopContinuousLFScan,
        ),
        if (!lfInfo.cardExist)
          ErrorMessage(errorMessage: localizations.no_card_found),
        if (card == null && lfInfo.cardExist) const _ScanHint(),
        if (card != null)
          _ResultCard(
            type: chameleonTagToString(card.type, localizations),
            uid: card.toViewableString(),
            saveLabel: localizations.save,
            onSave: () => _askNameAndSave(saveLFCard),
          ),
      ],
    );
  }
}

class _ScanButtons extends StatelessWidget {
  const _ScanButtons({
    required this.busy,
    required this.continuous,
    required this.onScan,
    required this.onContinuous,
    required this.onStop,
  });

  final bool busy;
  final bool continuous;
  final VoidCallback onScan;
  final VoidCallback onContinuous;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        FilledButton.icon(
          style: const ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size.fromHeight(72)),
          ),
          onPressed: busy || continuous ? null : onScan,
          icon: const Icon(Icons.contactless),
          label: Text(localizations.read),
        ),
        if (busy || continuous) const LinearProgressIndicator(),
        TextButton(
          onPressed: continuous ? onStop : (busy ? null : onContinuous),
          child: Text(
            continuous ? localizations.cancel : localizations.continuous_scan,
          ),
        ),
      ],
    );
  }
}

class _ScanHint extends StatelessWidget {
  const _ScanHint();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(
      AppLocalizations.of(context)!.hold_card_hint,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyLarge,
    ),
  );
}

/// What was read: type and UID up front, the rest folded away.
class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.type,
    required this.uid,
    required this.saveLabel,
    required this.onSave,
    this.details = const {},
    this.onEditType,
  });

  final String type;
  final String uid;
  final String saveLabel;
  final VoidCallback onSave;
  final Map<String, String> details;
  final VoidCallback? onEditType;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(type, style: theme.textTheme.titleLarge)),
                if (onEditType != null)
                  IconButton(
                    tooltip: localizations.override_card_type,
                    onPressed: onEditType,
                    icon: const Icon(Icons.edit),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            SelectableText(
              '${localizations.uid}: $uid',
              style: theme.textTheme.bodyLarge?.copyWith(
                fontFamily: 'RobotoMono',
              ),
            ),
            if (details.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(localizations.card_details),
                expandedAlignment: Alignment.centerLeft,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final detail in details.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: SelectableText('${detail.key}: ${detail.value}'),
                    ),
                ],
              ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onSave,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(saveLabel),
            ),
          ],
        ),
      ),
    );
  }
}
