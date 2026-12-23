import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:material_ui/material_ui.dart' show Color;

/// Changes to the saved cards, dictionaries and the folders holding them.
/// A folder id of null means the top level.
class CardLibrary {
  CardLibrary(this.store);

  final SharedPreferencesProvider store;

  /// [rootId] and every folder below it, given each folder's parent.
  static Set<String> treeIds(String rootId, Map<String, String?> parents) {
    final result = <String>{rootId};
    var changed = true;
    while (changed) {
      changed = false;
      for (final entry in parents.entries) {
        if (result.contains(entry.value) && result.add(entry.key)) {
          changed = true;
        }
      }
    }
    return result;
  }

  static String _newId() => CardFolder(name: '').id;

  // Cards

  Set<String> cardFolderTree(String rootId) => treeIds(rootId, {
    for (final f in store.getCardFolders()) f.id: f.parentId,
  });

  /// Renames and recolours [folder], or creates one in [parentId] if null.
  void saveCardFolder(
    CardFolder? folder, {
    required String name,
    required Color color,
    String? parentId,
  }) {
    final folders = store.getCardFolders();
    if (folder == null) {
      folders.add(CardFolder(name: name, color: color, parentId: parentId));
    } else {
      final index = folders.indexWhere((item) => item.id == folder.id);
      if (index >= 0) {
        folders[index].name = name;
        folders[index].color = color;
      }
    }
    store.setCardFolders(folders);
  }

  void moveCard(String id, String? folderId) {
    final cards = store.getCards();
    final index = cards.indexWhere((item) => item.id == id);
    if (index >= 0) cards[index].folderId = folderId;
    store.setCards(cards);
  }

  void moveCardFolder(String id, String? parentId) {
    final folders = store.getCardFolders();
    final index = folders.indexWhere((item) => item.id == id);
    if (index >= 0) folders[index].parentId = parentId;
    store.setCardFolders(folders);
  }

  void deleteCard(String id) =>
      store.setCards(store.getCards().where((c) => c.id != id).toList());

  /// Deletes the folder, its subfolders and every card in them.
  void deleteCardFolder(String id) {
    final ids = cardFolderTree(id);
    final cards = store
        .getCards()
        .where((card) => !ids.contains(card.folderId))
        .toList();
    store.setCardFolders(
      store.getCardFolders().where((f) => !ids.contains(f.id)).toList(),
    );
    store.setCards(cards);
  }

  CardFolderBundle exportCardFolder(String id) {
    final ids = cardFolderTree(id);
    return CardFolderBundle(
      rootFolderId: id,
      folders: store.getCardFolders().where((f) => ids.contains(f.id)).toList(),
      cards: store.getCards().where((c) => ids.contains(c.folderId)).toList(),
    );
  }

  /// Adds a copy of [bundle], under new ids, inside [parentId].
  void importCardFolder(CardFolderBundle bundle, String? parentId) {
    final folders = store.getCardFolders();
    final cards = store.getCards();
    final ids = {for (final f in bundle.folders) f.id: _newId()};
    for (final imported in bundle.folders) {
      folders.add(
        CardFolder(
          id: ids[imported.id],
          name: imported.name,
          color: imported.color,
          parentId: imported.id == bundle.rootFolderId
              ? parentId
              : ids[imported.parentId],
        ),
      );
    }
    for (final imported in bundle.cards) {
      final copy = CardSave.fromJson(imported.toJson());
      copy.id = _newId();
      copy.folderId = ids[imported.folderId];
      cards.add(copy);
    }
    store.setCardFolders(folders);
    store.setCards(cards);
  }

  // Dictionaries

  Set<String> dictionaryFolderTree(String rootId) => treeIds(rootId, {
    for (final f in store.getDictionaryFolders()) f.id: f.parentId,
  });

  void saveDictionaryFolder(
    DictionaryFolder? folder, {
    required String name,
    required Color color,
    String? parentId,
  }) {
    final folders = store.getDictionaryFolders();
    if (folder == null) {
      folders.add(
        DictionaryFolder(name: name, color: color, parentId: parentId),
      );
    } else {
      final index = folders.indexWhere((item) => item.id == folder.id);
      if (index >= 0) {
        folders[index].name = name;
        folders[index].color = color;
      }
    }
    store.setDictionaryFolders(folders);
  }

  void moveDictionary(String id, String? folderId) {
    final dictionaries = store.getDictionaries();
    final index = dictionaries.indexWhere((item) => item.id == id);
    if (index >= 0) dictionaries[index].folderId = folderId;
    store.setDictionaries(dictionaries);
  }

  void moveDictionaryFolder(String id, String? parentId) {
    final folders = store.getDictionaryFolders();
    final index = folders.indexWhere((item) => item.id == id);
    if (index >= 0) folders[index].parentId = parentId;
    store.setDictionaryFolders(folders);
  }

  void deleteDictionary(String id) => store.setDictionaries(
    store.getDictionaries().where((d) => d.id != id).toList(),
  );

  void deleteDictionaryFolder(String id) {
    final ids = dictionaryFolderTree(id);
    store.setDictionaryFolders(
      store.getDictionaryFolders().where((f) => !ids.contains(f.id)).toList(),
    );
    store.setDictionaries(
      store.getDictionaries().where((d) => !ids.contains(d.folderId)).toList(),
    );
  }

  DictionaryFolderBundle exportDictionaryFolder(String id) {
    final ids = dictionaryFolderTree(id);
    return DictionaryFolderBundle(
      rootFolderId: id,
      folders: store
          .getDictionaryFolders()
          .where((f) => ids.contains(f.id))
          .toList(),
      dictionaries: store
          .getDictionaries()
          .where((d) => ids.contains(d.folderId))
          .toList(),
    );
  }

  void importDictionaryFolder(DictionaryFolderBundle bundle, String? parentId) {
    final folders = store.getDictionaryFolders();
    final dictionaries = store.getDictionaries();
    final ids = {for (final f in bundle.folders) f.id: _newId()};
    for (final imported in bundle.folders) {
      folders.add(
        DictionaryFolder(
          id: ids[imported.id],
          name: imported.name,
          color: imported.color,
          parentId: imported.id == bundle.rootFolderId
              ? parentId
              : ids[imported.parentId],
        ),
      );
    }
    for (final imported in bundle.dictionaries) {
      final copy = Dictionary.fromJson(imported.toJson());
      copy.id = _newId();
      copy.folderId = ids[imported.folderId];
      dictionaries.add(copy);
    }
    store.setDictionaryFolders(folders);
    store.setDictionaries(dictionaries);
  }
}
