import 'package:chameleonultragui/gui/component/developer_list.dart';
import 'package:chameleonultragui/gui/component/error_page.dart';
import 'package:chameleonultragui/gui/component/section.dart';
import 'package:chameleonultragui/helpers/colors.dart' as colors;
import 'package:chameleonultragui/gui/menu/dialogs/qr/settings.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/github.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:chameleonultragui/helpers/open_collective.dart';
import 'package:chameleonultragui/main.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';

import 'dart:convert';
import 'dart:io';

import 'package:chameleonultragui/gui/component/qrcode_viewer.dart';
import 'package:crypto/crypto.dart';
import 'package:chameleonultragui/gui/menu/dialogs/qr/import.dart';
import 'package:chameleonultragui/gui/menu/pages/changelog_view.dart';
import 'package:chameleonultragui/gui/page/sync.dart';
import 'package:flutter/services.dart' show rootBundle;

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

Future<String> loadLicense(String license) async {
  return await rootBundle.loadString('assets/licenses/$license.md');
}

class SettingsMainPage extends StatefulWidget {
  const SettingsMainPage({super.key});

  @override
  SettingsMainPageState createState() => SettingsMainPageState();
}

class SettingsMainPageState extends State<SettingsMainPage> {
  @override
  void initState() {
    super.initState();
  }

  Future<(String, List<Map<String, String>>, PackageInfo)>
  getFutureData() async {
    return (
      await fetchOCnames(),
      await fetchContributors(),
      await PackageInfo.fromPlatform(),
    );
  }

  Future<String> fetchOCnames() async {
    final List<String> names = await fetchOpenCollectiveContributors();

    if (names.isEmpty && mounted) {
      return AppLocalizations.of(context)!.failed_to_fetch_oc_contributors;
    }

    String finalNames = "";
    for (String name in names) {
      finalNames += "$name, ";
    }
    return finalNames.substring(0, finalNames.length - 2);
  }

  Future<List<Map<String, String>>> fetchContributors() async {
    return await fetchGitHubContributors();
  }

