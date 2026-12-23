import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/services/card_library.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

CardSave _card(String name, String? folderId) => CardSave(
  uid: 'DE AD BE EF 88',
  name: name,
  tag: TagType.em410X,
  folderId: folderId,
);

void main() {
  late SharedPreferencesProvider store;
  late CardLibrary library;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = SharedPreferencesProvider();
    await store.load();
    library = CardLibrary(store);
    store.setCardFolders([
      CardFolder(id: 'work', name: 'Work'),
      CardFolder(id: 'doors', name: 'Doors', parentId: 'work'),
      CardFolder(id: 'home', name: 'Home'),
    ]);
    store.setCards([_card('a', 'doors'), _card('b', 'home'), _card('c', null)]);
  });

  Set<String> cardNames() => store.getCards().map((c) => c.name).toSet();

  test('deleting a folder takes its subfolders and their cards', () {
    library.deleteCardFolder('work');
    expect(store.getCardFolders().map((f) => f.id), ['home']);
    expect(cardNames(), {'b', 'c'});
  });

  test('moves a card and a folder', () {
    library.moveCard(store.getCards().last.id, 'home');
    library.moveCardFolder('doors', null);
    expect(store.getCards().last.folderId, 'home');
    expect(library.cardFolderTree('work'), {'work'});
  });

  test('creates and renames a folder', () {
    library.saveCardFolder(
      null,
      name: 'New',
      color: Colors.blue,
      parentId: 'home',
    );
    final created = store.getCardFolders().last;
    expect(created.parentId, 'home');
    library.saveCardFolder(created, name: 'Renamed', color: Colors.green);
    expect(store.getCardFolders().last.name, 'Renamed');
    expect(store.getCardFolders().last.parentId, 'home');
  });

  test('an imported folder is a separate copy with the same shape', () {
    library.importCardFolder(library.exportCardFolder('work'), 'home');

    final folders = store.getCardFolders();
    expect(folders, hasLength(5));
    final work = folders[3], doors = folders[4];
    expect(work.id, isNot('work'));
    expect(work.parentId, 'home');
    expect(doors.parentId, work.id);
    final copy = store.getCards().last;
    expect(copy.name, 'a');
    expect(copy.folderId, doors.id);
    expect(copy.id, isNot(store.getCards().first.id));
  });
}
