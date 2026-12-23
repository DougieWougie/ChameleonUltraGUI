import 'package:chameleonultragui/gui/component/cancel_recovery.dart';

import 'dart:typed_data';

import 'package:chameleonultragui/gui/component/error_message.dart';
import 'package:chameleonultragui/gui/component/key_check_marks.dart';
import 'package:chameleonultragui/gui/menu/dialogs/dictionary/export.dart';
import 'package:chameleonultragui/gui/page/read_card.dart';
import 'package:chameleonultragui/gui/menu/pages/dump_editor.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/recovery.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class MifareClassicHelper extends StatefulWidget {
  final HFCardInfo hfInfo;
  final MifareClassicInfo mfcInfo;
  final bool allowSave;
  final bool showTitle;

  const MifareClassicHelper({
    super.key,
    required this.hfInfo,
    required this.mfcInfo,
    this.allowSave = true,
    this.showTitle = true,
  });

  @override
  State<StatefulWidget> createState() => CardReaderState();
}

class CardReaderState extends State<MifareClassicHelper> {
  String dumpName = "";
  bool skipDefaultDictionary = false;

  Future<void> exportFoundKeys() async {
    await showDialog(
      context: context,
      builder: (BuildContext context) {
        return DictionaryExportMenu(keys: widget.mfcInfo.recovery!.validKeys);
      },
    );
  }

