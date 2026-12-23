import 'dart:typed_data';

import 'package:chameleonultragui/bridge/chameleon.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/hf14a4_slot.dart';
import 'package:chameleonultragui/helpers/mifare_classic/general.dart';
import 'package:chameleonultragui/helpers/mifare_ultralight/general.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';

/// Loads a saved card into one of the device's emulation slots.
class SlotWriter {
  SlotWriter(this.device);

  final ChameleonCommunicator device;

  /// Largest run of MIFARE Classic data sent in one command.
  static const _maxChunk = 128;

  static bool canWrite(TagType tag) =>
      isMifareClassic(tag) ||
      isMifareUltralight(tag) ||
      isEM410X(tag) ||
      tag == TagType.hf14a4 ||
      _lfSetters.containsKey(tag);

  static final Map<
    TagType,
    Future<void> Function(ChameleonCommunicator, String uid)
  >
  _lfSetters = {
    TagType.hidProx: (d, uid) =>
        d.setHIDProxEmulatorID(hexToBytes(HIDCard.fromUID(uid).toString())),
    TagType.viking: (d, uid) => d.setVikingEmulatorID(hexToBytes(uid)),
    TagType.jablotron: (d, uid) => d.setJablotronEmulatorID(hexToBytes(uid)),
    TagType.pac: (d, uid) => d.setPacEmulatorID(hexToBytes(uid)),
    TagType.ioProx: (d, uid) => d.setIoProxEmulatorID(hexToBytes(uid)),
    TagType.idteck: (d, uid) => d.setIdteckEmulatorID(hexToBytes(uid)),
  };

  /// Replaces the HF or LF side of [slot] (0-7) with [card], selects the slot
  /// and saves it. [unnamed] is the nickname for a card without a name.
  /// [onProgress] receives 0.0 to 1.0 for cards sent in several parts.
  Future<void> write(
    CardSave card,
    int slot, {
    required String unnamed,
    void Function(double progress)? onProgress,
  }) async {
    if (!canWrite(card.tag)) {
      throw UnsupportedError('Cannot write ${card.tag} to a slot');
    }

    var tag = card.tag;
    if (chameleonTagSaveCheckForMifareClassicEV1(card)) {
      // EV1 cards have two extra sectors, which need the 2K layout.
      tag = TagType.mifare2K;
    }
    if (isEM410X(tag) && tag != TagType.em410XElectra) {
      tag = TagType.em410X;
    }
    final frequency = chameleonTagToFrequency(tag);

    await device.setReaderDeviceMode(false);
    await device.enableSlot(slot, frequency, true);
    await device.activateSlot(slot);
    await device.setSlotType(slot, tag);
    await device.setDefaultDataToSlot(slot, tag);

    if (isMifareClassic(tag)) {
      await _writeAntiCollision(card);
      await _writeClassicBlocks(card, tag, onProgress);
    } else if (isMifareUltralight(tag)) {
      await _writeUltralight(card, tag, onProgress);
    } else if (tag == TagType.hf14a4) {
      await writeHf14a4SlotIdentity(device, card);
    } else if (isEM410X(tag)) {
      await device.setEM410XEmulatorID(hexToBytes(card.uid));
    } else {
      await _lfSetters[tag]!(device, card.uid);
    }

    await device.setSlotTagName(
      slot,
      card.name.isEmpty ? unnamed : card.name,
      frequency,
    );
    await device.saveSlotData();
    onProgress?.call(1);
  }

  Future<void> _writeAntiCollision(CardSave card) => device.setMf1AntiCollision(
    CardData(
      uid: hexToBytes(card.uid),
      atqa: card.atqa,
      sak: card.sak,
      ats: card.ats,
    ),
  );

  Future<void> _writeClassicBlocks(
    CardSave card,
    TagType tag,
    void Function(double)? onProgress,
  ) async {
    final count = mfClassicGetBlockCount(chameleonTagTypeGetMfClassicType(tag));
    final chunk = <int>[];
    var chunkStart = 0;

    Future<void> flush() async {
      if (chunk.isEmpty) return;
      await device.setMf1BlockData(chunkStart, Uint8List.fromList(chunk));
      chunk.clear();
    }

    for (var block = 0; block < count; block++) {
      final data = block < card.data.length ? card.data[block] : null;
      // A chunk is a run of consecutive blocks, so a gap ends it.
      if ((data != null && data.isEmpty) || chunk.length >= _maxChunk) {
        await flush();
      }
      if (data != null && data.length == 16) {
        if (chunk.isEmpty) chunkStart = block;
        chunk.addAll(data);
      }
      onProgress?.call(block / count);
      await asyncSleep(1);
    }
    await flush();
  }

  Future<void> _writeUltralight(
    CardSave card,
    TagType tag,
    void Function(double)? onProgress,
  ) async {
    await _writeAntiCollision(card);

    final count = mfUltralightGetPagesCount(tag);
    for (var page = 0; page < count && page < card.data.length; page++) {
      await device.mf0EmulatorWritePages(page, card.data[page]);
      onProgress?.call(page / count);
      await asyncSleep(1);
    }

    final extra = card.extraData;
    if (extra.ultralightVersion.isNotEmpty) {
      await device.mf0EmulatorSetVersionData(extra.ultralightVersion);
    }
    if (extra.ultralightSignature.isNotEmpty) {
      await device.mf0EmulatorSetSignatureData(extra.ultralightSignature);
    }
    for (var i = 0; i < extra.ultralightCounters.length; i++) {
      await device.mf0EmulatorSetCounterData(
        i,
        extra.ultralightCounters[i],
        true,
      );
    }
    if (mfUltralightHasCounters(tag)) {
      await device.mf0ResetAuthCount();
    }
  }
}
