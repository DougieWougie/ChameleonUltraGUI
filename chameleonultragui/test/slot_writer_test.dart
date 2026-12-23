import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/services/slot_writer.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/slot_write_cases.dart';

void main() {
  // Recorded from the slot manager screen before this service replaced it.
  final golden = jsonDecode(
    File('test/fixtures/slot_write_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  for (final entry in slotWriteCases().entries) {
    test('sends the same commands as before for ${entry.key}', () async {
      final device = TraceCommunicator();
      await SlotWriter(device).write(entry.value, 2, unnamed: 'No name');
      expect(device.trace, golden[entry.key]);
    });
  }

  test('keeps block numbers after a gap in a MIFARE Classic save', () async {
    // Sector 1 (blocks 4-7) and block 0 were never read.
    final card = CardSave(
      uid: 'DE AD BE EF',
      name: 'Gaps',
      tag: TagType.mifare1K,
      data: List.generate(
        64,
        (i) => i == 0 || (i >= 4 && i < 8)
            ? Uint8List(0)
            : Uint8List.fromList(List.filled(16, i)),
      ),
    );
    final device = TraceCommunicator();
    await SlotWriter(device).write(card, 0, unnamed: 'No name');

    final written = <int, int>{};
    for (final line in device.trace) {
      if (!line.startsWith('mf1LoadBlockData:')) continue;
      final bytes = line.split(':')[1];
      final start = int.parse(bytes.substring(0, 2), radix: 16);
      for (var i = 0; 2 + i * 32 < bytes.length; i++) {
        written[start + i] = int.parse(
          bytes.substring(2 + i * 32, 4 + i * 32),
          radix: 16,
        );
      }
    }
    expect(written.keys, hasLength(59));
    expect(written.entries.where((e) => e.key != e.value), isEmpty);
  });
}
