import 'package:chameleonultragui/connector/serial_abstract.dart';
import 'package:chameleonultragui/gui/component/error_page.dart';
import 'package:chameleonultragui/gui/component/long_press_threshold_input.dart';
import 'package:chameleonultragui/gui/component/section.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/flash.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/validators.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:chameleonultragui/main.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

/// Settings stored on the Chameleon itself. Changes are saved as they are made.
class ChameleonSettings extends StatefulWidget {
  const ChameleonSettings({super.key});

  @override
  ChameleonSettingsState createState() => ChameleonSettingsState();
}

class ChameleonSettingsState extends State<ChameleonSettings> {
  late final Future<DeviceSettings> _settingsFuture;
  final _wakeTimeForm = GlobalKey<FormState>();
  final _pinForm = GlobalKey<FormState>();
  final _wakeTime = TextEditingController();
  final _pin = TextEditingController();

  @override
  void initState() {
    super.initState();
    _settingsFuture = _load();
  }

  @override
  void dispose() {
    _wakeTime.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<DeviceSettings> _load() async {
    var appState = context.read<ChameleonGUIState>();
    DeviceSettings settings;
    try {
      settings = await appState.communicator!.getDeviceSettings();
    } catch (_) {
      return DeviceSettings();
    }

    // Long press threshold is not part of device settings and older firmware
    // does not support it, so failing here leaves the setting hidden
    try {
      var capabilities = await appState.communicator!.getDeviceCapabilities();
      if (capabilities.contains(ChameleonCommand.getLongPressThreshold.value)) {
        settings.longPressThreshold = await appState.communicator!
            .getLongPressThreshold();
      }
    } catch (_) {}

    _pin.text = settings.key;
    _wakeTime.text = settings.wakeTimeSeconds?.toString() ?? '';
    return settings;
  }

  void _notify(ScaffoldMessengerState messenger, String message) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Sends a change to the device, saves it, then records it in the page.
  Future<void> _change(Future<void> Function() send, VoidCallback apply) async {
    final appState = context.read<ChameleonGUIState>();
    final messenger = ScaffoldMessenger.of(context);
    final localizations = AppLocalizations.of(context)!;
    try {
      await send();
      await appState.communicator!.saveSettings();
    } catch (e) {
      _notify(messenger, '${localizations.error}: $e');
      return;
    }
    if (mounted) setState(apply);
    appState.changesMade();
  }

  Future<bool> _confirm(String title, String message) async {
    final localizations = AppLocalizations.of(context)!;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(localizations.no),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(localizations.yes),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _close() {
    if (mounted) Navigator.maybePop(context);
  }

  Future<void> _enterDfu() async {
    final appState = context.read<ChameleonGUIState>();
    await appState.communicator!.enterDFUMode();
    appState.connector!.performDisconnect();
    _close();
    appState.changesMade();
  }

  /// Leaves this page and installs firmware, reporting on the screen below.
  Future<void> _flash({required bool fromFile}) async {
    final appState = context.read<ChameleonGUIState>();
    final messenger = ScaffoldMessenger.of(context);
    final localizations = AppLocalizations.of(context)!;
    final device = chameleonDeviceName(appState.connector!.device);
    _close();
    if (!fromFile) {
      _notify(messenger, localizations.downloading_fw(device));
    }
    try {
      if (fromFile) {
        await flashFirmwareZip(appState, scaffoldMessenger: messenger);
      } else {
        await flashFirmware(appState, scaffoldMessenger: messenger);
      }
    } catch (e) {
      _notify(messenger, '${localizations.update_error}: $e');
    }
  }

  Future<void> _clearBonds() async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    if (!await _confirm(
      localizations.clear_ble_bonds,
      localizations.clear_ble_bonds_confirmation,
    )) {
      return;
    }
    await appState.communicator!.clearBLEBoundedDevices();
    if (appState.connector!.connectionType == ConnectionType.ble) {
      await appState.connector!.performDisconnect();
      _close();
    }
    appState.changesMade();
  }

  Future<void> _resetSettings() async {
    final appState = context.read<ChameleonGUIState>();
    final messenger = ScaffoldMessenger.of(context);
    final localizations = AppLocalizations.of(context)!;
    await appState.communicator!.resetSettings();
    _notify(messenger, localizations.device_settings_reset);
    _close();
    appState.changesMade();
  }

  Future<void> _factoryReset() async {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    if (!await _confirm(
      localizations.factory_reset,
      localizations.factory_reset_confirmation,
    )) {
      return;
    }
    await appState.communicator!.factoryReset();
    await appState.connector!.performDisconnect();
    _close();
    appState.changesMade();
  }

  Widget _action(
    IconData icon,
    String label,
    VoidCallback onTap, {
    String? hint,
    Color? color,
  }) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    subtitle: hint == null ? null : Text(hint),
    iconColor: color,
    textColor: color,
    onTap: onTap,
  );

