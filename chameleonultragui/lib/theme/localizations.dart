import 'package:chameleonultragui/generated/i18n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The app's strings plus material_ui's own. The list generated in
/// [AppLocalizations] only covers the Material widgets built into Flutter.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];
