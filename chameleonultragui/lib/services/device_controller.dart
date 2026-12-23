import 'package:chameleonultragui/bridge/chameleon.dart';
import 'package:chameleonultragui/connector/serial_abstract.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/services/slot_writer.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:flutter/foundation.dart';

const slotCount = 8;

/// One emulation slot as last read from the device.
class Slot {
  const Slot({
    required this.index,
    required this.types,
    required this.enabled,
    required this.names,
  });

  final int index; // 0-7
  final SlotTypes types;
  final EnabledSlotInfo enabled;
  final SlotNames names;

  TagType type(TagFrequency frequency) =>
      frequency == TagFrequency.hf ? types.hf : types.lf;

  bool isEnabled(TagFrequency frequency) =>
      frequency == TagFrequency.hf ? enabled.hf : enabled.lf;

  String name(TagFrequency frequency) =>
      frequency == TagFrequency.hf ? names.hf : names.lf;

  bool get isEmpty =>
      types.hf == TagType.unknown && types.lf == TagType.unknown;
}

/// A snapshot of the connected device.
class DeviceStatus {
  const DeviceStatus({
    required this.firmware,
    required this.commit,
    required this.readerMode,
    required this.activeSlot,
    required this.slots,
    required this.battery,
    required this.capabilitiesSupported,
  });

  final FirmwareVersion firmware;
  final String commit; // empty on firmware too old to report it
  final bool readerMode;
  final int activeSlot; // 0-7
  final List<Slot> slots; // empty if the firmware cannot list them
  final BatteryCharge? battery;
  final bool capabilitiesSupported;
}

/// Owns everything the screens know about the connected device, so that they
/// only display it. Operations run one at a time, in the order requested.
class DeviceController extends ChangeNotifier {
  DeviceController(this.device, this.model);

  final ChameleonCommunicator device;
  final ChameleonDevice model;

  DeviceStatus? status;

  /// Why the last [refresh] failed, or null.
  Object? error;

  /// Slot being written and how far it has got, or null when idle.
  ({int slot, double progress})? writing;

  Future<void> _queue = Future.value();

  Future<T> _serialised<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> refresh() => _serialised(_load);

  Future<void> setReaderMode(bool reader) => _serialised(() async {
    await device.setReaderDeviceMode(reader);
    await _load();
  });

  Future<void> activateSlot(int slot) => _serialised(() async {
    await device.activateSlot(slot);
    await _load();
  });

  Future<void> writeCard(CardSave card, int slot, {required String unnamed}) =>
      _serialised(() async {
        void report(double progress) {
          writing = (slot: slot, progress: progress);
          notifyListeners();
        }

        report(0);
        try {
          await SlotWriter(device)
              .write(card, slot, unnamed: unnamed, onProgress: report);
        } finally {
          writing = null;
          await _load();
        }
      });

  Future<void> _load() async {
    try {
      status = await _read();
      error = null;
    } catch (e) {
      error = e;
    }
    notifyListeners();
  }

  Future<DeviceStatus> _read() async {
    final firmware = await device.getFirmwareVersion();
    final readerMode = await device.isReaderDeviceMode();

    var activeSlot = 0;
    var slots = <Slot>[];
    try {
      activeSlot = await device.getActiveSlot();
      final types = await device.getSlotTagTypes();
      final enabled = await device.getEnabledSlots();
      var names = List.generate(slotCount, (_) => SlotNames());
      try {
        names = await device.getSlotTagNames();
      } catch (_) {}
      slots = List.generate(
        slotCount,
        (i) => Slot(
          index: i,
          types: types[i],
          enabled: enabled[i],
          names: names[i],
        ),
      );
    } catch (_) {
      // Firmware speaking the old protocol cannot list slots, but still has
      // to reach the screen that offers the update.
      if (!firmware.legacyProtocol) rethrow;
    }

    var commit = '';
    try {
      commit = await device.getGitCommitHash();
    } catch (_) {}

    BatteryCharge? battery;
    try {
      battery = await device.getBatteryCharge();
    } catch (_) {}

    var supported = false;
    try {
      // The newest command this app relies on, per model.
      final needed = model == ChameleonDevice.lite
          ? ChameleonCommand.setIdteckEmulatorID
          : ChameleonCommand.mf0UlcAuth;
      supported = (await device.getDeviceCapabilities()).contains(needed.value);
    } catch (_) {}

    return DeviceStatus(
      firmware: firmware,
      commit: commit,
      readerMode: readerMode,
      activeSlot: activeSlot,
      slots: slots,
      battery: battery,
      capabilitiesSupported: supported,
    );
  }
}
