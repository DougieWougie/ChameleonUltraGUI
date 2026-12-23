import 'dart:convert';
import 'dart:io';

import 'package:chameleonultragui/gui/menu/dialogs/card/view.dart';
import 'package:chameleonultragui/gui/menu/dialogs/dictionary/edit.dart';
import 'package:chameleonultragui/gui/menu/dialogs/dictionary/view.dart';
import 'package:chameleonultragui/helpers/card_save_converters.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/mifare_classic/general.dart';
import 'package:chameleonultragui/helpers/mifare_ultralight/general.dart';
import 'package:chameleonultragui/helpers/validators.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/services/card_library.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:chameleonultragui/gui/component/color_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' show basename;
import 'package:provider/provider.dart';
import 'package:chameleonultragui/gui/menu/dialogs/card/edit.dart';
import 'package:chameleonultragui/gui/menu/dialogs/card/create.dart';
import 'package:chameleonultragui/gui/menu/dialogs/confirm_delete.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

class SavedCardsPage extends StatefulWidget {
  const SavedCardsPage({super.key});

  @override
  SavedCardsPageState createState() => SavedCardsPageState();
}

class SavedCardsPageState extends State<SavedCardsPage>
    with SingleTickerProviderStateMixin {
  TagType selectedType = TagType.unknown;
  String? currentFolderId;
  String? currentDictionaryFolderId;
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() => setState(() {}));

  CardLibrary get _library =>
      CardLibrary(context.read<ChameleonGUIState>().sharedPreferencesProvider);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// Applies a change to the library and redraws.
  void _change(void Function(CardLibrary library) change) {
    change(_library);
    context.read<ChameleonGUIState>().changesMade();
  }

  Future<void> _createCard() async {
    await showDialog(
      context: context,
      builder: (context) => CardCreateMenu(folderId: currentFolderId),
    );
  }

  Future<void> _editFolder([CardFolder? folder]) async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final name = TextEditingController(text: folder?.name ?? '');
    var color = folder?.color ?? Colors.deepOrange;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            folder == null
                ? localizations.create_folder
                : localizations.edit_folder,
          ),
          content: TextField(
            controller: name,
            autofocus: true,
            decoration: InputDecoration(
              labelText: localizations.name,
              prefixIcon: IconButton(
                icon: Icon(Icons.folder, color: color),
                tooltip: localizations.pick_color,
                onPressed: () async {
                  var picked = color;
                  final accepted = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(localizations.folder_color),
                      content: SingleChildScrollView(
                        child: AppColorPicker(
                          pickerColor: picked,
                          onColorChanged: (value) => picked = value,
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: Text(localizations.cancel),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(localizations.ok),
                        ),
                      ],
                    ),
                  );
                  if (accepted == true) {
                    setDialogState(() => color = picked);
                  }
                },
              ),
            ),
            onSubmitted: (_) =>
                Navigator.pop(dialogContext, name.text.trim().isNotEmpty),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(localizations.cancel),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, name.text.trim().isNotEmpty),
              child: Text(
                folder == null ? localizations.create : localizations.save,
              ),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    _library.saveCardFolder(
      folder,
      name: name.text.trim(),
      color: color,
      parentId: currentFolderId,
    );
    appState.changesMade();
  }

  /// Asks where to move something. Returns a folder id, '__root__' for the
  /// top level, or null if cancelled.
  Future<String?> _pickDestination(
    String rootLabel,
    List<(String, String, Color)> folders,
  ) {
    final localizations = AppLocalizations.of(context)!;
    return showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(localizations.move_to_folder),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, '__root__'),
            child: ListTile(
              leading: const Icon(Icons.home),
              title: Text(rootLabel),
            ),
          ),
          for (final (id, name, color) in folders)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, id),
              child: ListTile(
                leading: Icon(Icons.folder, color: color),
                title: Text(name),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _move({
    required bool dictionary,
    required void Function(CardLibrary, String? destination) apply,
    String? movingFolder,
  }) async {
    final localizations = AppLocalizations.of(context)!;
    final store = _library.store;
    final excluded = movingFolder == null
        ? <String>{}
        : dictionary
        ? _library.dictionaryFolderTree(movingFolder)
        : _library.cardFolderTree(movingFolder);
    final folders = dictionary
        ? [
            for (final f in store.getDictionaryFolders())
              (f.id, f.name, f.color),
          ]
        : [for (final f in store.getCardFolders()) (f.id, f.name, f.color)];

    final destination = await _pickDestination(
      dictionary ? localizations.dictionaries : localizations.saved_cards,
      folders.where((f) => !excluded.contains(f.$1)).toList(),
    );
    if (destination == null || !mounted) return;
    _change(
      (library) =>
          apply(library, destination == '__root__' ? null : destination),
    );
  }

  Future<void> _moveCard(CardSave card) => _move(
    dictionary: false,
    apply: (library, to) => library.moveCard(card.id, to),
  );

  Future<void> _moveDictionary(Dictionary item) => _move(
    dictionary: true,
    apply: (library, to) => library.moveDictionary(item.id, to),
  );

  Future<bool> _confirmFolderDeletion(String name, String warning) async {
    final localizations = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(localizations.delete_folder_title(name)),
        content: Text(warning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(localizations.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(localizations.delete),
          ),
        ],
      ),
    );
    return confirmed == true && mounted;
  }

  /// Asks before deleting a card or dictionary, if the user wants to be asked.
  Future<bool> _confirmDeletion(String name) async {
    if (!_library.store.getConfirmDelete()) return true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmDeletionMenu(thingBeingDeleted: name),
    );
    return confirmed == true && mounted;
  }

  Future<void> _saveBundle(String title, String name, String json) =>
      FilePicker.saveFile(
        dialogTitle: title,
        fileName: '$name.json',
        bytes: const Utf8Encoder().convert(json),
      );

  Future<void> _importFolderSource(String source) async {
    final localizations = AppLocalizations.of(context)!;
    try {
      final bundle = CardFolderBundle.fromJson(source);
      _change((library) => library.importCardFolder(bundle, currentFolderId));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(localizations.invalid_folder_export)),
      );
    }
  }

  Future<void> _importDictionaryFolderSource(String source) async {
    final localizations = AppLocalizations.of(context)!;
    try {
      final bundle = DictionaryFolderBundle.fromJson(source);
      _change(
        (library) =>
            library.importDictionaryFolder(bundle, currentDictionaryFolderId),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(localizations.invalid_dictionary_folder_export)),
      );
    }
  }

  Future<void> _importCard() async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;

    PlatformFile? result = await FilePicker.pickFile();

    if (result != null) {
      File file = File(result.path!);
      var contents = await file.readAsBytes();
      try {
        var string = const Utf8Decoder().convert(contents);
        dynamic decodedJson;
        try {
          decodedJson = jsonDecode(string);
        } catch (_) {
          // Non-JSON formats are handled below.
        }
        if (decodedJson is Map &&
            decodedJson['format'] == 'chameleon-ultra-gui-folder') {
          await _importFolderSource(string);
          return;
        }
        var tags = appState.sharedPreferencesProvider.getCards();
        CardSave tag;
        if (string.contains("\"Created\": \"proxmark3\",")) {
          // PM3 JSON
          tag = pm3JsonToCardSave(string);
        } else if (string.contains("Filetype: Flipper NFC device")) {
          // Flipper NFC
          tag = flipperNfcToCardSave(string);
        } else if (string.contains("+Sector: 0")) {
          // Mifare Classic Tool
          tag = mctToCardSave(string);
        } else if (string.contains("Filetype: Flipper RFID key")) {
          // Flipper RFID
          tag = flipperRfidToCardSave(string);
        } else {
          tag = CardSave.fromJson(string);
        }

        tag.name = basename(file.path).contains('.')
            ? basename(file.path).split('.')[0]
            : basename(file.path);
        tag.folderId = currentFolderId;
        tags.add(tag);
        appState.sharedPreferencesProvider.setCards(tags);
        appState.changesMade();
      } catch (_) {
        selectedType = getTagTypeByDumpSize(contents.length);

        if (selectedType == TagType.unknown) {
          return;
        }

        bool hasUid4Support = false;
        Uint8List uid4 = Uint8List(0);
        Uint8List uid7 = Uint8List(0);
        int uid4Sak = 0;
        Uint8List uid4Atqa = Uint8List(0);
        int uid7Sak = 0;
        Uint8List uid7Atqa = Uint8List(0);

        if (isMifareClassic(selectedType)) {
          hasUid4Support = true;
          uid4 = contents.sublist(0, 4);
          uid7 = contents.sublist(0, 7);
          uid4Sak = contents[5];
          uid4Atqa = Uint8List.fromList([contents[7], contents[6]]);
        } else if (isMifareUltralight(selectedType)) {
          uid7Atqa = Uint8List.fromList([0x00, 0x44]);
          uid7 = Uint8List.fromList([
            ...contents.sublist(0, 3),
            ...contents.sublist(4, 8),
          ]);
        }

        final uid4Controller = TextEditingController(
          text: bytesToHexSpace(uid4),
        );
        final sak4Controller = TextEditingController(
          text: bytesToHex(Uint8List.fromList([uid4Sak])),
        );
        final atqa4Controller = TextEditingController(
          text: bytesToHexSpace(uid4Atqa),
        );
        final uid7Controller = TextEditingController(
          text: bytesToHexSpace(uid7),
        );
        final sak7Controller = TextEditingController(
          text: bytesToHex(Uint8List.fromList([uid7Sak])),
        );
        final atqa7Controller = TextEditingController(
          text: bytesToHexSpace(uid7Atqa),
        );
        final nameController = TextEditingController(text: "");

        if (!context.mounted) {
          return;
        }

        await showDialog(
          context: context,
          builder: (BuildContext context) {
            return AlertDialog(
              title: Text(localizations.correct_tag_data),
              content: StatefulBuilder(
                builder: (BuildContext context, StateSetter setState) {
                  return SingleChildScrollView(
                    child: Column(
                      children: [
                        if (hasUid4Support)
                          Column(
                            children: [
                              const SizedBox(height: 20),
                              Text(localizations.uid_len(4)),
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: uid4Controller,
                                inputFormatters: hexFormatter,
                                validator: (value) => validateHex(
                                  value,
                                  localizations,
                                  exactBytes: 4,
                                  fieldName: localizations.uid,
                                ),
                                decoration: InputDecoration(
                                  labelText: localizations.uid,
                                  hintText: localizations.enter_something(
                                    "UID",
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              TextFormField(
                                controller: sak4Controller,
                                inputFormatters: hexFormatter,
                                validator: (value) => validateHex(
                                  value,
                                  localizations,
                                  exactBytes: 1,
                                  fieldName: localizations.sak,
                                ),
                                decoration: InputDecoration(
                                  labelText: localizations.sak,
                                  hintText: localizations.enter_something(
                                    "SAK",
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              TextFormField(
                                controller: atqa4Controller,
                                inputFormatters: hexFormatter,
                                validator: (value) => validateHex(
                                  value,
                                  localizations,
                                  exactBytes: 2,
                                  fieldName: localizations.atqa,
                                ),
                                decoration: InputDecoration(
                                  labelText: localizations.atqa,
                                  hintText: localizations.enter_something(
                                    "ATQA",
                                  ),
                                ),
                              ),
                              const SizedBox(height: 40),
                            ],
                          ),
                        Column(
                          children: [
                            Text(localizations.uid_len(7)),
                            const SizedBox(height: 10),
                            TextFormField(
                              controller: uid7Controller,
                              inputFormatters: hexFormatter,
                              validator: (value) => validateHex(
                                value,
                                localizations,
                                exactBytes: 7,
                                fieldName: localizations.uid,
                              ),
                              decoration: InputDecoration(
                                labelText: localizations.uid,
                                hintText: localizations.enter_something("UID"),
                              ),
                            ),
                            const SizedBox(height: 20),
                            TextFormField(
                              controller: sak7Controller,
                              inputFormatters: hexFormatter,
                              validator: (value) => validateHex(
                                value,
                                localizations,
                                exactBytes: 1,
                                fieldName: localizations.sak,
                              ),
                              decoration: InputDecoration(
                                labelText: localizations.sak,
                                hintText: localizations.enter_something("SAK"),
                              ),
                            ),
                            const SizedBox(height: 20),
                            TextFormField(
                              controller: atqa7Controller,
                              inputFormatters: hexFormatter,
                              validator: (value) => validateHex(
                                value,
                                localizations,
                                exactBytes: 2,
                                fieldName: localizations.atqa,
                              ),
                              decoration: InputDecoration(
                                labelText: localizations.atqa,
                                hintText: localizations.enter_something("ATQA"),
                              ),
                            ),
                            const SizedBox(height: 40),
                          ],
                        ),
                        TextFormField(
                          controller: nameController,
                          validator: (value) =>
                              validateName(value, localizations),
                          decoration: InputDecoration(
                            labelText: localizations.name,
                            hintText: localizations.enter_name_of_card,
                          ),
                        ),
                        DropdownButton<TagType>(
                          value: selectedType,
                          items: getTagTypesByFrequency(TagFrequency.hf)
                              .map<DropdownMenuItem<TagType>>((TagType type) {
                                return DropdownMenuItem<TagType>(
                                  value: type,
                                  child: Text(
                                    chameleonTagToString(type, localizations),
                                  ),
                                );
                              })
                              .toList(),
                          onChanged: (TagType? newValue) {
                            setState(() {
                              selectedType = newValue!;
                            });
                            appState.changesMade();
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
              actions: [
                if (hasUid4Support)
                  ElevatedButton(
                    onPressed: () async {
                      List<Uint8List> blocks = [];
                      int blockSize = isMifareClassic(selectedType) ? 16 : 4;

                      for (var i = 0; i < contents.length; i += blockSize) {
                        if (i + blockSize > contents.length) {
                          break;
                        }
                        blocks.add(contents.sublist(i, i + blockSize));
                      }

                      var tags = appState.sharedPreferencesProvider.getCards();

                      if (sak4Controller.text.length != 2 ||
                          atqa4Controller.text.length != 5) {
                        return showDialog(
                          context: context,
                          barrierDismissible: true,
                          builder: (_) => AlertDialog(
                            title: Text(localizations.error),
                            actions: [
                              ElevatedButton(
                                onPressed: () {
                                  Navigator.pop(context);
                                },
                                child: Text(localizations.ok),
                              ),
                            ],
                            content: Text(localizations.invalid_input),
                          ),
                        );
                      }

                      var tag = CardSave(
                        name: nameController.text,
                        sak: hexToBytes(sak4Controller.text)[0],
                        atqa: hexToBytes(atqa4Controller.text),
                        uid: uid4Controller.text,
                        tag: selectedType,
                        data: blocks,
                      );
                      tag.folderId = currentFolderId;
                      tags.add(tag);
                      appState.sharedPreferencesProvider.setCards(tags);
                      appState.changesMade();
                      Navigator.pop(context);
                    },
                    child: Text(
                      localizations.save_as(localizations.x_byte_uid(4)),
                    ),
                  ),
                ElevatedButton(
                  onPressed: () async {
                    List<Uint8List> blocks = [];
                    int blockSize = isMifareClassic(selectedType) ? 16 : 4;

                    for (var i = 0; i < contents.length; i += blockSize) {
                      blocks.add(contents.sublist(i, i + blockSize));
                    }

                    var tags = appState.sharedPreferencesProvider.getCards();

                    if (sak7Controller.text.length != 2 ||
                        atqa7Controller.text.length != 5) {
                      return showDialog(
                        context: context,
                        barrierDismissible: true,
                        builder: (_) => AlertDialog(
                          title: Text(localizations.error),
                          actions: [
                            ElevatedButton(
                              onPressed: () {
                                Navigator.pop(context);
                              },
                              child: Text(localizations.ok),
                            ),
                          ],
                          content: Text(localizations.invalid_input),
                        ),
                      );
                    }

                    var tag = CardSave(
                      name: nameController.text,
                      sak: hexToBytes(sak7Controller.text)[0],
                      atqa: hexToBytes(atqa7Controller.text),
                      uid: uid7Controller.text,
                      tag: selectedType,
                      data: blocks,
                    );
                    tag.folderId = currentFolderId;
                    tags.add(tag);
                    appState.sharedPreferencesProvider.setCards(tags);
                    appState.changesMade();
                    Navigator.pop(context);
                  },
                  child: Text(
                    localizations.save_as(localizations.x_byte_uid(7)),
                  ),
                ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context); // Close the modal without saving
                  },
                  child: Text(localizations.cancel),
                ),
              ],
            );
          },
        );
      }
    }
  }

  Future<void> _importDictionary() async {
    final appState = context.read<ChameleonGUIState>();

    PlatformFile? result = await FilePicker.pickFile();

    if (result != null) {
      File file = File(result.path!);
      String contents;
      try {
        contents = const Utf8Decoder().convert(await file.readAsBytes());
      } catch (e) {
        return;
      }

      dynamic decodedJson;
      try {
        decodedJson = jsonDecode(contents);
      } catch (_) {
        // Plain dictionary files are handled below.
      }
      if (decodedJson is Map &&
          decodedJson['format'] == 'chameleon-ultra-gui-dictionary-folder') {
        await _importDictionaryFolderSource(contents);
        return;
      }

      var dictionaries = appState.sharedPreferencesProvider.getDictionaries();

      Dictionary dictionary = Dictionary.fromString(
        contents,
        name: result.name.split(".")[0],
      );
      dictionary.folderId = currentDictionaryFolderId;

      if (dictionary.keys.isEmpty) {
        return;
      }

      dictionaries.add(dictionary);

      appState.sharedPreferencesProvider.setDictionaries(dictionaries);
      appState.changesMade();
    }
  }

  Future<void> _editDictionaryFolder([DictionaryFolder? folder]) async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final name = TextEditingController(text: folder?.name ?? '');
    var color = folder?.color ?? Colors.deepOrange;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            folder == null
                ? localizations.create_folder
                : localizations.edit_folder,
          ),
          content: TextField(
            controller: name,
            autofocus: true,
            decoration: InputDecoration(
              labelText: localizations.name,
              prefixIcon: IconButton(
                tooltip: localizations.folder_color,
                icon: Icon(Icons.folder, color: color),
                onPressed: () async {
                  var picked = color;
                  final accepted = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(localizations.folder_color),
                      content: SingleChildScrollView(
                        child: AppColorPicker(
                          pickerColor: picked,
                          onColorChanged: (value) => picked = value,
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: Text(localizations.cancel),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(localizations.ok),
                        ),
                      ],
                    ),
                  );
                  if (accepted == true) {
                    setDialogState(() => color = picked);
                  }
                },
              ),
            ),
            onSubmitted: (_) =>
                Navigator.pop(dialogContext, name.text.trim().isNotEmpty),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(localizations.cancel),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, name.text.trim().isNotEmpty),
              child: Text(
                folder == null ? localizations.create : localizations.save,
              ),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    _library.saveDictionaryFolder(
      folder,
      name: name.text.trim(),
      color: color,
      parentId: currentDictionaryFolderId,
    );
    appState.changesMade();
  }

  Future<void> _createDictionary() async {
    await showDialog(
      context: context,
      builder: (context) => DictionaryEditMenu(
        dictionary: Dictionary(name: '', folderId: currentDictionaryFolderId),
        isNew: true,
      ),
    );
  }

  Future<void> _exportCard(CardSave tag) async {
    final localizations = AppLocalizations.of(context)!;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(localizations.select_save_format),
        actions: [
          for (final (bin, extension) in [(true, ".bin"), (false, ".json")])
            FilledButton.tonal(
              onPressed: () async {
                await saveTag(tag, context, bin);
                if (context.mounted) Navigator.pop(context);
              },
              child: Text(localizations.save_as(extension)),
            ),
        ],
      ),
    );
  }

  List<Widget> _cardTiles(AppLocalizations localizations) {
    final store = _library.store;
    final cards = store.getCards();

    return [
      for (final folder in store.getCardFolders().where(
        (f) => f.parentId == currentFolderId,
      ))
        _LibraryTile(
          icon: Icons.folder,
          color: folder.color,
          title: folder.name,
          subtitle: localizations.folder_card_count(
            cards
                .where(
                  (c) =>
                      _library.cardFolderTree(folder.id).contains(c.folderId),
                )
                .length,
          ),
          onTap: () => setState(() => currentFolderId = folder.id),
          actions: {
            localizations.move_folder: () => _move(
              dictionary: false,
              movingFolder: folder.id,
              apply: (library, to) => library.moveCardFolder(folder.id, to),
            ),
            localizations.edit_folder: () => _editFolder(folder),
            localizations.export_folder: () => _saveBundle(
              localizations.export_folder,
              folder.name,
              _library.exportCardFolder(folder.id).toJson(),
            ),
            localizations.delete_folder: () async {
              if (await _confirmFolderDeletion(
                folder.name,
                localizations.delete_card_folder_confirmation,
              )) {
                _change((library) => library.deleteCardFolder(folder.id));
              }
            },
          },
        ),
      for (final tag in cards.where((c) => c.folderId == currentFolderId))
        _LibraryTile(
          icon: chameleonTagToFrequency(tag.tag) == TagFrequency.hf
              ? Icons.contactless
              : Icons.sensors,
          color: tag.color,
          title: tag.name.isEmpty ? localizations.no_name : tag.name,
          subtitle: chameleonCardToString(tag, localizations),
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => CardViewMenu(tagSave: tag, onMove: _moveCard),
          ),
          actions: {
            localizations.move_card: () => _moveCard(tag),
            localizations.edit_card: () => showDialog<void>(
              context: context,
              builder: (_) => CardEditMenu(tagSave: tag),
            ),
            localizations.export: () => _exportCard(tag),
            localizations.delete: () async {
              if (await _confirmDeletion(tag.name)) {
                _change((library) => library.deleteCard(tag.id));
              }
            },
          },
        ),
    ];
  }

  List<Widget> _dictionaryTiles(AppLocalizations localizations) {
    final store = _library.store;
    final dictionaries = store.getDictionaries();

    return [
      for (final folder in store.getDictionaryFolders().where(
        (f) => f.parentId == currentDictionaryFolderId,
      ))
        _LibraryTile(
          icon: Icons.folder,
          color: folder.color,
          title: folder.name,
          subtitle: localizations.folder_dictionary_count(
            dictionaries
                .where(
                  (d) => _library
                      .dictionaryFolderTree(folder.id)
                      .contains(d.folderId),
                )
                .length,
          ),
          onTap: () => setState(() => currentDictionaryFolderId = folder.id),
          actions: {
            localizations.move_folder: () => _move(
              dictionary: true,
              movingFolder: folder.id,
              apply: (library, to) =>
                  library.moveDictionaryFolder(folder.id, to),
            ),
            localizations.edit_folder: () => _editDictionaryFolder(folder),
            localizations.export_folder: () => _saveBundle(
              localizations.export_dictionary_folder,
              folder.name,
              _library.exportDictionaryFolder(folder.id).toJson(),
            ),
            localizations.delete_folder: () async {
              if (await _confirmFolderDeletion(
                folder.name,
                localizations.delete_dictionary_folder_confirmation,
              )) {
                _change((library) => library.deleteDictionaryFolder(folder.id));
              }
            },
          },
        ),
      for (final dictionary in dictionaries.where(
        (d) => d.folderId == currentDictionaryFolderId,
      ))
        _LibraryTile(
          icon: Icons.key,
          color: dictionary.color,
          title: dictionary.name,
          subtitle: "${localizations.key_count}: ${dictionary.keys.length}",
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => DictionaryViewMenu(
              dictionary: dictionary,
              onMove: _moveDictionary,
            ),
          ),
          actions: {
            localizations.move_dictionary: () => _moveDictionary(dictionary),
            localizations.edit_dictionary: () => showDialog<void>(
              context: context,
              builder: (_) => DictionaryEditMenu(dictionary: dictionary),
            ),
            localizations.export: () => FilePicker.saveFile(
              dialogTitle: '${localizations.output_file}:',
              fileName: '${dictionary.name}.dic',
              bytes: dictionary.toFile(),
            ),
            localizations.delete: () async {
              if (await _confirmDeletion(dictionary.name)) {
                _change((library) => library.deleteDictionary(dictionary.id));
              }
            },
          },
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final store = _library.store;
    final onCards = _tabs.index == 0;

    final folder = onCards
        ? store
              .getCardFolders()
              .where((f) => f.id == currentFolderId)
              .map((f) => (f.name, f.parentId))
              .firstOrNull
        : store
              .getDictionaryFolders()
              .where((f) => f.id == currentDictionaryFolderId)
              .map((f) => (f.name, f.parentId))
              .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(folder?.$1 ?? localizations.saved_cards),
        leading: folder == null
            ? null
            : IconButton(
                tooltip: localizations.parent_folder,
                onPressed: () => setState(() {
                  if (onCards) {
                    currentFolderId = folder.$2;
                  } else {
                    currentDictionaryFolderId = folder.$2;
                  }
                }),
                icon: const Icon(Icons.arrow_back),
              ),
        actions: [
          IconButton(
            tooltip: onCards
                ? localizations.import_card
                : localizations.import_dictionary,
            onPressed: onCards ? _importCard : _importDictionary,
            icon: const Icon(Icons.file_upload_outlined),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: localizations.cards),
            Tab(text: localizations.dictionaries),
          ],
        ),
      ),
      floatingActionButton: MenuAnchor(
        menuChildren: [
          MenuItemButton(
            leadingIcon: Icon(onCards ? Icons.credit_card : Icons.key),
            onPressed: onCards ? _createCard : _createDictionary,
            child: Text(
              onCards ? localizations.card : localizations.dictionary,
            ),
          ),
          MenuItemButton(
            leadingIcon: const Icon(Icons.create_new_folder),
            onPressed: onCards ? _editFolder : _editDictionaryFolder,
            child: Text(localizations.folder),
          ),
        ],
        builder: (context, controller, _) => FloatingActionButton(
          tooltip: localizations.create,
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: const Icon(Icons.add),
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _LibraryList(
            tiles: _cardTiles(localizations),
            emptyText: localizations.no_cards_yet,
          ),
          _LibraryList(
            tiles: _dictionaryTiles(localizations),
            emptyText: localizations.no_dictionaries_yet,
          ),
        ],
      ),
    );
  }

  Future<String?> dictMergeDialog(BuildContext context, Dictionary mergeDict) {
    var appState = context.read<ChameleonGUIState>();
    var dicts = appState.sharedPreferencesProvider.getDictionaries();

    dicts.sort((a, b) => a.name.compareTo(b.name));

    return showSearch<String>(
      context: context,
      delegate: DictMergeDelegate(dicts, mergeDict),
    );
  }
}

