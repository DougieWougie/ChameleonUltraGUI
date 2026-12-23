import 'package:chameleonultragui/bridge/chameleon.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/helpers/hf14a4_slot.dart';
import 'package:chameleonultragui/helpers/slot_dump.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';

/// Reads one side of the active slot back as a card. Null if the card type
/// cannot be read from a slot.
Future<CardSave?> readSlotCard(
  ChameleonCommunicator device,
  TagType tag,
  String name,
) async {
  if (chameleonTagToFrequency(tag) == TagFrequency.hf) {
    return tag == TagType.hf14a4
        ? readHf14a4SlotIdentity(device, name)
        : readHfDumpFromSlot(device, name, tag);
  }

  final String uid;
  if (isEM410X(tag)) {
    uid = bytesToHexSpace(await device.getEM410XEmulatorID());
  } else if (tag == TagType.hidProx) {
    uid = (await device.getHIDProxEmulatorID()).toString();
  } else if (tag == TagType.viking) {
    uid = (await device.getVikingEmulatorID()).toString();
  } else if (tag == TagType.jablotron) {
    uid = (await device.getJablotronEmulatorID()).toString();
  } else if (tag == TagType.pac) {
    uid = (await device.getPacEmulatorID()).toString();
  } else if (tag == TagType.ioProx) {
    uid = (await device.getIoProxEmulatorID()).toString();
  } else if (tag == TagType.idteck) {
    uid = (await device.getIdteckEmulatorID()).toString();
  } else {
    return null;
  }

  return CardSave(uid: uid, name: name, tag: tag);
}