  /// A text field with its own save button.
  Widget _field({
    required GlobalKey<FormState> formKey,
    required TextEditingController controller,
    required String label,
    String? helper,
    int? maxLength,
    required String? Function(String?) validator,
    required Future<void> Function() onSave,
  }) {
    final localizations = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Form(
        key: formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Expanded(
              child: TextFormField(
                controller: controller,
                maxLength: maxLength,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: validator,
                decoration: InputDecoration(
                  labelText: label,
                  helperText: helper,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonal(
                onPressed: () async {
                  if (formKey.currentState!.validate()) await onSave();
                },
                child: Text(localizations.save),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _button(
    String label,
    ButtonConfig value,
    Future<void> Function(ButtonConfig) send,
    ValueChanged<ButtonConfig> apply,
  ) {
    final localizations = AppLocalizations.of(context)!;
    final actions = [
      localizations.disable,
      localizations.forward,
      localizations.backward,
      localizations.clone_uid,
      localizations.charge,
      localizations.nfc_field_generator,
    ];

    return ListTile(
      title: Text(label),
      subtitle: DropdownButton<ButtonConfig>(
        isExpanded: true,
        value: value,
        items: [
          for (final (index, name) in actions.indexed)
            DropdownMenuItem(
              value: getButtonConfigType(index),
              child: Text(name),
            ),
        ],
        onChanged: (mode) {
          if (mode == null) return;
          _change(() => send(mode), () => apply(mode));
        },
      ),
    );
  }

  List<Widget> _sections(DeviceSettings settings) {
    final appState = context.read<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;
    final communicator = appState.communicator!;
    final animations = [
      localizations.full,
      localizations.mini,
      localizations.none,
      localizations.symmetric,
    ];

    return [
      Section(
        title: localizations.button_config,
        children: [
          _button(
            '${localizations.button_x("A")} · ${localizations.short_press}',
            settings.aPress,
            (mode) => communicator.setButtonConfig(ButtonType.a, mode),
            (mode) => settings.aPress = mode,
          ),
          _button(
            '${localizations.button_x("B")} · ${localizations.short_press}',
            settings.bPress,
            (mode) => communicator.setButtonConfig(ButtonType.b, mode),
            (mode) => settings.bPress = mode,
          ),
          _button(
            '${localizations.button_x("A")} · ${localizations.long_press}',
            settings.aLongPress,
            (mode) => communicator.setLongButtonConfig(ButtonType.a, mode),
            (mode) => settings.aLongPress = mode,
          ),
          _button(
            '${localizations.button_x("B")} · ${localizations.long_press}',
            settings.bLongPress,
            (mode) => communicator.setLongButtonConfig(ButtonType.b, mode),
            (mode) => settings.bLongPress = mode,
          ),
          if (settings.longPressThreshold != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                children: [
                  Text(localizations.long_press_threshold),
                  LongPressThresholdInput(
                    key: const ValueKey('long_press_threshold'),
                    initialValue: settings.longPressThreshold!,
                    onSave: (threshold) => _change(
                      () => communicator.setLongPressThreshold(threshold),
                      () => settings.longPressThreshold = threshold,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      Section(
        title: localizations.animations,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final (index, name) in animations.indexed)
                  ChoiceChip(
                    label: Text(name),
                    selected: settings.animation.value == index,
                    onSelected: (_) {
                      final animation = getAnimationModeType(index);
                      _change(
                        () => communicator.setAnimationMode(animation),
                        () => settings.animation = animation,
                      );
                    },
                  ),
              ],
            ),
          ),
          if (settings.wakeTimeSeconds != null)
            _field(
              formKey: _wakeTimeForm,
              controller: _wakeTime,
              label: localizations.stay_awake,
              helper: localizations.seconds_range,
              validator: (value) =>
                  validateIntRange(value, localizations, min: 5, max: 60),
              onSave: () {
                final seconds = int.parse(_wakeTime.text);
                return _change(
                  () => communicator.setSleepTimeout(seconds),
                  () => settings.wakeTimeSeconds = seconds,
                );
              },
            ),
        ],
      ),
      Section(
        title: localizations.bluetooth,
        children: [
          SwitchListTile(
            title: Text(localizations.ble_pairing),
            value: settings.pairingEnabled,
            onChanged: (enabled) => _change(
              () => communicator.setBLEPairEnabled(enabled),
              () => settings.pairingEnabled = enabled,
            ),
          ),
          if (settings.pairingEnabled) ...[
            _field(
              formKey: _pinForm,
              controller: _pin,
              label: localizations.ble_pin,
              maxLength: 6,
              validator: (value) => validateBlePin(value, localizations),
              onSave: () async {
                final messenger = ScaffoldMessenger.of(context);
                await _change(
                  () => communicator.setBLEConnectKey(_pin.text),
                  () {
                    settings.key = _pin.text;
                    _notify(messenger, localizations.pin_saved);
                  },
                );
              },
            ),
            _action(
              Icons.bluetooth_disabled,
              localizations.clear_ble_bonds,
              _clearBonds,
            ),
          ],
        ],
      ),
      Section(
        title: localizations.firmware_management,
        children: [
          _action(
            Icons.system_security_update,
            localizations.flash_via_dfu,
            () => _flash(fromFile: false),
          ),
          _action(
            Icons.folder_zip_outlined,
            localizations.flash_zip_dfu,
            () => _flash(fromFile: true),
          ),
          _action(
            Icons.medical_services_outlined,
            localizations.enter_dfu,
            _enterDfu,
            hint: localizations.enter_dfu_hint,
          ),
        ],
      ),
      Section(
        title: localizations.reset,
        children: [
          _action(
            Icons.lock_reset,
            localizations.reset_settings,
            _resetSettings,
          ),
          _action(
            Icons.delete_forever_outlined,
            localizations.factory_reset,
            _factoryReset,
            color: Theme.of(context).colorScheme.error,
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<ChameleonGUIState>();
    final localizations = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(title: Text(localizations.device_settings)),
      body: FutureBuilder<DeviceSettings>(
        future: _settingsFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            appState.connector!.performDisconnect();
            return ErrorPage(errorMessage: snapshot.error.toString());
          }
          final settings = snapshot.data;
          if (settings == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (appState.communicator == null) {
            return Center(child: Text(localizations.device_required));
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _sections(settings),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