  Widget _segmented(
    String label,
    List<String> items,
    int selected,
    ValueChanged<int> onPick,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodyLarge),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (final (index, item) in items.indexed)
                ButtonSegment(value: index, label: Text(item)),
            ],
            selected: {selected},
            onSelectionChanged: (value) => onPick(value.first),
          ),
        ],
      ),
    );
  }

  Widget _colorPicker(ChameleonGUIState appState) {
    final localizations = AppLocalizations.of(context)!;
    final names = [
      localizations.def,
      localizations.purple,
      localizations.blue,
      localizations.green,
      localizations.indigo,
      localizations.lime,
      localizations.red,
      localizations.yellow,
    ];
    final selected = appState.sharedPreferencesProvider.getThemeColorIndex();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            localizations.color_scheme,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 4 * kMinInteractiveDimension,
              child: Wrap(
                children: [
                  for (final (index, name) in names.indexed)
                    IconButton(
                      tooltip: name,
                      isSelected: index == selected,
                      color: colors.getThemeColor(index),
                      onPressed: () {
                        appState.sharedPreferencesProvider.setThemeColor(index);
                        appState.changesMade();
                      },
                      icon: const Icon(Icons.circle, size: 32),
                      selectedIcon: const Icon(Icons.check_circle, size: 32),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseLanguage(ChameleonGUIState appState) async {
    final localizations = AppLocalizations.of(context)!;
    final current = appState.sharedPreferencesProvider.getLocaleString();

    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(localizations.language),
        children: [
          for (final locale in AppLocalizations.supportedLocales)
            ListTile(
              title: Text(lookupAppLocalizations(locale).language_name),
              trailing: locale.toLanguageTag() == current
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(dialogContext, locale.toLanguageTag()),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    appState.sharedPreferencesProvider.setLocale(Locale(chosen));
    appState.changesMade();
  }

  void _notify(ScaffoldMessengerState messenger, String message) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Applies an exported settings file, saying whether it worked.
  bool _restore(
    ChameleonGUIState appState,
    ScaffoldMessengerState messenger,
    String json,
  ) {
    final localizations = AppLocalizations.of(context)!;
    try {
      appState.sharedPreferencesProvider.restoreSettingsFromJson(json);
    } catch (error) {
      appState.log!.w('Settings import failed: $error');
      _notify(messenger, localizations.settings_import_failed);
      return false;
    }
    appState.changesMade();
    _notify(messenger, localizations.settings_imported);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    var appState = context.watch<ChameleonGUIState>();
    var localizations = AppLocalizations.of(context)!;
    final preferences = appState.sharedPreferencesProvider;
    // The side bar only exists on wide screens.
    final hasSideBar = MediaQuery.sizeOf(context).width >= 600;

    Widget link(IconData icon, String label, VoidCallback onTap) => ListTile(
      leading: Icon(icon),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );

    Widget toggle(String label, bool value, void Function(bool) store) =>
        SwitchListTile(
          title: Text(label),
          value: value,
          onChanged: (value) {
            store(value);
            appState.changesMade();
          },
        );

    return Scaffold(
      appBar: AppBar(title: Text(localizations.settings)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Section(
                  title: localizations.section_appearance,
                  children: [
                    _segmented(
                      localizations.theme,
                      [
                        localizations.system,
                        localizations.light,
                        localizations.dark,
                      ],
                      preferences.getTheme().index,
                      (index) {
                        preferences.setTheme(ThemeMode.values[index]);
                        appState.changesMade();
                      },
                    ),
                    _colorPicker(appState),
                    if (hasSideBar)
                      _segmented(
                        localizations.sidebar_expansion,
                        [
                          localizations.expand,
                          localizations.auto,
                          localizations.retract,
                        ],
                        preferences.getSideBarExpandedIndex(),
                        (int index) async {
                          if (index == 0) {
                            appState.sharedPreferencesProvider
                                .setSideBarExpanded(true);
                            appState.sharedPreferencesProvider
                                .setSideBarAutoExpansion(false);
                          } else if (index == 2) {
                            appState.sharedPreferencesProvider
                                .setSideBarExpanded(false);
                            appState.sharedPreferencesProvider
                                .setSideBarAutoExpansion(false);
                          } else {
                            appState.sharedPreferencesProvider
                                .setSideBarAutoExpansion(true);
                          }
                          appState.sharedPreferencesProvider
                              .setSideBarExpandedIndex(index);
                          appState.changesMade();

                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => updateNavigationRailWidth(context),
                          );
                        },
                      ),
                    ListTile(
                      leading: const Icon(Icons.language),
                      title: Text(localizations.language),
                      subtitle: Text(localizations.language_name),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _chooseLanguage(appState),
                    ),
                  ],
                ),
                Section(
                  title: localizations.section_connection,
                  children: [
                    toggle(
                      localizations.auto_scan_devices,
                      preferences.getAutoScanEnabled(),
                      preferences.setAutoScanEnabled,
                    ),
                    toggle(
                      localizations.auto_connect_first_device,
                      preferences.getAutoConnectFirstFoundDevice(),
                      preferences.setAutoConnectFirstFoundDevice,
                    ),
                  ],
                ),
                Section(
                  title: localizations.section_data,
                  children: [
                    toggle(
                      localizations.confirm_deletions,
                      preferences.getConfirmDelete(),
                      preferences.setConfirmDelete,
                    ),
                    link(
                      Icons.sync,
                      localizations.sync,
                      () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const SyncPage(),
                        ),
                      ),
                    ),
                    link(
                      Icons.upload,
                      localizations.export_settings,
                      () => showDialog<String>(
                        context: context,
                        builder: (BuildContext context) => AlertDialog(
                          title: Text(
                            AppLocalizations.of(context)!.choose_export_method,
                          ),
                          content: Text(
                            AppLocalizations.of(context)!
                                .choose_export_method_description,
                          ),
                          actions: <Widget>[
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(localizations.cancel),
                            ),
                            TextButton(
                              onPressed: () async {
                                String string = appState
                                    .sharedPreferencesProvider
                                    .dumpSettingsToJson();

                                Map<String, int> settings =
                                    await showDialog(
                                      context: context,
                                      builder: (BuildContext context) {
                                        return const QRCodeSettings();
                                      },
                                    ) ??
                                    {};

                                if (settings.isEmpty) {
                                  return;
                                }

                                List<String> qrChunks = splitStringIntoQrChunks(
                                  string,
                                  settings["splitSize"]!,
                                ); //2048

                                // Generate Header Info
                                Map<String, dynamic> headerData = {
                                  "Info": "Chameleon Ultra GUI Settings",
                                  "chunks": qrChunks.length,
                                  "sha256": sha256
                                      .convert(
                                        const Utf8Encoder().convert(string),
                                      )
                                      .toString(),
                                };
                                qrChunks.insert(0, jsonEncode(headerData));

                                if (context.mounted) {
                                  await showDialog(
                                    context: context,
                                    builder: (BuildContext context) =>
                                        QrCodeViewer(
                                          qrChunks: qrChunks,
                                          errorCorrection:
                                              settings["errorCorrection"]!,
                                        ),
                                  );
                                }

                                appState.changesMade();
                                if (context.mounted) {
                                  Navigator.pop(context);
                                }
                              },
                              child: Text(localizations.qr_code),
                            ),
                            TextButton(
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(
                                  this.context,
                                );
                                final navigator = Navigator.of(context);
                                try {
                                  final path = await FilePicker.saveFile(
                                    dialogTitle:
                                        '${localizations.output_file}:',
                                    fileName: 'AnoleSettings.json',
                                    bytes: const Utf8Encoder().convert(
                                      appState.sharedPreferencesProvider
                                          .dumpSettingsToJson(),
                                    ),
                                  );
                                  // Null means the picker was dismissed.
                                  if (path == null) return;
                                  navigator.pop();
                                  _notify(
                                    messenger,
                                    localizations.settings_exported,
                                  );
                                } catch (error) {
                                  _notify(
                                    messenger,
                                    localizations.settings_export_failed(
                                      error.toString(),
                                    ),
                                  );
                                }
                              },
                              child: Text(
                                AppLocalizations.of(context)!.json_file,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    link(
                      Icons.download,
                      localizations.import_settings,
                      () => showDialog<String>(
                        context: context,
                        builder: (BuildContext context) => AlertDialog(
                          title: Text(
                            AppLocalizations.of(context)!.import_settings,
                          ),
                          content: Text(
                            AppLocalizations.of(context)!
                                .import_settings_description,
                          ),
                          actions: <Widget>[
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(localizations.cancel),
                            ),
                            TextButton(
                              onPressed: () async {
                                if (!(Platform.isAndroid || Platform.isIOS)) {
                                  await showDialog(
                                    context: context,
                                    builder: (BuildContext context) => AlertDialog(
                                      title: Text(
                                        AppLocalizations.of(context)!.error,
                                      ),
                                      content: Text(
                                        AppLocalizations.of(
                                          context,
                                        )!.qr_code_import_not_supported_description,
                                      ),
                                      actions: <Widget>[
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(context),
                                          child: Text(localizations.ok),
                                        ),
                                      ],
                                    ),
                                  );
                                  return;
                                }

                                String? jsonData = await showDialog(
                                  context: context,
                                  builder: (BuildContext context) {
                                    return const QrCodeImport();
                                  },
                                );

                                if (jsonData == null) {
                                  return;
                                }
                                if (!context.mounted) return;
                                if (_restore(
                                  appState,
                                  ScaffoldMessenger.of(this.context),
                                  jsonData,
                                )) {
                                  Navigator.pop(context);
                                }
                              },
                              child: Text(localizations.qr_code),
                            ),
                            TextButton(
                              onPressed: () async {
                                PlatformFile? result =
                                    await FilePicker.pickFile();
                                if (result != null) {
                                  File file = File(result.path!);
                                  final bytes = await file.readAsBytes();
                                  if (!context.mounted) return;
                                  if (_restore(
                                    appState,
                                    ScaffoldMessenger.of(this.context),
                                    const Utf8Decoder(allowMalformed: true)
                                        .convert(bytes),
                                  )) {
                                    Navigator.pop(context);
                                  }
                                }
                              },
                              child: Text(
                                AppLocalizations.of(context)!.json_file,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                Section(
                  title: localizations.about,
                  children: [
                    link(
                      Icons.info_outline,
                      localizations.about,
                      () => showDialog<String>(
                        context: context,
                        builder: (BuildContext context) => AlertDialog(
                          title: Text(localizations.about),
                          content: Center(
                            child: FutureBuilder(
                              future: getFutureData(),
                              builder: (BuildContext context, AsyncSnapshot snapshot) {
                                if (snapshot.connectionState ==
                                    ConnectionState.waiting) {
                                  return const Center(
                                    child: CircularProgressIndicator(),
                                  );
                                } else if (snapshot.hasError) {
                                  appState.connector!.performDisconnect();
                                  return ErrorPage(
                                    errorMessage: snapshot.error.toString(),
                                  );
                                } else {
                                  final (names, contributors, packageInfo) =
                                      snapshot.data;
                                  return SingleChildScrollView(
                                    child: Column(
                                      children: [
                                        const Text(
                                          'Anole',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(localizations.about_text),
                                        Text(localizations.about_based_on),
                                        const SizedBox(height: 10),
                                        Text('${localizations.version}:'),
                                        Text(
                                          '${packageInfo.version} (Build ${packageInfo.buildNumber})',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Text('${localizations.developed_by}:'),
                                        const SizedBox(height: 10),
                                        DeveloperList(avatars: developers),
                                        const SizedBox(height: 10),
                                        Text('${localizations.license}:'),
                                        const Text(
                                          'GNU General Public License v3.0',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        GestureDetector(
                                          onTap: () async {
                                            await launchUrl(
                                              Uri.parse(
                                                'https://github.com/GameTec-live/ChameleonUltraGUI',
                                              ),
                                            );
                                          },
                                          child: const Text(
                                            'https://github.com/GameTec-live/ChameleonUltraGUI',
                                          ),
                                        ),
                                        const SizedBox(height: 30),
                                        GestureDetector(
                                          onTap: () async {
                                            await launchUrl(
                                              Uri.parse(
                                                'https://opencollective.com/chameleon-ultra-gui',
                                              ),
                                            );
                                          },
                                          child: Text(
                                            localizations.thanks_for_support,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          names,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          '${localizations.code_contributors}:',
                                        ),
                                        const SizedBox(height: 10),
                                        DeveloperList(avatars: contributors),
                                        const SizedBox(height: 10),
                                        Text(localizations.trademarks_mifare),
                                        const SizedBox(height: 10),
                                        Text(localizations.trademarks_em),
                                        const SizedBox(height: 10),
                                        Text(localizations.trademarks_hid),
                                      ],
                                    ),
                                  );
                                }
                              },
                            ),
                          ),
                          actions: <Widget>[
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(localizations.ok),
                            ),
                          ],
                        ),
                      ),
                    ),
                    link(
                      Icons.new_releases_outlined,
                      localizations.changelog,
                      () => showDialog<String>(
                        context: context,
                        builder: (BuildContext context) =>
                            const ChangelogView(),
                      ),
                    ),
                    link(Icons.gavel, localizations.licenses, () async {
                      Map<String, String> licenses = {
                        'BSD-3-Clause': await loadLicense('BSD-3-Clause'),
                        'GPL3': await loadLicense('GPL3'),
                        'LGPL3': await loadLicense('LGPL3'),
                        'MIT': await loadLicense('MIT'),
                      };

                      // font.dart
                      LicenseRegistry.addLicense(
                        () => Stream<LicenseEntry>.value(
                          LicenseEntryWithLineBreaks(<String>[
                            'chinese_font_library',
                          ], licenses['BSD-3-Clause']!),
                        ),
                      );

                      // ported hardnested to Windows + MSVC, separation from proxmark3 code
                      LicenseRegistry.addLicense(
                        () => Stream<LicenseEntry>.value(
                          LicenseEntryWithLineBreaks(<String>[
                            'FlipperNestedRecovery',
                          ], licenses['LGPL3']!),
                        ),
                      );

                      LicenseRegistry.addLicense(
                        () => Stream<LicenseEntry>.value(
                          LicenseEntryWithLineBreaks(<String>[
                            'proxmark3',
                          ], licenses['GPL3']!),
                        ),
                      );

                      // hardnested tables uncompressor
                      LicenseRegistry.addLicense(
                        () => Stream<LicenseEntry>.value(
                          LicenseEntryWithLineBreaks(<String>[
                            'minlzma',
                          ], licenses['MIT']!),
                        ),
                      );

                      if (context.mounted) {
                        showLicensePage(context: context);
                      }
                    }),
                    link(
                      Icons.translate,
                      localizations.help_translate,
                      () async {
                        await launchUrl(
                          Uri.parse(
                            'https://crowdin.com/project/chameleonultragui',
                          ),
                        );
                      },
                    ),
                  ],
                ),
                Section(
                  title: localizations.section_developer,
                  children: [
                    SwitchListTile(
                      title: Text(localizations.emulate_device),
                      value: preferences.isEmulatedChameleon(),
                      onChanged: (_) => (() => showDialog<String>(
                        context: context,
                        builder: (BuildContext context) => AlertDialog(
                          title: Text(localizations.emulate_device),
                          content: Text(
                            localizations.emulate_device_confirmation(
                              appState.sharedPreferencesProvider
                                      .isEmulatedChameleon()
                                  ? localizations.deactivate.toLowerCase()
                                  : localizations.activate.toLowerCase(),
                            ),
                          ),
                          actions: <Widget>[
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(localizations.cancel),
                            ),
                            TextButton(
                              onPressed: () {
                                appState.sharedPreferencesProvider
                                    .setEmulatedChameleon(
                                      !appState.sharedPreferencesProvider
                                          .isEmulatedChameleon(),
                                    );
                                appState.connector = null;
                                appState.changesMade();
                                Navigator.pop(context);
                              },
                              child: Text(localizations.ok),
                            ),
                          ],
                        ),
                      ))(),
                    ),
                    SwitchListTile(
                      title: Text(localizations.debug_mode),
                      value: preferences.isDebugMode(),
                      onChanged: (_) => (() => showDialog<String>(
                        context: context,
                        builder: (BuildContext context) => AlertDialog(
                          title: Text(localizations.debug_mode),
                          content: Text(
                            localizations.debug_mode_confirmation(
                              appState.sharedPreferencesProvider.isDebugMode()
                                  ? localizations.deactivate.toLowerCase()
                                  : localizations.activate.toLowerCase(),
                            ),
                          ),
                          actions: <Widget>[
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(localizations.cancel),
                            ),
                            TextButton(
                              onPressed: () {
                                appState.sharedPreferencesProvider.setDebugMode(
                                  !appState.sharedPreferencesProvider
                                      .isDebugMode(),
                                );
                                appState.changesMade();
                                Navigator.pop(context);
                              },
                              child: Text(localizations.ok),
                            ),
                          ],
                        ),
                      ))(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
