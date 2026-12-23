import 'package:chameleonultragui/generated/i18n/app_localizations.dart';
import 'package:chameleonultragui/gui/component/error_page.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/services/device_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Shown when the device stopped answering: retry, or give up and disconnect.
class DeviceError extends StatelessWidget {
  const DeviceError({super.key, required this.controller});

  final DeviceController controller;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;

    return Column(
      children: [
        Expanded(child: ErrorPage(errorMessage: controller.error.toString())),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: () =>
                    context.read<ChameleonGUIState>().disconnect(manual: true),
                child: Text(localizations.disconnect),
              ),
              FilledButton.icon(
                onPressed: controller.refresh,
                icon: const Icon(Icons.refresh),
                label: Text(
                  MaterialLocalizations.of(context)
                      .refreshIndicatorSemanticLabel,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