class _LibraryList extends StatelessWidget {
  const _LibraryList({required this.tiles, required this.emptyText});

  final List<Widget> tiles;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (tiles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            emptyText,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
      );
    }
    return ListView.builder(
      // Room for the add button under the last entry.
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: tiles.length,
      itemBuilder: (context, index) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: tiles[index],
          ),
        ),
      ),
    );
  }
}

/// A saved card, dictionary or folder, with its actions behind one menu.
class _LibraryTile extends StatelessWidget {
  const _LibraryTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.actions,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Map<String, VoidCallback> actions;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        leading: Icon(icon, color: color, size: 32),
        title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: onTap,
        trailing: PopupMenuButton<VoidCallback>(
          tooltip: AppLocalizations.of(context)!.more_actions,
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            for (final action in actions.entries)
              PopupMenuItem(value: action.value, child: Text(action.key)),
          ],
        ),
      ),
    );
  }
}

class DictMergeDelegate extends SearchDelegate<String> {
  final List<Dictionary> dicts;
  final Dictionary mergeDict;
  List<bool> selectedDicts = [];

  DictMergeDelegate(this.dicts, this.mergeDict) {
    selectedDicts = List.filled(dicts.length, false);
  }

  @override
  List<Widget> buildActions(BuildContext context) {
    var appState = context.read<ChameleonGUIState>();
    return [
      IconButton(
        tooltip: AppLocalizations.of(context)!.clear_search,
        icon: const Icon(Icons.clear),
        onPressed: () {
          query = '';
        },
      ),
      const SizedBox(width: 10),
      IconButton(
        tooltip: AppLocalizations.of(context)!.merge_dictionaries,
        icon: const Icon(Icons.merge),
        onPressed: () {
          List<Dictionary> selectedForMerge = [];
          List<Dictionary> output = dicts;

          // Get selected dicts
          for (var i = 0; i < selectedDicts.length; i++) {
            if (selectedDicts[i]) {
              selectedForMerge.add(dicts[i]);
            }
          }

          // Merge
          for (var dict in selectedForMerge) {
            mergeDict.keys = mergeDict.keys + dict.keys;
          }

          // Deduplicate
          mergeDict.keys = <int, Uint8List>{
            for (var key in mergeDict.keys) Object.hashAll(key): key,
          }.values.toList();

          // Replace
          for (var i = 0; i < output.length; i++) {
            if (output[i].id == mergeDict.id) {
              output[i] = mergeDict;
            }
          }

          appState.sharedPreferencesProvider.setDictionaries(output);

          Navigator.pop(context);
          appState.changesMade();
        },
      ),
    ];
  }

