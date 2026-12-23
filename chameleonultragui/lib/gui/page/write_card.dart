import 'package:chameleonultragui/connector/serial_abstract.dart';
import 'package:chameleonultragui/gui/component/card_picker.dart';
import 'package:chameleonultragui/gui/component/mifare/vanity_sak_checkbox.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/vanity_sak.dart';
import 'package:chameleonultragui/helpers/mifare_classic/write/base.dart';
import 'package:chameleonultragui/helpers/write.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

class WriteCardPage extends StatefulWidget {
  const WriteCardPage({super.key});

  @override
  WriteCardPageState createState() => WriteCardPageState();
}

class WriteCardPageState extends State<WriteCardPage> {
  int step = 0;
  int progress = -1;
  bool written = false;
  bool vanitySak = false;
  bool showVanitySak = false;
  CardSave? card;
  AbstractWriteHelper? baseHelper;
  AbstractWriteHelper? helper;

  Future<void> selectCard() async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;

    final selectedCard = await showCardPicker(
      context,
      appState.sharedPreferencesProvider.getCards(),
      offer: (_) => true,
    );
    if (selectedCard == null || !mounted) return;

    setState(() {
      card = selectedCard;
      showVanitySak = mfClassicVanitySakVisibleInWrite(
        selectedCard.tag,
        selectedCard.data,
      );
      vanitySak = mfClassicVanitySakFromUidHex(selectedCard.uid) ?? false;
      baseHelper = AbstractWriteHelper.getClassByCardType(
        selectedCard.tag,
        appState,
        updateState,
        localizations,
      );
      helper = baseHelper?.getAvailableMethods().first;
    });

