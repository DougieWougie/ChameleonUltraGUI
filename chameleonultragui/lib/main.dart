import 'dart:async';
import 'dart:io';

import 'package:chameleonultragui/bridge/chameleon.dart';
import 'package:chameleonultragui/connector/serial_abstract.dart';
import 'package:chameleonultragui/connector/serial_android.dart';
import 'package:chameleonultragui/connector/serial_ble.dart';
import 'package:chameleonultragui/connector/serial_emulator.dart';
import 'package:chameleonultragui/connector/serial_macos.dart';
import 'package:chameleonultragui/gui/page/tools.dart';
import 'package:chameleonultragui/gui/page/plugins.dart';
import 'package:chameleonultragui/helpers/font.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/gui/page/more.dart';
import 'package:chameleonultragui/services/device_controller.dart';
import 'package:chameleonultragui/theme/app_theme.dart';
import 'package:chameleonultragui/theme/localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:app_links/app_links.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'connector/serial_native.dart';

// Page imports
import 'package:chameleonultragui/gui/page/home.dart';
import 'package:chameleonultragui/gui/page/saved_cards.dart';
import 'package:chameleonultragui/gui/page/settings.dart';
import 'package:chameleonultragui/gui/page/connect.dart';
import 'package:chameleonultragui/gui/page/debug.dart';
import 'package:chameleonultragui/gui/page/slot_manager.dart';
import 'package:chameleonultragui/gui/page/flashing.dart';
import 'package:chameleonultragui/gui/page/read_card.dart';
import 'package:chameleonultragui/gui/page/write_card.dart';
import 'package:chameleonultragui/gui/page/pending_connection.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

// Shared Preferences Provider
import 'package:chameleonultragui/sharedprefsprovider.dart';

// Logger
import 'package:logger/logger.dart';

import 'package:chameleonultragui/plugins/store.dart';
import 'package:chameleonultragui/sync/sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sharedPreferencesProvider = SharedPreferencesProvider();
  await sharedPreferencesProvider.load();
  final sync = SyncService(sharedPreferencesProvider.preferences);
  sharedPreferencesProvider.onLocalChange = sync.localChanged;
  sync.start();
  runApp(ChameleonGUI(sharedPreferencesProvider, sync));
}

class ChameleonGUI extends StatelessWidget {
  // Root Widget
  final SharedPreferencesProvider _sharedPreferencesProvider;
  final SyncService _sync;
  const ChameleonGUI(this._sharedPreferencesProvider, this._sync, {super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _sharedPreferencesProvider),
        ChangeNotifierProvider.value(value: _sync),
        ChangeNotifierProvider(
          create: (context) => ChameleonGUIState(_sharedPreferencesProvider)
            // Remote data changed settings, cards, ...: rebuild everything.
            ..watchSync(_sync),
        ),
      ],
      child: MainPage(sharedPreferencesProvider: _sharedPreferencesProvider),
    );
  }
}

class ChameleonGUIState extends ChangeNotifier {
  final SharedPreferencesProvider sharedPreferencesProvider;
  ChameleonGUIState(this.sharedPreferencesProvider);

  SharedPreferencesProvider? _sharedPreferencesProvider;
  Logger? log; // Logger

  // Android uses AndroidSerial, iOS can only use BLESerial
  // The rest (desktops?) can use NativeSerial
  AbstractSerial? connector;
  ChameleonCommunicator? communicator;

  DeviceController? _device;

  /// State of the connected device. Only use while connected.
  DeviceController get device {
    if (_device?.device != communicator) {
      _device = DeviceController(communicator!, connector!.device);
    }
    return _device!;
  }

  bool devMode = false;
  double? progress; // DFU
  bool writeInProgress = false; // Card write running on the write page

  // Flashing easter egg
  bool easterEgg = false;
  dynamic _suppressedAutoReconnectPort;

  GlobalKey navigationRailKey = GlobalKey();
  Size? navigationRailSize;

  void changesMade() {
    notifyListeners();
  }

  void watchSync(SyncService sync) {
    sync.onRemoteChange = (collections) {
      if (collections.contains('plugins')) PluginStore.remoteChanges.value++;
      changesMade();
    };
  }