  @override
  Widget buildLeading(BuildContext context) {
    return IconButton(
      tooltip: AppLocalizations.of(context)!.back,
      icon: const Icon(Icons.arrow_back),
      onPressed: () {
        close(context, '');
      },
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    final results = dicts.where(
      (dict) => dict.name.toLowerCase().contains(query.toLowerCase()),
    );
    var localizations = AppLocalizations.of(context)!;

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (BuildContext context, int index) {
        final dict = results.elementAt(index);
        if (dict.id == mergeDict.id) {
          return Container();
        }
        return CheckboxListTile(
          value: selectedDicts[index],
          title: Text(dict.name),
          secondary: Icon(Icons.key, color: dict.color),
          subtitle: Text(
            "${dict.keys.length.toString()} ${localizations.total_keys.toLowerCase()}",
          ),
          onChanged: (value) {},
        );
      },
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    final results = dicts.where(
      (dict) => dict.name.toLowerCase().contains(query.toLowerCase()),
    );
    var localizations = AppLocalizations.of(context)!;

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (BuildContext context, int index) {
        final dict = results.elementAt(index);
        var appState = context.read<ChameleonGUIState>();
        if (dict.id == mergeDict.id) {
          return Container();
        }
        return CheckboxListTile(
          value: selectedDicts[index],
          title: Text(dict.name),
          secondary: Icon(Icons.key, color: dict.color),
          subtitle: Text(
            "${dict.keys.length.toString()} ${localizations.total_keys.toLowerCase()}",
          ),
          onChanged: (value) {
            selectedDicts[index] = value!;
            appState.changesMade();
          },
        );
      },
    );
  }
}