  Future<void> saveCard({bool bin = false, bool skipDump = false}) async {
    var appState = Provider.of<ChameleonGUIState>(context, listen: false);

    var localizations = AppLocalizations.of(context)!;
    Uint8List cardDump = Uint8List(0);
    if (!skipDump) {
      cardDump = mfClassicGetExportBytes(
        widget.mfcInfo.type,
        widget.mfcInfo.recovery!.cardData,
        isEV1: widget.mfcInfo.isEV1,
      );
    }

    if (bin) {
      await FilePicker.saveFile(
        dialogTitle: '${localizations.output_file}:',
        fileName: '${widget.hfInfo.uid.replaceAll(" ", "")}.bin',
        bytes: cardDump,
      );
    } else {
      var tags = appState.sharedPreferencesProvider.getCards();
      tags.add(
        CardSave(
          uid: widget.hfInfo.uid,
          sak: hexToBytes(widget.hfInfo.sak)[0],
          atqa: hexToBytes(widget.hfInfo.atqa),
          name: dumpName,
          tag: (skipDump)
              ? TagType.mifare1K
              : mfClassicGetChameleonTagType(widget.mfcInfo.type),
          data: widget.mfcInfo.recovery!.cardData,
          ats: (widget.hfInfo.ats != localizations.no)
              ? hexToBytes(widget.hfInfo.ats)
              : Uint8List(0),
        ),
      );
      appState.sharedPreferencesProvider.setCards(tags);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    var localizations = AppLocalizations.of(context)!;
    final isSmallScreen = screenSize.width < 800;

    double checkmarkFontSize = isSmallScreen ? 12 : 16;
    double checkmarkSize = isSmallScreen ? 16 : 20;
    int checkmarkPerRow = (screenSize.width < 600) ? 8 : 16;

    var appState = context.watch<ChameleonGUIState>();
    widget.mfcInfo.recovery?.dictionaries = appState.sharedPreferencesProvider
        .getDictionaries(keyLength: 12);
    widget.mfcInfo.recovery?.dictionaries.insert(
      0,
      Dictionary(id: "", name: localizations.empty, keys: []),
    );
    widget.mfcInfo.recovery?.selectedDictionary ??=
        widget.mfcInfo.recovery?.dictionaries[0];

    WakelockPlus.toggle(
      enable: [
        MifareClassicState.checkKeysOngoing,
        MifareClassicState.recoveryOngoing,
        MifareClassicState.dumpOngoing,
      ].contains(widget.mfcInfo.state),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showTitle) ...[
          const SizedBox(height: 16),
          Text(
            localizations.keys,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
        ],
        if (widget.mfcInfo.recovery != null) ...[
          Row(
            children: [
              const Spacer(),
              KeyCheckMarks(
                checkMarks: widget.mfcInfo.recovery!.checkMarks,
                validKeys: widget.mfcInfo.recovery!.validKeys,
                fontSize: checkmarkFontSize,
                checkmarkSize: checkmarkSize,
                checkmarkCount: mfClassicGetSectorCount(
                  widget.mfcInfo.type,
                  isEV1: widget.mfcInfo.isEV1,
                ),
                checkmarkPerRow: checkmarkPerRow,
                onCheckmarkChanged: (index, newValue) {
                  widget.mfcInfo.recovery!.checkMarks[index] = newValue;
                  widget.mfcInfo.recovery!.update();
                },
              ),
              const Spacer(),
            ],
          ),
          if (widget.mfcInfo.recovery?.error != "") ...[
            const SizedBox(height: 16),
            ErrorMessage(errorMessage: widget.mfcInfo.recovery!.error),
          ],
          if (widget.mfcInfo.recovery?.state != "") ...[
            const SizedBox(height: 8),
            Text(widget.mfcInfo.recovery!.state),
          ],
          const SizedBox(height: 12),
          if (widget.mfcInfo.recovery?.dumpProgress != 0) ...[
            LinearProgressIndicator(
              value: widget.mfcInfo.recovery?.dumpProgress,
            ),
            const SizedBox(height: 8),
          ],
          if (widget.mfcInfo.recovery?.hardnestedProgress != null &&
              widget.mfcInfo.recovery?.error == "") ...[
            LinearProgressIndicator(
              value: widget.mfcInfo.recovery?.hardnestedProgress,
            ),
            const SizedBox(height: 12),
          ],
          if (widget.mfcInfo.recovery?.keyCheckProgress != null) ...[
            LinearProgressIndicator(
              value: widget.mfcInfo.recovery?.keyCheckProgress,
            ),
            const SizedBox(height: 12),
          ],
          if (widget.mfcInfo.recovery!.operation.isRunning)
            CancelRecovery(operation: widget.mfcInfo.recovery!.operation),
          if (widget.mfcInfo.state == MifareClassicState.recovery ||
              widget.mfcInfo.state == MifareClassicState.recoveryOngoing)
            _ButtonStack(
              children: [
                FilledButton(
                  onPressed:
                      (widget.mfcInfo.state == MifareClassicState.recovery)
                      ? () async {
                          setState(() {
                            widget.mfcInfo.state =
                                MifareClassicState.recoveryOngoing;
                          });

                          await widget.mfcInfo.recovery?.recoverKeys();

                          if (widget.mfcInfo.recovery!.operation.wasCancelled ||
                              widget.mfcInfo.recovery!.error.isNotEmpty) {
                            setState(() {
                              widget.mfcInfo.state =
                                  MifareClassicState.recovery;
                            });
                          } else {
                            setState(() {
                              widget.mfcInfo.state = MifareClassicState.dump;
                            });
                          }
                        }
                      : null,
                  child: Text(localizations.recover_keys),
                ),
                if (widget.allowSave) ...[
                  FilledButton.tonal(
                    onPressed:
                        (widget.mfcInfo.state == MifareClassicState.recovery)
                        ? () async {
                            setState(() {
                              widget.mfcInfo.state =
                                  MifareClassicState.dumpOngoing;
                            });

                            try {
                              await widget.mfcInfo.recovery?.dumpData();

                              setState(() {
                                widget.mfcInfo.recovery?.dumpProgress = 0;
                                widget.mfcInfo.state =
                                    widget
                                        .mfcInfo
                                        .recovery!
                                        .operation
                                        .wasCancelled
                                    ? MifareClassicState.recovery
                                    : MifareClassicState.save;
                              });
                            } catch (_) {
                              setState(() {
                                widget.mfcInfo.recovery?.error =
                                    localizations.recovery_error_dump_data;
                                widget.mfcInfo.state = MifareClassicState.dump;
                              });
                            }
                          }
                        : null,
                    child: Text(localizations.dump_partial_data),
                  ),
                ],
                FilledButton.tonal(
                  onPressed: () async {
                    await exportFoundKeys();
                  },
                  child: Text(localizations.export_to_dictionary),
                ),
              ],
            ),
          if (widget.mfcInfo.state == MifareClassicState.checkKeys ||
              widget.mfcInfo.state == MifareClassicState.checkKeysOngoing)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.mfcInfo.state == MifareClassicState.checkKeys)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(localizations.skip_default_dictionary),
                        value: skipDefaultDictionary,
                        onChanged: (bool? newValue) {
                          setState(() {
                            skipDefaultDictionary = newValue!;
                          });
                        },
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                      const SizedBox(height: 8),
                      Text(localizations.additional_key_dict),
                      const SizedBox(height: 4),
                      DropdownButton<String>(
                        isExpanded: true,
                        value: widget.mfcInfo.recovery?.selectedDictionary!.id,
                        items: widget.mfcInfo.recovery?.dictionaries
                            .map<DropdownMenuItem<String>>((
                              Dictionary dictionary,
                            ) {
                              return DropdownMenuItem<String>(
                                value: dictionary.id,
                                child: Text(
                                  "${dictionary.name} (${dictionary.keys.length} ${localizations.keys.toLowerCase()})",
                                ),
                              );
                            })
                            .toList(),
                        onChanged: (String? newValue) {
                          for (var dictionary
                              in widget.mfcInfo.recovery!.dictionaries) {
                            if (dictionary.id == newValue) {
                              setState(() {
                                widget.mfcInfo.recovery?.selectedDictionary =
                                    dictionary;
                              });
                              break;
                            }
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                FilledButton(
                  onPressed:
                      (widget.mfcInfo.state == MifareClassicState.checkKeys)
                      ? () async {
                          setState(() {
                            widget.mfcInfo.state =
                                MifareClassicState.checkKeysOngoing;
                          });

                          try {
                            await widget.mfcInfo.recovery!.checkKeys(
                              skipDefaultDictionary: skipDefaultDictionary,
                            );

                            if (widget
                                .mfcInfo
                                .recovery!
                                .operation
                                .wasCancelled) {
                              if (mounted) {
                                setState(
                                  () => widget.mfcInfo.state =
                                      MifareClassicState.checkKeys,
                                );
                              }
                              return;
                            }
                            if (widget.mfcInfo.recovery!.allKeysExists) {
                              // all keys exists
                              setState(() {
                                widget.mfcInfo.state = MifareClassicState.dump;
                              });
                            } else {
                              setState(() {
                                widget.mfcInfo.state =
                                    MifareClassicState.recovery;
                              });
                            }
                          } catch (_) {
                            for (
                              var checkmark = 0;
                              checkmark < 80;
                              checkmark++
                            ) {
                              if (widget
                                      .mfcInfo
                                      .recovery
                                      ?.checkMarks[checkmark] ==
                                  ChameleonKeyCheckmark.checking) {
                                widget.mfcInfo.recovery?.checkMarks[checkmark] =
                                    ChameleonKeyCheckmark.none;
                              }
                            }

                            try {
                              setState(() {
                                widget.mfcInfo.recovery?.checkMarks =
                                    widget.mfcInfo.recovery!.checkMarks;
                                widget.mfcInfo.recovery?.error =
                                    localizations.recovery_error_dict;
                                widget.mfcInfo.state =
                                    MifareClassicState.checkKeys;
                              });
                            } catch (_) {}
                          }
                        }
                      : null,
                  child: Text(localizations.check_keys_dict),
                ),
              ],
            ),
          if ((widget.mfcInfo.state == MifareClassicState.dump ||
                  widget.mfcInfo.state == MifareClassicState.dumpOngoing) &&
              widget.allowSave)
            _ButtonStack(
              children: [
                FilledButton(
                  onPressed: (widget.mfcInfo.state == MifareClassicState.dump)
                      ? () async {
                          setState(() {
                            widget.mfcInfo.state =
                                MifareClassicState.dumpOngoing;
                          });

                          try {
                            await widget.mfcInfo.recovery?.dumpData();

                            setState(() {
                              widget.mfcInfo.recovery?.dumpProgress = 0;
                              widget.mfcInfo.state =
                                  widget
                                      .mfcInfo
                                      .recovery!
                                      .operation
                                      .wasCancelled
                                  ? MifareClassicState.dump
                                  : MifareClassicState.save;
                            });
                          } catch (_) {
                            setState(() {
                              widget.mfcInfo.recovery?.error =
                                  localizations.recovery_error_dump_data;
                              widget.mfcInfo.state = MifareClassicState.dump;
                            });
                          }
                        }
                      : null,
                  child: Text(localizations.dump_card),
                ),
                FilledButton.tonal(
                  onPressed: () async {
                    await exportFoundKeys();
                  },
                  child: Text(localizations.export_to_dictionary),
                ),
              ],
            ),
        ],
        if (widget.mfcInfo.state == MifareClassicState.save && widget.allowSave)
          _ButtonStack(
            children: [
              FilledButton.tonal(
                onPressed: () async {
                  final viewCard = CardSave(
                    uid: widget.hfInfo.uid,
                    sak: hexToBytes(widget.hfInfo.sak)[0],
                    atqa: hexToBytes(widget.hfInfo.atqa),
                    name: dumpName,
                    tag: mfClassicGetChameleonTagType(widget.mfcInfo.type),
                    data: widget.mfcInfo.recovery!.cardData,
                    ats: (widget.hfInfo.ats != localizations.no)
                        ? hexToBytes(widget.hfInfo.ats)
                        : Uint8List(0),
                  );
                  await showDialog(
                    context: context,
                    builder: (context) => DumpEditor(
                      cardSave: viewCard,
                      onSave: (data) {
                        // Apply edits back so a later save uses the
                        // modified dump without re-reading the card.
                        widget.mfcInfo.recovery!.cardData = data;
                      },
                    ),
                  );
                  if (context.mounted) {
                    setState(() {});
                  }
                },
                child: Text(localizations.view_dump),
              ),
              FilledButton(
                onPressed: () async {
                  await showDialog(
                    context: context,
                    builder: (BuildContext context) {
                      return AlertDialog(
                        title: Text(localizations.enter_name_of_card),
                        content: TextField(
                          onChanged: (value) {
                            setState(() {
                              dumpName = value;
                            });
                          },
                        ),
                        actions: [
                          TextButton(
                            onPressed: () async {
                              await saveCard();
                              if (context.mounted) {
                                Navigator.pop(context);
                              }
                            },
                            child: Text(localizations.ok),
                          ),
                          FilledButton(
                            onPressed: () {
                              Navigator.pop(
                                context,
                              ); // Close the modal without saving
                            },
                            child: Text(localizations.cancel),
                          ),
                        ],
                      );
                    },
                  );
                },
                child: Text(localizations.save),
              ),
              FilledButton.tonal(
                onPressed: () async {
                  await saveCard(bin: true);
                },
                child: Text(localizations.save_as(".bin")),
              ),
            ],
          ),
      ],
    );
  }
}

class _ButtonStack extends StatelessWidget {
  final List<Widget> children;

  const _ButtonStack({required this.children});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: children,
  );
}
