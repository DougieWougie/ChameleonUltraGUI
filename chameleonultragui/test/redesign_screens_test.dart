// Drives the redesigned screens at phone size against a fake Chameleon.
// Run with --dart-define=SCREENSHOTS=true to also save pictures of them.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chameleonultragui/connector/serial_abstract.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/gui/component/section.dart';
import 'package:chameleonultragui/gui/menu/pages/mfkey32.dart';
import 'package:chameleonultragui/gui/page/slot_editor.dart';
import 'package:chameleonultragui/gui/page/slot_settings.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:chameleonultragui/sync/sync_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mifare_value_block_test.dart' as blocks;
import 'support/slot_write_cases.dart';

const _screenshots = bool.fromEnvironment('SCREENSHOTS');

/// An Ultra with the factory slot layout. Writes are recorded in [trace].
class _Device extends TraceCommunicator {
  int active = 1;
  bool reader = false;
  bool classic = false;

  @override
  Future<FirmwareVersion> getFirmwareVersion() async =>
      FirmwareVersion(legacyProtocol: false, version: 0x0201);
  @override
  Future<String> getGitCommitHash() async => 'v2.1.0';
  @override
  Future<bool> isReaderDeviceMode() async => reader;
  @override
  Future<void> setReaderDeviceMode(bool readerMode) async {
    await super.setReaderDeviceMode(readerMode);
    reader = readerMode;
  }

  @override
  Future<int> getActiveSlot() async => active;
  @override
  Future<void> activateSlot(int slot) async {
    await super.activateSlot(slot);
    active = slot;
  }

  @override
  Future<List<SlotTypes>> getSlotTagTypes() async => [
    SlotTypes(hf: TagType.mifare1K, lf: TagType.em410X),
    SlotTypes(hf: TagType.ultralight),
    SlotTypes(lf: TagType.em410X),
    for (var i = 3; i < 8; i++) SlotTypes(),
  ];
  @override
  Future<List<EnabledSlotInfo>> getEnabledSlots() async => [
    EnabledSlotInfo(hf: true, lf: true),
    EnabledSlotInfo(hf: true),
    EnabledSlotInfo(),
    for (var i = 3; i < 8; i++) EnabledSlotInfo(),
  ];
  @override
  Future<List<SlotNames>> getSlotTagNames() async => [
    SlotNames(hf: 'Office door', lf: 'Gym fob'),
    SlotNames(hf: 'Bus pass'),
    SlotNames(lf: 'Garage'),
    for (var i = 3; i < 8; i++) SlotNames(),
  ];
  @override
  Future<EM410XCard?> readEM410X() async =>
      EM410XCard.fromUID('DE AD BE EF 42');
  @override
  Future<Uint8List> getEM410XEmulatorID() async =>
      Uint8List.fromList([0xDE, 0xAD, 0xBE, 0xEF, 0x42]);
  @override
  Future<CardData> mf1GetAntiCollData() async => CardData(
    uid: Uint8List.fromList([0x04, 0xA1, 0xB2, 0xC3]),
    atqa: Uint8List.fromList([0x04, 0x00]),
    sak: 0x08,
    ats: Uint8List(0),
  );
  @override
  Future<EmulatorSettings> getMf1EmulatorSettings() async => EmulatorSettings(
    isDetectionEnabled: true,
    isGen1a: false,
    isGen2: false,
    isAntiColl: false,
    writeMode: MifareWriteMode.normal,
  );
  @override
  Future<Mf1PrngType> getMf1PrngType() async => Mf1PrngType.weak;
  @override
  Future<int> getMf1DetectionCount() async => 4;
  @override
  Future<CardData?> scan14443aTag() async => CardData(
    uid: Uint8List.fromList([0x04, 0x11, 0x22, 0x33]),
    atqa: Uint8List.fromList([0x04, 0x00]),
    sak: classic ? 8 : 0x20,
    ats: Uint8List(0),
  );
  @override
  Future<bool> detectMf1Support() async => classic;
  // A card that answers none of the Ultralight probes.
  @override
  Future<Uint8List> send14ARaw(
    Uint8List data, {
    int respTimeoutMs = 100,
    int? bitLen,
    bool activateRfField = true,
    bool waitResponse = true,
    bool appendCrc = true,
    bool autoSelect = true,
    bool keepRfField = false,
    bool checkResponseCrc = true,
  }) async => Uint8List(0);

