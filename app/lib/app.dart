import 'package:material_ui/material_ui.dart';

import 'services/download_manager.dart';
import 'services/settings_controller.dart';
import 'ui/screens/home_shell.dart';
import 'ui/theme/neu_theme.dart';

class GrabbyApp extends StatefulWidget {
  const GrabbyApp({super.key, required this.settings, required this.manager, required this.commands});

  final SettingsController settings;
  final DownloadManager manager;
  final ShellCommands commands;

  @override
  State<GrabbyApp> createState() => _GrabbyAppState();
}

class _GrabbyAppState extends State<GrabbyApp> {
  // Built once: theme objects are not recreated on every settings change.
  static final _light = buildTheme(Brightness.light);
  static final _dark = buildTheme(Brightness.dark);
  late ThemeMode _mode = widget.settings.themeMode;

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_onSettings);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettings);
    super.dispose();
  }

  void _onSettings() {
    final mode = widget.settings.themeMode;
    if (mode != _mode) setState(() => _mode = mode);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'grabby',
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      themeMode: _mode,
      themeAnimationDuration: const Duration(milliseconds: 350),
      home: HomeShell(
        manager: widget.manager,
        settings: widget.settings,
        commands: widget.commands,
      ),
    );
  }
}