  void onConnectorStateChanged() {
    if (connector == null || !connector!.connected) {
      communicator = null;
      progress = null;
    }
    notifyListeners();
  }

  bool isAutoReconnectSuppressed(dynamic devicePort) {
    return _suppressedAutoReconnectPort == devicePort;
  }

  void clearAutoReconnectSuppression([dynamic devicePort]) {
    if (devicePort == null || _suppressedAutoReconnectPort == devicePort) {
      _suppressedAutoReconnectPort = null;
    }
  }

  void syncAutoReconnectSuppression(Iterable<dynamic> visiblePorts) {
    if (_suppressedAutoReconnectPort == null) {
      return;
    }

    for (final port in visiblePorts) {
      if (port == _suppressedAutoReconnectPort) {
        return;
      }
    }

    _suppressedAutoReconnectPort = null;
  }

  Future<void> disconnect({bool manual = false}) async {
    final suppressedPort = manual ? connector?.activeDevicePort : null;
    await connector?.performDisconnect();
    if (manual && suppressedPort != null) {
      _suppressedAutoReconnectPort = suppressedPort;
    }
    communicator = null;
    progress = null;
    notifyListeners();
  }

  void setProgressBar(dynamic value) {
    progress = value;
    notifyListeners();
  }
}

class MainPage extends StatefulWidget {
  const MainPage({super.key, required this.sharedPreferencesProvider});

  final SharedPreferencesProvider sharedPreferencesProvider;

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  var selectedIndex = 0;

  // Both URL schemes share the same host-to-page mapping.
  static const _deepLinkSchemes = {'chameleonultra', 'cugui'};