  @override
  Future<DeviceSettings> getDeviceSettings() async => DeviceSettings(
    animation: AnimationSetting.full,
    aPress: ButtonConfig.cycleForward,
    bPress: ButtonConfig.cycleBackward,
    aLongPress: ButtonConfig.cloneUID,
    bLongPress: ButtonConfig.chargeStatus,
    pairingEnabled: false,
    key: '123456',
  )..wakeTimeSeconds = 8;

  @override
  Future<BatteryCharge> getBatteryCharge() async =>
      BatteryCharge(voltage: 3988, percent: 72);
  @override
  Future<List<int>> getDeviceCapabilities() async => [
    ChameleonCommand.mf0UlcAuth.value,
  ];
}

/// Stands in for the system save dialog. A null [path] means it was dismissed.
class _Picker extends FilePickerPlatform {
  String? path;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => path == null ? null : Uri.file(path!);
}

Future<void> _loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(
        File('$dir/$file').readAsBytes().then(ByteData.sublistView),
      );
    }
    await loader.load();
  }

  await load('Roboto', [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
  ]);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
  await (FontLoader('RobotoMono')..addFont(
        File('assets/fonts/RobotoMono-Regular.ttf')
            .readAsBytes()
            .then(ByteData.sublistView),
      ))
      .load();
}

