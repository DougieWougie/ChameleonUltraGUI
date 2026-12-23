import 'package:chameleonultragui/connector/serial_abstract.dart';
import 'package:chameleonultragui/gui/component/battery_tooltip.dart';
import 'package:chameleonultragui/gui/component/device_error.dart';
import 'package:chameleonultragui/gui/menu/dialogs/chameleon_settings.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/flash.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/github.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/services/device_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  HomePageState createState() => HomePageState();
}

class HomePageState extends State<HomePage> {
  late final DeviceController _device;
  bool _warnedAboutProtocol = false;

  @override
  void initState() {
    super.initState();
    _device = context.read<ChameleonGUIState>().device;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _device.refresh();
      if (mounted) _warnAboutOldProtocol();
    });
  }

  void _warnAboutOldProtocol() {
    if (_warnedAboutProtocol ||
        !(_device.status?.firmware.legacyProtocol ?? false)) {
      return;
    }
    _warnedAboutProtocol = true;

    final localizations = AppLocalizations.of(context)!;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(localizations.outdated_protocol),
        content: SingleChildScrollView(
          child: ListBody(
            children: [
              Text(localizations.outdated_protocol_description_1),
              Text(localizations.outdated_protocol_description_2),
              Text(localizations.outdated_protocol_description_3),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _flash();
            },
            child: Text(localizations.update),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(localizations.skip),
          ),
        ],
      ),
    );
  }

  void _showSnack(String text) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(text),
        action: SnackBarAction(
          label: AppLocalizations.of(context)!.close,
          onPressed: messenger.hideCurrentSnackBar,
        ),
      ),
    );
  }

  /// Downloads and installs the latest firmware.
  Future<void> _flash() async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    _showSnack(
      localizations.downloading_fw(
        chameleonDeviceName(appState.connector!.device),
      ),
    );
    try {
      await flashFirmware(appState, scaffoldMessenger: messenger);
    } catch (e) {
      if (mounted) _showSnack('${localizations.update_error}: $e');
    }
  }

  Future<void> _checkForUpdates(String commit) async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final model = appState.connector!.device;

    final String latest;
    try {
      latest = await latestAvailableCommit(model);
    } catch (e) {
      if (mounted) _showSnack('${localizations.update_error}: $e');
      return;
    }

    var current = commit.isEmpty ? localizations.outdated_fw : commit;
    try {
      current = await resolveCommit(current);
    } catch (_) {}
    appState.log!.i('Latest commit: $latest, current commit $current');

    if (latest.isEmpty || !mounted) return;
    if (latest.startsWith(current)) {
      _showSnack(localizations.up_to_date(chameleonDeviceName(model)));
    } else {
      await _flash();
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final connector = appState.connector!;

    return Scaffold(
      appBar: AppBar(
        title: Text('Chameleon ${chameleonDeviceName(connector.device)}'),
        actions: [
          IconButton(
            tooltip: localizations.disconnect,
            onPressed: () => appState.disconnect(manual: true),
            icon: const Icon(Icons.link_off),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _device,
        builder: (context, _) {
          if (_device.error != null) {
            return DeviceError(controller: _device);
          }
          final status = _device.status;
          if (status == null) {
            return const Center(child: LoadingIndicator());
          }

          final demo = connector.portName == 'Demo';
          return RefreshIndicator(
            onRefresh: _device.refresh,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        if (demo)
                          _Notice(text: localizations.demo_firmware)
                        else if (!status.capabilitiesSupported)
                          _Notice(
                            text: localizations.please_update_firmware,
                            action: localizations.update,
                            onAction: _flash,
                          ),
                        _DeviceCard(status: status, connector: connector),
                        _ModeSelector(
                          readerMode: status.readerMode,
                          onChanged: (reader) async {
                            await _device.setReaderMode(reader);
                            appState.changesMade();
                          },
                        ),
                        if (status.slots.isNotEmpty)
                          _ActiveSlotCard(
                            status: status,
                            onSelected: _device.activateSlot,
                          ),
                        Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.fromLTRB(
                              20,
                              8,
                              12,
                              8,
                            ),
                            leading: const Icon(Icons.tune),
                            title: Text(localizations.device_settings),
                            subtitle: Text(
                              localizations.device_settings_summary,
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const ChameleonSettings(),
                                ),
                              );
                              if (mounted && connector.connected) {
                                await _device.refresh();
                              }
                            },
                          ),
                        ),
                        if (!demo)
                          Card(
                            child: ListTile(
                              contentPadding: const EdgeInsets.fromLTRB(
                                20,
                                8,
                                12,
                                8,
                              ),
                              title: Text(localizations.firmware_version),
                              subtitle: Text(
                                '${numToVerCode(status.firmware.version)} '
                                '(${status.commit.isEmpty ? localizations.outdated_fw : status.commit})',
                              ),
                              trailing: IconButton.filledTonal(
                                tooltip: localizations.check_updates,
                                onPressed: () =>
                                    _checkForUpdates(status.commit),
                                icon: const Icon(Icons.system_update),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      color: scheme.tertiaryContainer,
      child: ListTile(
        leading: Icon(Icons.info_outline, color: scheme.onTertiaryContainer),
        title: Text(text, style: TextStyle(color: scheme.onTertiaryContainer)),
        trailing: action == null
            ? null
            : TextButton(onPressed: onAction, child: Text(action!)),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.status, required this.connector});

  final DeviceStatus status;
  final AbstractSerial connector;

  static IconData _batteryIcon(int percent) => switch (percent) {
    > 87 => Icons.battery_full,
    > 62 => Icons.battery_5_bar,
    > 37 => Icons.battery_3_bar,
    > 10 => Icons.battery_1_bar,
    _ => Icons.battery_alert,
  };

  @override
  Widget build(BuildContext context) {
    final battery = status.battery;
    final ble = connector.connectionType == ConnectionType.ble;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Image.asset(
              connector.device == ChameleonDevice.ultra
                  ? 'assets/black-ultra-standing-front.webp'
                  : 'assets/black-lite-standing-front.webp',
              height: 180,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => const SizedBox(height: 180),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                Chip(
                  avatar: Icon(ble ? Icons.bluetooth : Icons.usb),
                  label: Text(connector.portName),
                ),
                if (battery != null)
                  BatteryTooltip(
                    battery: battery,
                    child: Chip(
                      avatar: Icon(_batteryIcon(battery.percent)),
                      label: Text('${battery.percent}%'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({required this.readerMode, required this.onChanged});

  final bool readerMode;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;

    return SegmentedButton<bool>(
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size.fromHeight(56)),
      ),
      segments: [
        ButtonSegment(
          value: false,
          icon: const Icon(Icons.nfc),
          label: Text(localizations.mode_emulator),
        ),
        ButtonSegment(
          value: true,
          icon: const Icon(Icons.barcode_reader),
          label: Text(localizations.mode_reader),
        ),
      ],
      selected: {readerMode},
      onSelectionChanged: (selection) => onChanged(selection.first),
    );
  }
}

class _ActiveSlotCard extends StatelessWidget {
  const _ActiveSlotCard({required this.status, required this.onSelected});

  final DeviceStatus status;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final active = status.activeSlot;
    final slot = status.slots[active];

    String describe(TagFrequency frequency) {
      final type = slot.type(frequency);
      if (type == TagType.unknown) return localizations.empty;
      final name = slot.name(frequency);
      return '${name.isEmpty ? localizations.no_name : name} · '
          '${chameleonTagToString(type, localizations)}'
          '${slot.isEnabled(frequency) ? '' : ' · ${localizations.slot_off}'}';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
        child: Column(
          children: [
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: localizations.previous_slot,
                  onPressed: active > 0 ? () => onSelected(active - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        '${localizations.slot} ${active + 1}',
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${localizations.hf}: ${describe(TagFrequency.hf)}',
                        textAlign: TextAlign.center,
                      ),
                      Text(
                        '${localizations.lf}: ${describe(TagFrequency.lf)}',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: localizations.next_slot,
                  onPressed: active < slotCount - 1
                      ? () => onSelected(active + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final other in status.slots)
                  Expanded(
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: '${localizations.slot} ${other.index + 1}',
                      isSelected: other.index == active,
                      onPressed: () => onSelected(other.index),
                      // Shape, not just colour, tells used and empty apart.
                      icon: Icon(
                        other.isEmpty ? Icons.circle_outlined : Icons.circle,
                        size: 16,
                      ),
                      selectedIcon: const Icon(Icons.radio_button_checked),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