  final AppLinks _appLinks = AppLinks();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<Uri>? _linkSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => updateNavigationRailWidth(context),
    );
    // uriLinkStream also replays the link that launched the app (cold start),
    // so getInitialLink() is not needed and would deliver that link twice.
    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleDeepLink,
      onError: _onDeepLinkError,
    );
  }

  void _onDeepLinkError(Object error, StackTrace stackTrace) {
    final log = mounted
        ? Provider.of<ChameleonGUIState>(context, listen: false).log
        : null;
    if (log != null) {
      log.e('Deep link error', error: error, stackTrace: stackTrace);
    } else {
      debugPrint('Deep link error: $error');
    }
  }

  void _handleDeepLink(Uri uri) {
    if (!mounted || !_deepLinkSchemes.contains(uri.scheme)) {
      return;
    }
    // chameleonultra://<action>[?param=value] or cugui://<action>[?param=value]
    final target = switch (uri.host.toLowerCase()) {
      'home' || 'connect' => 0,
      'slots' || 'slot-manager' => 1,
      'cards' || 'saved-cards' => 2,
      'read' => 3,
      'write' => 4,
      'tools' => 5,
      'plugins' => 6,
      'settings' => 7,
      _ => -1,
    };
    if (target < 0) {
      return;
    }
    // A sub-page or dialog is open on top of the main page, or the page is
    // writing a card: switching pages would dispose it, so ignore the link.
    final appState = Provider.of<ChameleonGUIState>(context, listen: false);
    if (appState.writeInProgress ||
        (_navigatorKey.currentState?.canPop() ?? false)) {
      final log = appState.log;
      if (log != null) {
        log.i('Deep link ignored, a write, sub-page or dialog is active: $uri');
      } else {
        debugPrint(
          'Deep link ignored, a write, sub-page or dialog is active: $uri',
        );
      }
      return;
    }
    // Pages 1, 3 and 4 need a connected device; build() already falls back
    // to the connect page when the device is offline.
    if (selectedIndex != target) {
      setState(() {
        selectedIndex = target;
      });
    }
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    super.dispose();
  }

  @override
  void reassemble() async {
    // Disconnect on reload
    var appState = Provider.of<ChameleonGUIState>(context, listen: false);
    await appState.disconnect();

    super.reassemble();
  }

  AbstractSerial getConnector(ChameleonGUIState appState) {
    if (appState._sharedPreferencesProvider!.isEmulatedChameleon()) {
      return EmulatorSerial(log: appState.log!);
    }

    if (Platform.isMacOS) {
      return MacOSSerial(log: appState.log!);
    }

    if (Platform.isAndroid) {
      return AndroidSerial(log: appState.log!);
    }

    if (Platform.isIOS) {
      return BLESerial(log: appState.log!);
    }

    return NativeSerial(log: appState.log!);
  }

  Logger getLogger(ChameleonGUIState appState) {
    if (appState._sharedPreferencesProvider!.isDebugLogging() &&
        appState._sharedPreferencesProvider!.isDebugMode()) {
      return Logger(
        output: SharedPreferencesLogger(appState._sharedPreferencesProvider!),
        printer: PrettyPrinter(noBoxingByDefault: true),
        filter: ChameleonLogFilter(),
      );
    } else {
      return Logger();
    }
  }

  @override
  Widget build(BuildContext context) {
    var appState = context.watch<ChameleonGUIState>();
    appState._sharedPreferencesProvider = widget.sharedPreferencesProvider;
    appState.log ??= getLogger(appState);
    appState.connector ??= getConnector(appState);
    appState.connector!.connectionStateCallback =
        appState.onConnectorStateChanged;

    if (appState.sharedPreferencesProvider.getSideBarAutoExpansion()) {
      double width = MediaQuery.of(context).size.width;
      if (width >= 600) {
        appState.sharedPreferencesProvider.setSideBarExpanded(true);
      } else {
        appState.sharedPreferencesProvider.setSideBarExpanded(false);
      }
    }

    appState.devMode = appState.sharedPreferencesProvider.isDebugMode();

    Widget page; // Set Page
    if (!appState.connector!.connected &&
        selectedIndex != 0 &&
        selectedIndex != 2 &&
        selectedIndex != 5 &&
        selectedIndex != 6 &&
        selectedIndex != 7 &&
        selectedIndex != 8 &&
        selectedIndex != morePage) {
      // Offline pages remain available without a device.
      selectedIndex = 0;
    }
    if (appState.connector!.connected && appState.connector!.isDFU) {
      // The rail is hidden in DFU mode and the wakelock is tied to the
      // flashing page, so always show it while flashing firmware.
      selectedIndex = 0;
    }

    final localizations = lookupAppLocalizations(_resolveLocale());

    // Every destination, in the order of its page index.
    final destinations = [
      _Destination(
        0,
        Icons.memory_outlined,
        Icons.memory,
        localizations.nav_device,
      ),
      _Destination(
        1,
        Icons.widgets_outlined,
        Icons.widgets,
        localizations.slot_manager,
        enabled: appState.connector!.connected,
      ),
      _Destination(2, Icons.style_outlined, Icons.style, localizations.cards),
      _Destination(
        3,
        Icons.sensors,
        Icons.sensors,
        localizations.read,
        enabled: appState.connector!.connected,
      ),
      _Destination(
        4,
        Icons.nfc,
        Icons.nfc,
        localizations.write_card,
        enabled: appState.connector!.connected,
      ),
      _Destination(
        5,
        Icons.handyman_outlined,
        Icons.handyman,
        localizations.tools,
      ),
      _Destination(
        6,
        Icons.extension_outlined,
        Icons.extension,
        localizations.plugins,
      ),
      _Destination(
        7,
        Icons.settings_outlined,
        Icons.settings,
        localizations.settings,
      ),
      if (appState.devMode)
        _Destination(
          8,
          Icons.bug_report_outlined,
          Icons.bug_report,
          localizations.debug,
        ),
    ];

    switch (selectedIndex) {
      // Sidebar Navigation
      case 0:
        if (appState.connector!.pendingConnection) {
          page = const PendingConnectionPage();
        } else {
          if (appState.connector!.connected) {
            if (appState.connector!.isDFU) {
              page = const FlashingPage();
            } else {
              page = const HomePage();
            }
          } else {
            page = const ConnectPage();
          }
        }
        break;
      case 1:
        page = const SlotManagerPage();
        break;
      case 2:
        page = const SavedCardsPage();
        break;
      case 3:
        page = const ReadCardPage();
        break;
      case 4:
        page = const WriteCardPage();
        break;
      case 5:
        page = const ToolsPage();
        break;
      case 6:
        page = const PluginsPage();
        break;
      case 7:
        page = const SettingsMainPage();
        break;
      case 8:
        page = const DebugPage();
        break;
      case morePage:
        page = MorePage(
          entries: [
            for (final destination in destinations.skip(_barItems))
              MoreEntry(
                destination.index,
                destination.icon,
                destination.label,
                enabled: destination.enabled,
              ),
          ],
          onSelected: _select,
        );
        break;
      default:
        throw UnimplementedError('no widget for $selectedIndex');
    }

    try {
      WakelockPlus.toggle(enable: page is FlashingPage);
    } catch (_) {}

    final seed = widget.sharedPreferencesProvider.getThemeColor();

    return MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'Chameleon Ultra GUI', // App Name
      locale: widget.sharedPreferencesProvider.getLocale(),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildAppTheme(
        seed,
        Brightness.light,
      ).useCustomSystemFont(Brightness.light),
      darkTheme: buildAppTheme(
        seed,
        Brightness.dark,
      ).useCustomSystemFont(Brightness.dark),
      themeMode: widget.sharedPreferencesProvider.getTheme(), // Dark Theme
      // Packages still built on the Material library inside Flutter need
      // the theme passed on to them.
      // ignore: deprecated_member_use
      builder: (context, child) => MaterialUiCompatibilityBridge(child: child!),
      home: LayoutBuilder(
        // Build Page
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 600;
          final showNavigation =
              !appState.connector!.isDFU || !appState.connector!.connected;

          return PopScope(
            // Back walks up to the Device page before leaving the app.
            canPop: selectedIndex == 0,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              final underMore =
                  compact &&
                  selectedIndex >= _barItems &&
                  selectedIndex != morePage;
              _select(underMore ? morePage : 0);
            },
            child: Scaffold(
              body: compact || !showNavigation
                  ? page
                  : Row(
                      children: [
                        SafeArea(
                          child: NavigationRail(
                            key: appState.navigationRailKey,
                            scrollable: true,
                            extended: appState.sharedPreferencesProvider
                                .getSideBarExpanded(),
                            destinations: [
                              for (final destination in destinations)
                                NavigationRailDestination(
                                  disabled: !destination.enabled,
                                  icon: Icon(destination.icon),
                                  selectedIcon: Icon(destination.selectedIcon),
                                  label: Text(destination.label),
                                ),
                            ],
                            selectedIndex: selectedIndex < destinations.length
                                ? selectedIndex
                                : 0,
                            onDestinationSelected: _select,
                          ),
                        ),
                        Expanded(child: page),
                      ],
                    ),
              bottomNavigationBar: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BottomProgressBar(),
                  if (compact && showNavigation)
                    NavigationBar(
                      destinations: [
                        for (final destination in destinations.take(_barItems))
                          NavigationDestination(
                            enabled: destination.enabled,
                            icon: Icon(destination.icon),
                            selectedIcon: Icon(destination.selectedIcon),
                            label: destination.index == 1
                                ? localizations.nav_slots
                                : destination.label,
                          ),
                        NavigationDestination(
                          icon: const Icon(Icons.more_horiz),
                          label: localizations.nav_more,
                        ),
                      ],
                      selectedIndex: selectedIndex < _barItems
                          ? selectedIndex
                          : _barItems,
                      onDestinationSelected: (value) =>
                          _select(value == _barItems ? morePage : value),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _select(int index) => setState(() => selectedIndex = index);

  /// The locale [MaterialApp] will pick, for labels built before it exists.
  Locale _resolveLocale() => basicLocaleListResolution([
    widget.sharedPreferencesProvider.getLocale(),
  ], AppLocalizations.supportedLocales);
}

/// Page index of the phone-only "More" menu.
const morePage = 9;

/// How many pages have their own button in a phone's bottom bar.
const _barItems = 4;

class _Destination {
  const _Destination(
    this.index,
    this.icon,
    this.selectedIcon,
    this.label, {
    this.enabled = true,
  });

  final int index;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool enabled;
}

class BottomProgressBar extends StatelessWidget {
  const BottomProgressBar({super.key});

  @override
  Widget build(BuildContext context) {
    var appState = context.watch<ChameleonGUIState>();
    return (appState.connector!.connected && appState.connector!.isDFU)
        ? LinearProgressIndicator(
            value: appState.progress,
            backgroundColor: Colors.grey[300],
            valueColor: const AlwaysStoppedAnimation<Color>(Colors.blue),
          )
        : const SizedBox();
  }
}
