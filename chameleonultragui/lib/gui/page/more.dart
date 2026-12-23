import 'package:chameleonultragui/generated/i18n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A destination that does not fit in the bottom bar of a phone.
class MoreEntry {
  const MoreEntry(this.index, this.icon, this.label, {required this.enabled});

  final int index;
  final IconData icon;
  final String label;
  final bool enabled;
}

class MorePage extends StatelessWidget {
  const MorePage({super.key, required this.entries, required this.onSelected});

  final List<MoreEntry> entries;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(title: Text(localizations.nav_more)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 4,
                  ),
                  enabled: entry.enabled,
                  leading: Icon(entry.icon),
                  title: Text(entry.label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => onSelected(entry.index),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