    await helper?.getCardType();
  }

  Future<void> detectMagicType() async {
    var appState = Provider.of<ChameleonGUIState>(context, listen: false);
    var scaffoldMessenger = ScaffoldMessenger.of(context);
    var localizations = AppLocalizations.of(context)!;

    if (!await appState.communicator!.isReaderDeviceMode()) {
      await appState.communicator!.setReaderDeviceMode(true);
    }

    for (final magicHelper in baseHelper!.getAvailableMethods()) {
      if (await magicHelper.isMagic(card)) {
        setState(() {
          helper = magicHelper;
        });

        try {
          await helper?.getCardType();
        } catch (_) {
          await helper?.getCardType();
        }

        appState.log!.i("Detected Magic card type: ${magicHelper.name}");
        scaffoldMessenger.hideCurrentSnackBar();
        var snackBar = SnackBar(
          content: Text(
            '${localizations.detected_magic_card_type}: ${helper!.name}',
          ),
          action: SnackBarAction(label: localizations.close, onPressed: () {}),
        );

        scaffoldMessenger.showSnackBar(snackBar);
        return;
      }
    }

    var snackBar = SnackBar(
      content: Text(localizations.failed_to_detect_magic_card_type),
      action: SnackBarAction(label: localizations.close, onPressed: () {}),
    );

    scaffoldMessenger.showSnackBar(snackBar);
  }

  void updateState() {
    setState(() {
      helper = helper;
    });
  }

  void updateProgress(int writeProgress) {
    if (!mounted) return;
    setState(() {
      progress = writeProgress;
    });
  }

  Future<void> writeCard() async {
    // Deep links must not switch pages (and dispose this one) mid-write.
    var appState = Provider.of<ChameleonGUIState>(context, listen: false);
    appState.writeInProgress = true;
    try {
      await _writeCard();
    } finally {
      appState.writeInProgress = false;
    }
  }

  Future<void> _writeCard() async {
    var appState = Provider.of<ChameleonGUIState>(context, listen: false);
    var scaffoldMessenger = ScaffoldMessenger.of(context);
    var localizations = AppLocalizations.of(context)!;
    SnackBar snackBar;
    bool success = false;
    updateProgress(0);

    try {
      if (!await appState.communicator!.isReaderDeviceMode()) {
        await appState.communicator!.setReaderDeviceMode(true);
      }

      if (helper is BaseMifareClassicWriteHelper) {
        (helper as BaseMifareClassicWriteHelper).vanitySak = vanitySak;
      }
      // The card may not have been on the reader when the dump was picked, and
      // a method picked from the dropdown hasn't read it at all
      await helper!.getCardType();
      if (!mounted) return; // left the page, don't start writing
      success = await helper!.writeData(card!, updateProgress);
    } catch (_) {
      // e.g. the reader timed out, report it as a failed write
    }

    if (!mounted) return;
    if (success) {
      snackBar = SnackBar(
        content: Text(localizations.magic_success_write),
        action: SnackBarAction(label: localizations.close, onPressed: () {}),
      );
    } else {
      snackBar = SnackBar(
        content: Text(localizations.magic_failed_write),
        action: SnackBarAction(label: localizations.close, onPressed: () {}),
      );
    }

    scaffoldMessenger.hideCurrentSnackBar();
    scaffoldMessenger.showSnackBar(snackBar);

    setState(() {
      written = true;
    });

    updateProgress(-1);
  }

  void onStepContinue() async {
    var localizations = AppLocalizations.of(context)!;
    var scaffoldMessenger = ScaffoldMessenger.of(context);
    var appState = Provider.of<ChameleonGUIState>(context, listen: false);

    if (appState.connector!.device == ChameleonDevice.lite) {
      showDialog<String>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: Text(localizations.no_supported),
          content: Text(
            localizations.lite_no_read,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context, localizations.ok),
              child: Text(localizations.ok),
            ),
          ],
        ),
      );

      return;
    }

    if (step != 2) {
      if (step == 1) {
        await helper?.reset();
      }
      setState(() {
        step++;
      });
    } else if (helper != null && helper!.isReady() && progress == -1) {
      SnackBar snackBar;
      updateProgress(0);

      try {
        // isCompatible is also false when there's no card, so say that instead
        if (helper is BaseMifareClassicWriteHelper &&
            await appState.communicator!.scan14443aTag() == null) {
          snackBar = SnackBar(
            content: Text(localizations.no_card_found),
            action: SnackBarAction(
              label: localizations.close,
              onPressed: () {},
            ),
          );

          scaffoldMessenger.hideCurrentSnackBar();
          scaffoldMessenger.showSnackBar(snackBar);
        } else if (!await helper!.isCompatible(card!)) {
          snackBar = SnackBar(
            content: Text(localizations.magic_incompatible_card),
            action: SnackBarAction(
              label: localizations.continue_anyway,
              onPressed: () async {
                await writeCard();
              },
            ),
          );

          scaffoldMessenger.hideCurrentSnackBar();
          scaffoldMessenger.showSnackBar(snackBar);
        } else {
          await writeCard();
        }
      } catch (_) {
        // e.g. the reader timed out
        if (!mounted) return;
        snackBar = SnackBar(
          content: Text(localizations.magic_failed_write),
          action: SnackBarAction(label: localizations.close, onPressed: () {}),
        );

        scaffoldMessenger.hideCurrentSnackBar();
        scaffoldMessenger.showSnackBar(snackBar);
      }

      updateProgress(-1);
    }
  }

  void onStepBack() async {
    setState(() {
      written = false;
      step--;
    });

    if (step == 1) {
      await helper?.reset();
    }
  }

  void onStepReset() async {
    setState(() {
      written = false;
      step = 0;
    });
  }

  List<Widget> createButtonsForStep(int step) {
    var localizations = AppLocalizations.of(context)!;

    if (written) {
      return [
        TextButton(
          onPressed: (progress == -1) ? onStepReset : null,
          child: Text(localizations.reset),
        ),
        FilledButton(
          onPressed: (progress == -1) ? onStepContinue : null,
          child: Text(localizations.write_again),
        ),
      ];
    }

    final canContinue = switch (step) {
      0 => card != null,
      1 => baseHelper != null,
      _ => helper != null && helper!.isReady() && progress == -1,
    };

    return [
      if (step != 0)
        TextButton(onPressed: onStepBack, child: Text(localizations.back)),
      FilledButton(
        onPressed: canContinue ? onStepContinue : null,
        child: Text(
          step == 2
              ? localizations.write_data_to_magic_card
              : localizations.next,
        ),
      ),
    ];
  }

  Widget _buildCardChoice(AppLocalizations localizations) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          style: const ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size.fromHeight(56)),
          ),
          onPressed: selectCard,
          icon: card == null
              ? const Icon(Icons.style_outlined)
              : Icon(
                  chameleonTagToFrequency(card!.tag) == TagFrequency.hf
                      ? Icons.contactless
                      : Icons.sensors,
                  color: card!.color,
                ),
          label: Text(card?.name ?? localizations.select_saved_card),
        ),
        if (showVanitySak)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: VanitySakCheckbox(
              value: vanitySak,
              onChanged: (v) => setState(() => vanitySak = v!),
            ),
          ),
      ],
    );
  }

  Widget _buildMagicChoice(Map<String, String> typeLocalization) {
    var localizations = AppLocalizations.of(context)!;

    if (baseHelper == null) {
      return Text(localizations.writing_is_not_yet_supported);
    }
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DropdownButton<AbstractWriteHelper>(
          value: helper,
          items: [
            for (final helperClass in baseHelper!.getAvailableMethods())
              DropdownMenuItem<AbstractWriteHelper>(
                value: helperClass,
                child: Text(typeLocalization[helperClass.name]!),
              ),
          ],
          onChanged: (AbstractWriteHelper? helperClass) {
            setState(() {
              helper = helperClass;
            });
          },
        ),
        if (baseHelper!.autoDetect)
          TextButton(
            onPressed: detectMagicType,
            child: Text(localizations.auto_detect_magic_card),
          ),
      ],
    );
  }

  Widget _buildWrite() {
    var localizations = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;

    if (progress != -1) {
      return LinearProgressIndicator(value: progress.toDouble() / 100);
    }
    if (helper == null || !helper!.isReady()) {
      return (helper != null && helper!.writeWidgetSupported())
          ? helper!.getWriteWidget(context, setState)
          : Text(localizations.error);
    }
    final warning = localizations.otp_magic_warning(
      localizations.write_data_to_magic_card,
    );
    if (helper!.getFailedBlocks().isNotEmpty) {
      return Text(
        "$warning ${localizations.some_blocks_failed_to_write}: ${helper!.getFailedBlocks().join(", ")}",
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(warning),
        Text(
          localizations.keep_stable_warning,
          style: TextStyle(color: scheme.error, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    var localizations = AppLocalizations.of(context)!;
    var typeLocalization = {
      'gen1': localizations.gen1,
      'gen2': localizations.gen2,
      'gen3': localizations.gen3,
      't55xx': localizations.t55xx,
    };

    final steps = [
      (
        title: localizations.select_saved_card_to_write,
        summary: card?.name,
        content: () => _buildCardChoice(localizations),
      ),
      (
        title: localizations.select_magic_card,
        summary: helper == null ? null : typeLocalization[helper!.name],
        content: () => _buildMagicChoice(typeLocalization),
      ),
      (
        title: localizations.write_data_to_magic_card,
        summary: null,
        content: _buildWrite,
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(localizations.write_card)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                for (final (index, item) in steps.indexed)
                  _StepCard(
                    number: index + 1,
                    title: item.title,
                    summary: index < step ? item.summary : null,
                    done: index < step,
                    child: index == step
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              item.content(),
                              const SizedBox(height: 16),
                              Wrap(
                                alignment: WrapAlignment.end,
                                spacing: 8,
                                children: createButtonsForStep(step),
                              ),
                            ],
                          )
                        : null,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One step of the write, opened only while it is the current one.
class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.number,
    required this.title,
    required this.summary,
    required this.done,
    required this.child,
  });

  final int number;
  final String title;
  final String? summary;
  final bool done;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = child != null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: current || done
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  foregroundColor: current || done
                      ? scheme.onPrimary
                      : scheme.onSurfaceVariant,
                  child: done
                      ? const Icon(Icons.check, size: 18)
                      : Text('$number'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      if (summary != null)
                        Text(summary!, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
            if (current) ...[const SizedBox(height: 16), child!],
          ],
        ),
      ),
    );
  }
}
