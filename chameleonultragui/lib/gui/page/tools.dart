import 'package:chameleonultragui/gui/menu/tools/t55xx_block_editor.dart';
import 'package:chameleonultragui/generated/i18n/app_localizations.dart';
import 'package:chameleonultragui/gui/menu/tools/dictionary_download.dart';
import 'package:chameleonultragui/gui/menu/tools/hf_sniffing.dart';
import 'package:chameleonultragui/gui/menu/tools/gen4.dart';
import 'package:chameleonultragui/gui/menu/tools/lf_sniffing.dart';
import 'package:chameleonultragui/gui/menu/tools/t55xx_password_cleaner.dart';
import 'package:chameleonultragui/main.dart';
import 'package:chameleonultragui/gui/menu/tools/mifare_value_blocks.dart';
import 'package:chameleonultragui/gui/menu/tools/raw_commands.dart';
import 'package:material_ui/material_ui.dart';
import 'package:chameleonultragui/gui/component/section.dart';
import 'package:provider/provider.dart';

class ToolItem {
  final String name;
  final String description;
  final IconData icon;
  final bool isDeviceRequired;
  final bool showWipBadge;
  final bool fullScreen;
  final Widget? onPressed;

  ToolItem({
    required this.name,
    required this.description,
    required this.icon,
    this.isDeviceRequired = false,
    this.showWipBadge = false,
    this.fullScreen = false,
    this.onPressed,
  });
}

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key});

  @override
  ToolsPageState createState() => ToolsPageState();
}

class ToolsPageState extends State<ToolsPage> {
  @override
  Widget build(BuildContext context) {
    var appState = context.watch<ChameleonGUIState>();
    var localizations = AppLocalizations.of(context)!;

    final cardTools = <ToolItem>[
      ToolItem(
        name: localizations.live_value_blocks,
        description: localizations.value_block_tool_description,
        icon: Icons.exposure,
        isDeviceRequired: true,
        fullScreen: true,
        onPressed: const MifareValueBlocksTool(),
      ),
      ToolItem(
        name: localizations.mifare_classic_gen4,
        description: localizations.mifare_classic_gen4_description,
        icon: Icons.settings,
        onPressed: const Gen4Menu(),
        isDeviceRequired: true,
      ),
      ToolItem(
        name: localizations.t55xx_password_cleaner,
        description: localizations.t55xx_password_cleaner_description,
        icon: Icons.password,
        onPressed: const T55XXPasswordCleanerMenu(),
        isDeviceRequired: true,
      ),
      ToolItem(
        name: localizations.dictionary_download,
        description: localizations.dictionary_download_description,
        icon: Icons.key,
        onPressed: const DictionaryDownloadMenu(),
      ),
    ];

    final analysisTools = <ToolItem>[
      ToolItem(
        name: localizations.lf_sniffing,
        description: localizations.lf_sniffing_description,
        icon: Icons.graphic_eq,
        onPressed: const LfSniffingMenu(),
      ),
      ToolItem(
        name: localizations.hf_sniffing,
        description: localizations.hf_sniffing_description,
        icon: Icons.radar,
        onPressed: const HfSniffingMenu(),
      ),
      ToolItem(
        name: localizations.hf_auth_trace,
        description: localizations.hf_auth_description,
        icon: Icons.key,
        onPressed: const HfSniffingMenu(activeAuthentication: true),
      ),
    ];

    final advancedTools = <ToolItem>[
      ToolItem(
        name: localizations.t55xx_block_editor,
        description: localizations.t55xx_block_editor_description,
        icon: Icons.edit_note,
        onPressed: const T55xxBlockEditorMenu(),
        isDeviceRequired: true,
      ),
      ToolItem(
        name: localizations.raw_hf,
        description: localizations.raw_hf_description,
        icon: Icons.nfc,
        onPressed: const RawCommandsMenu(hf: true),
        isDeviceRequired: true,
      ),
      ToolItem(
        name: localizations.raw_device,
        description: localizations.raw_device_description,
        icon: Icons.terminal,
        onPressed: const RawCommandsMenu(),
        isDeviceRequired: true,
      ),
    ];

    void open(ToolItem tool) {
      if (tool.fullScreen) {
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => tool.onPressed!));
        return;
      }
      showDialog(
        barrierDismissible: tool.onPressed is! RawCommandsMenu,
        context: context,
        builder: (BuildContext context) => tool.onPressed!,
      );
    }

    Widget row(ToolItem tool) {
      final scheme = Theme.of(context).colorScheme;
      final disconnected =
          tool.isDeviceRequired && !appState.connector!.connected;
      final enabled = tool.onPressed != null && !disconnected;
      final notes = [
        if (tool.showWipBadge || tool.onPressed == null) localizations.wip,
        if (disconnected) localizations.device_required,
      ];

      return ListTile(
        enabled: enabled,
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
        leading: CircleAvatar(
          backgroundColor: enabled
              ? scheme.secondaryContainer
              : scheme.surfaceContainerHighest,
          foregroundColor: enabled
              ? scheme.onSecondaryContainer
              : scheme.onSurfaceVariant,
          child: Icon(tool.icon),
        ),
        title: Text(tool.name),
        subtitle: Text([...notes, tool.description].join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: enabled ? () => open(tool) : null,
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(localizations.tools)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Section(
                  title: localizations.section_card_tools,
                  children: [for (final tool in cardTools) row(tool)],
                ),
                Section(
                  title: localizations.section_analysis,
                  children: [for (final tool in analysisTools) row(tool)],
                ),
                Section(
                  children: [
                    ExpansionTile(
                      title: Text(localizations.advanced),
                      shape: const Border(),
                      collapsedShape: const Border(),
                      children: [for (final tool in advancedTools) row(tool)],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
