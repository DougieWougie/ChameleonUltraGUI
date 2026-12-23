import 'dart:typed_data';

import 'package:chameleonultragui/bridge/chameleon.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:logger/logger.dart';

/// Records every command that changes the device, as "name:hexdata".
/// Reads are answered with an empty reply and left out of the trace.
class TraceCommunicator extends ChameleonCommunicator {
  TraceCommunicator() : super(Logger(level: Level.off));

  final trace = <String>[];

  @override
  Future<ChameleonMessage?> sendCmd(
    ChameleonCommand cmd, {
    Uint8List? data,
    Duration timeout = const Duration(seconds: 5),
    bool skipReceive = false,
    bool firstRun = false,
  }) async {
    if (!cmd.name.startsWith('get')) {
      final hex = (data ?? Uint8List(0))
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      trace.add('${cmd.name}:$hex');
    }
    return ChameleonMessage(
      command: cmd.value,
      status: 0x68,
      data: Uint8List(1),
    );
  }
}

Uint8List _bytes(int length, int seed) =>
    Uint8List.fromList(List.generate(length, (i) => (seed + i) & 0xff));

CardSave _card(
  TagType tag, {
  String uid = 'DE AD BE EF',
  String name = 'Test card',
  List<Uint8List> data = const [],
  CardSaveExtra? extra,
}) => CardSave(
  uid: uid,
  name: name,
  tag: tag,
  sak: 0x08,
  atqa: Uint8List.fromList([0x04, 0x00]),
  ats: Uint8List(0),
  data: data,
  extraData: extra,
);

/// One card per branch of the slot writer, built fresh on every call because
/// writing a MIFARE Classic EV1 save changes its tag type.
Map<String, CardSave> slotWriteCases() => {
  'mifare1k': _card(
    TagType.mifare1K,
    data: List.generate(64, (i) => _bytes(16, i)),
  ),
  'mifare1kEv1': _card(
    TagType.mifare1K,
    data: List.generate(72, (i) => _bytes(16, i)),
  ),
  'mifare4k': _card(
    TagType.mifare4K,
    data: List.generate(256, (i) => _bytes(16, i)),
  ),
  'ultralight': _card(
    TagType.ultralight,
    uid: '04 11 22 33 44 55 66',
    data: List.generate(16, (i) => _bytes(4, i)),
  ),
  'ultralight11': _card(
    TagType.ultralight11,
    uid: '04 11 22 33 44 55 66',
    data: List.generate(20, (i) => _bytes(4, i)),
    extra: CardSaveExtra(
      ultralightVersion: _bytes(8, 1),
      ultralightSignature: _bytes(32, 2),
      ultralightCounters: [1, 2, 3],
    ),
  ),
  'hf14a4': _card(TagType.hf14a4),
  'em410x': _card(TagType.em410X, uid: 'DE AD BE EF 88'),
  'electra': _card(
    TagType.em410XElectra,
    uid: '00 01 02 03 04 05 06 07 08 09 0A 0B 0C',
  ),
  'hidProx': _card(
    TagType.hidProx,
    uid: '01 00 00 00 00 00 00 00 00 04 D2 00 00',
  ),
  'viking': _card(TagType.viking),
  'jablotron': _card(TagType.jablotron, uid: '01 02 03 04 05'),
  'pac': _card(TagType.pac, uid: '41 42 43 44 45 46 47 48'),
  'ioProx': _card(
    TagType.ioProx,
    uid: '01 02 03 04 05 06 07 08 09 0A 0B 0C 0D 0E 0F 10',
  ),
  'idteck': _card(TagType.idteck, uid: '01 02 03 04 05 06 07 08'),
  'unnamed': _card(TagType.em410X, uid: 'DE AD BE EF 88', name: ''),
};
