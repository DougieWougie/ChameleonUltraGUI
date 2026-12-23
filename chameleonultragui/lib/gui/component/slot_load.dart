import 'package:chameleonultragui/gui/component/card_picker.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/services/device_controller.dart';
import 'package:chameleonultragui/services/slot_writer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// Localizations
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';

/// Asks for a saved card and writes it to [slot], confirming first if that
/// would overwrite one. [frequency] limits the choice to one side of the slot.
/// The device ends up with [slot] active.
Future<void> loadCardIntoSlot(
  BuildContext context,
  DeviceController controller,
  Slot slot, {
  TagFrequency? frequency,
}) async {
  final appState = context.read<ChameleonGUIState>();
  final localizations = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);

  final card = await showCardPicker(
    context,
    appState.sharedPreferencesProvider.getCards(),
    offer: (tag) =>
        SlotWriter.canWrite(tag) &&
        (frequency == null || chameleonTagToFrequency(tag) == frequency),
  );
  if (card == null || !context.mounted) return;

  final side = chameleonTagToFrequency(card.tag);
  if (slot.type(side) != TagType.unknown) {
    final previous = slot.name(side);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(localizations.replace_card_title),
        content: Text(
          localizations.replace_card_body(
            previous.isEmpty
                ? chameleonTagToString(slot.type(side), localizations)
                : previous,
            slot.index + 1,
            card.name.isEmpty ? localizations.no_name : card.name,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(localizations.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(localizations.replace),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
  }

  // A deep link must not switch pages in the middle of a write.
  appState.writeInProgress = true;
  try {
    await controller.writeCard(
      card,
      slot.index,
      unnamed: localizations.no_name,
    );
  } catch (e) {
    appState.log!.e(e);
    messenger.showSnackBar(
      SnackBar(content: Text(localizations.write_failed(e.toString()))),
    );
  } finally {
    appState.writeInProgress = false;
    appState.changesMade();
  }
}