void main() {
  final boundary = GlobalKey();
  late _Device device;

  Future<void> start(WidgetTester t, {bool dark = false}) async {
    SharedPreferences.setMockInitialValues({
      'emulate_device': true,
      'app_theme': dark ? 2 : 1,
    });
    final prefs = SharedPreferencesProvider();
    await prefs.load();
    prefs.setCards([
      CardSave(uid: 'DE AD BE EF 88', name: 'Spare fob', tag: TagType.em410X),
    ]);
    t.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.app_links/messages'),
      (_) async => null,
    );
    m.setMockStreamHandler(
      const EventChannel('com.llfbandit.app_links/events'),
      MockStreamHandler.inline(onListen: (_, __) {}),
    );

    m.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );

    await t.runAsync(_loadFonts);
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ChameleonGUI(prefs, SyncService(prefs.preferences)),
      ),
    );
    await t.pump(const Duration(milliseconds: 600));

    device = _Device();
    final state = Provider.of<ChameleonGUIState>(
      t.element(find.byType(MainPage)),
      listen: false,
    );
    state.connector!
      ..connected = true
      ..device = ChameleonDevice.ultra
      ..connectionType = ConnectionType.usb
      ..portName = 'USB';
    state.communicator = device;
    state.changesMade();
    await t.pumpAndSettle();
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (!_screenshots) return;
    await t.runAsync(() async {
      for (final element in find.byType(Image).evaluate()) {
        await precacheImage((element.widget as Image).image, element);
      }
    });
    // Tests draw shadows as black outlines unless told otherwise.
    void repaint(Element element) {
      element.renderObject?.markNeedsPaint();
      element.visitChildren(repaint);
    }

    debugDisableShadows = false;
    repaint(t.element(find.byKey(boundary)));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 2.625);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/screenshots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  }

  Finder tab(String label) => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );

  testWidgets('device page shows status and changes slot and mode', (t) async {
    await start(t);
    expect(find.text('72%'), findsOneWidget);
    expect(find.text('Slot 2'), findsOneWidget);
    await shot(t, 'device');

    await t.tap(find.byTooltip('Next slot'));
    await t.pumpAndSettle();
    expect(device.active, 2);
    expect(find.text('Slot 3'), findsOneWidget);

    await t.tap(find.text('Reader'));
    await t.pumpAndSettle();
    expect(device.reader, isTrue);
  });

  testWidgets('a saved card is loaded only after confirming', (t) async {
    await start(t);
    await t.tap(tab('Slots'));
    await t.pumpAndSettle();
    expect(find.text('Active'), findsOneWidget);
    await shot(t, 'slots');

    Future<void> choose() async {
      // Slot 1 already holds an LF card.
      await t.tap(find.text('Load card').first);
      await t.pumpAndSettle();
      await t.tap(find.text('Spare fob'));
      await t.pumpAndSettle();
    }

    await choose();
    expect(
      find.text('Gym fob in slot 1 will be overwritten by Spare fob.'),
      findsOneWidget,
    );
    await shot(t, 'confirm');
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(device.trace, isEmpty);

    await choose();
    await t.tap(find.text('Replace'));
    await t.pumpAndSettle();
    expect(
      device.trace,
      containsAll(['setEM410XemulatorID:deadbeef88', 'saveSlotNicks:']),
    );
  });

  testWidgets('slot page: looking changes nothing, actions are spelled out', (
    t,
  ) async {
    await start(t);
    await t.tap(tab('Slots'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Slot Settings').first);
    await t.pumpAndSettle();
    expect(find.text('Slot 1'), findsOneWidget);
    expect(find.text('Office door'), findsOneWidget);
    expect(find.text('Mifare Classic 1K'), findsOneWidget);
    expect(find.text('Use this slot'), findsOneWidget);
    expect(device.trace, isEmpty);
    expect(device.active, 1);
    await shot(t, 'slot');

    Future<void> tapLast(String label) async {
      // A lingering "Card saved" message would cover the bottom rows.
      ScaffoldMessenger.of(t.element(find.byType(SlotSettingsPage)))
          .removeCurrentSnackBar();
      await t.ensureVisible(find.text(label).last);
      await t.pumpAndSettle();
      await t.tap(find.text(label).last);
      await t.pumpAndSettle();
    }

    // Copying the 125 kHz card selects the slot only while it is read.
    await tapLast('Save a copy to my cards');
    await shot(t, 'slot-copy');
    await t.tap(find.text('Save as a new card'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'Gym copy');
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    await t.pumpAndSettle();
    expect(device.active, 1);
    final state = Provider.of<ChameleonGUIState>(
      t.element(find.byType(MainPage)),
      listen: false,
    );
    final copy = state.sharedPreferencesProvider.getCards().singleWhere(
      (card) => card.name == 'Gym copy',
    );
    expect(copy.uid, 'DE AD BE EF 42');
    expect(copy.tag, TagType.em410X);

    // Replacing also puts the active slot back.
    await tapLast('Replace with a saved card');
    await t.tap(find.text('Spare fob'));
    await t.pumpAndSettle();
    await t.tap(find.text('Replace'));
    await t.pumpAndSettle();
    expect(device.trace, contains('setEM410XemulatorID:deadbeef88'));
    expect(device.active, 1);

    // The editor works on this slot, then the old one is selected again.
    await tapLast('Name and card details');
    expect(find.byType(SlotEditorPage), findsOneWidget);
    expect(device.active, 0);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(device.active, 1);

    device.trace.clear();
    await tapLast('Remove from slot');
    expect(find.text('Gym fob will be removed from slot 1.'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(device.trace, isEmpty);
    await tapLast('Remove from slot');
    await t.tap(find.widgetWithText(FilledButton, 'Remove'));
    await t.pumpAndSettle();
    expect(device.trace.first, startsWith('deleteSlotInfo:00'));
    expect(t.takeException(), isNull);
  });

  testWidgets('slot editor changes nothing until Save', (t) async {
    await start(t);
    await t.tap(tab('Slots'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Slot Settings').first);
    await t.pumpAndSettle();

    Future<void> open() async {
      await t.tap(find.text('Name and card details').first);
      await t.pumpAndSettle();
    }

    Future<void> choose(String label) async {
      await t.ensureVisible(find.text(label));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }

    Iterable<String> sent() => device.trace
        .map((line) => line.split(':').first)
        .where((command) => command != 'setActiveSlot');

    await open();
    expect(find.text('Card identity'), findsOneWidget);
    await shot(t, 'editor');
    device.trace.clear();
    await choose('Refuse it');
    await shot(t, 'editor-behaviour');
    await choose('Let readers change block 0');
    await t.ensureVisible(find.text('Recover missing keys'));
    await t.pumpAndSettle();
    await shot(t, 'editor-reader');
    expect(sent(), isEmpty);

    // Leaving asks first, and discarding sends nothing.
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await t.tap(find.text('Discard'));
    await t.pumpAndSettle();
    expect(find.byType(SlotEditorPage), findsNothing);
    expect(device.active, 1);
    expect(sent(), isEmpty);

    // Key recovery reads the active slot, so it must still be this one.
    await open();
    await t.ensureVisible(find.text('Recover missing keys'));
    await t.pumpAndSettle();
    await t.tap(find.text('Recover missing keys'));
    await t.pumpAndSettle();
    expect(find.byType(Mfkey32Menu), findsOneWidget);
    expect(device.active, 0);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(device.active, 0);

    device.trace.clear();
    await choose('Refuse it');
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    await t.pumpAndSettle();
    expect(find.byType(SlotEditorPage), findsNothing);
    expect(device.active, 1);
    final commands = sent().toList();
    expect(
      commands,
      containsAllInOrder([
        'mf1SetAntiCollision',
        'mf1SetWriteMode',
        'saveSlotNicks',
      ]),
    );
    expect(commands, isNot(contains('mf1SetGen2Mode')));
    expect(t.takeException(), isNull);
  });

  testWidgets('More reaches the other pages and Back returns', (t) async {
    await start(t);
    await t.tap(tab('More'));
    await t.pumpAndSettle();
    await shot(t, 'more');
    await t.tap(find.text('Tools'));
    await t.pumpAndSettle();
    await shot(t, 'tools');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Plugins'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('72%'), findsOneWidget);
  });

  testWidgets('a fuller card library, for the documentation', (t) async {
    await start(t);
    final state = Provider.of<ChameleonGUIState>(
      t.element(find.byType(MainPage)),
      listen: false,
    );
    state.sharedPreferencesProvider.setCards([
      for (final (name, uid, tag) in [
        ('Office door', '04 A1 B2 C3', TagType.mifare1K),
        ('Gym fob', 'DE AD BE EF 42', TagType.em410X),
        ('Bus pass', '04 11 22 33 44 55 66', TagType.ultralight),
        ('Garage', 'DE AD BE EF 17', TagType.em410X),
        ('Spare fob', 'DE AD BE EF 88', TagType.em410X),
      ])
        CardSave(uid: uid, name: name, tag: tag),
    ]);
    state.changesMade();
    await t.tap(tab('Cards'));
    await t.pumpAndSettle();
    expect(find.text('Bus pass'), findsOneWidget);
    await shot(t, 'library');
  });

  testWidgets('dark theme', (t) async {
    await start(t, dark: true);
    await shot(t, 'device-dark');
  });

  testWidgets('a card is read and saved under a name', (t) async {
    await start(t);
    await t.tap(tab('Read'));
    await t.pumpAndSettle();
    await shot(t, 'read-empty');

    await t.tap(find.widgetWithText(FilledButton, 'Read').first);
    await t.pumpAndSettle();
    expect(find.text('UID: 04 11 22 33'), findsOneWidget);
    await t.tap(find.text('Details'));
    await t.pumpAndSettle();
    expect(find.text('SAK: 20'), findsOneWidget);
    await shot(t, 'read-hf');

    await t.tap(find.text('125 kHz'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Read').first);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Shed');
    await t.tap(find.widgetWithText(FilledButton, 'Save').last);
    await t.pumpAndSettle();
    final state = Provider.of<ChameleonGUIState>(
      t.element(find.byType(MainPage)),
      listen: false,
    );
    expect(
      state.sharedPreferencesProvider.getCards().map((c) => c.name),
      contains('Shed'),
    );
  });

  for (final (type, action, name) in [
    ('Mifare Classic', 'Find keys', 'read-classic'),
    ('Ultralight', 'Read with key', 'read-ultralight'),
  ]) {
    testWidgets('$type actions are grouped in a Keys card', (t) async {
      await start(t);
      device.classic = type == 'Mifare Classic';
      await t.tap(tab('Read'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Read').first);
      await t.pumpAndSettle();
      if (!device.classic) {
        await t.tap(find.byTooltip('Override card type'));
        await t.pumpAndSettle();
        final option = find.widgetWithText(SimpleDialogOption, type);
        await t.ensureVisible(option);
        await t.tap(option);
        await t.pumpAndSettle();
      }

      final button = find.widgetWithText(FilledButton, action);
      final card = find.ancestor(of: button, matching: find.byType(Section));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('Keys')),
        findsOneWidget,
      );
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await shot(t, name);
    });
  }

  testWidgets('saved cards: rows, actions menu and deletion', (t) async {
    await start(t);
    await t.tap(tab('Cards'));
    await t.pumpAndSettle();
    expect(find.text('Spare fob'), findsOneWidget);
    await shot(t, 'cards');
    await t.tap(find.byTooltip('More actions'));
    await t.pumpAndSettle();
    await shot(t, 'card-menu');
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(find.text('Spare fob'), findsWidgets); // asks first
    await t.tap(find.widgetWithText(TextButton, 'Delete'));
    await t.pumpAndSettle();
    expect(find.text('Spare fob'), findsNothing);

    await t.tap(find.text('Key lists'));
    await t.pumpAndSettle();
    await shot(t, 'dictionaries');
  });

  testWidgets('write: choose a saved card and move on', (t) async {
    await start(t);
    await t.tap(tab('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Write Card'));
    await t.pumpAndSettle();
    await shot(t, 'write');
    await t.tap(find.text('Select saved card'));
    await t.pumpAndSettle();
    await t.tap(find.text('Spare fob'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Next'));
    await t.pumpAndSettle();
    await shot(t, 'write-step2');
  });

  testWidgets('tools are grouped and open their tool', (t) async {
    await start(t);
    await t.tap(tab('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tools'));
    await t.pumpAndSettle();
    expect(find.text('Cards and keys'), findsOneWidget);
    await shot(t, 'tools');
    await t.tap(find.text('Advanced'));
    await t.pumpAndSettle();
    await shot(t, 'tools-advanced');
  });

  testWidgets('settings are grouped and still change preferences', (t) async {
    await start(t);
    final preferences = Provider.of<ChameleonGUIState>(
      t.element(find.byType(MainPage)),
      listen: false,
    ).sharedPreferencesProvider;
    await t.tap(tab('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Settings'));
    await t.pumpAndSettle();
    await shot(t, 'settings');

    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    expect(preferences.getTheme(), ThemeMode.dark);
    await shot(t, 'settings-dark');
    await t.tap(find.byTooltip('Green'));
    await t.pumpAndSettle();
    expect(preferences.getThemeColorIndex(), 3);

    Future<void> show(Finder finder) async {
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
    }

    await show(find.text('Confirm deletions'));
    await t.tap(find.text('Confirm deletions'));
    await t.pumpAndSettle();
    expect(preferences.getConfirmDelete(), isFalse);

    await show(find.text('Language'));
    await t.tap(find.text('Language'));
    await t.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsOneWidget);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();

    await show(find.text('Export settings'));
    await shot(t, 'settings-data');
    await t.tap(find.text('Export settings'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    await show(find.text('Debug mode'));
    await shot(t, 'settings-end');
    await t.tap(find.text('Debug mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(preferences.isDebugMode(), isFalse);
  });

  testWidgets('device settings open from the cogwheel', (t) async {
    await start(t);
    await t.ensureVisible(find.text('Device settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('Device settings'));
    await t.pumpAndSettle();
    await shot(t, 'device-settings');
    await t.ensureVisible(find.text('Factory reset'));
    await t.pumpAndSettle();
    await shot(t, 'device-settings-end');
    expect(t.takeException(), isNull);
  });

  testWidgets('card balances: explains itself, then lists values', (t) async {
    await start(t);
    await t.tap(tab('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tools'));
    await t.pumpAndSettle();
    final state = Provider.of<ChameleonGUIState>(
      t.element(find.byType(MainPage)),
      listen: false,
    );
    state.communicator = blocks.ValueBlockCommunicator();
    await t.tap(find.text('Card balances'));
    await t.pumpAndSettle();
    await shot(t, 'balances-start');
    await t.tap(find.text('Scan card'));
    await t.pumpAndSettle();
    await shot(t, 'balances-keys');
    await t.tap(find.text('Find keys'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('value-row-4')), findsOneWidget);
    await shot(t, 'balances-values');
    await t.ensureVisible(find.text('All blocks'));
    await t.pumpAndSettle();
    await t.tap(find.text('All blocks'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Sector 2'));
    await t.pumpAndSettle();
    await shot(t, 'balances-blocks');
    expect(t.takeException(), isNull);
  });

  testWidgets('settings export confirms success and stays put on cancel', (
    t,
  ) async {
    await start(t);
    final picker = _Picker();
    final original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);

    await t.tap(tab('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Settings'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Export settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('Export settings'));
    await t.pumpAndSettle();

    await t.tap(find.text('JSON File'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Settings exported'), findsNothing);

    picker.path = '/saved.json';
    await t.tap(find.text('JSON File'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Settings exported'), findsOneWidget);
  });
}
