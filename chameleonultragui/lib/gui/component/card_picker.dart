import 'package:chameleonultragui/generated/i18n/app_localizations.dart';
import 'package:chameleonultragui/helpers/definitions.dart';
import 'package:chameleonultragui/helpers/general.dart';
import 'package:chameleonultragui/services/slot_writer.dart';
import 'package:chameleonultragui/sharedprefsprovider.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the user choose a saved card. By default only those that can be
/// loaded into a slot are offered.
Future<CardSave?> showCardPicker(
  BuildContext context,
  List<CardSave> cards, {
  bool Function(TagType) offer = SlotWriter.canWrite,
}) => showModalBottomSheet<CardSave>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _CardPicker(cards: cards, offer: offer),
);

class _CardPicker extends StatefulWidget {
  const _CardPicker({required this.cards, required this.offer});

  final List<CardSave> cards;
  final bool Function(TagType) offer;

  @override
  State<_CardPicker> createState() => _CardPickerState();
}

class _CardPickerState extends State<_CardPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    final query = _query.toLowerCase();
    final matches =
        widget.cards
            .where(
              (card) =>
                  widget.offer(card.tag) &&
                  (card.name.toLowerCase().contains(query) ||
                      chameleonTagToString(
                        card.tag,
                        localizations,
                      ).toLowerCase().contains(query)),
            )
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: localizations.search_cards,
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(28)),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        localizations.no_saved_cards_hint,
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final card = matches[index];
                        return ListTile(
                          leading: Icon(
                            chameleonTagToFrequency(card.tag) == TagFrequency.hf
                                ? Icons.contactless
                                : Icons.sensors,
                            color: card.color,
                          ),
                          title: Text(
                            card.name.isEmpty
                                ? localizations.no_name
                                : card.name,
                          ),
                          subtitle: Text(
                            chameleonCardToString(card, localizations),
                          ),
                          onTap: () => Navigator.pop(context, card),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
