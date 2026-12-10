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
  // Themes are rebuilt only when the accent changes, not on every setting.
  late ThemeMode _mode = widget.settings.themeMode;
  late Color _seed = widget.settings.accentSeed;
  late ThemeData _light = buildTheme(Brightness.light, seed: _seed);
  late ThemeData _dark = buildTheme(Brightness.dark, seed: _seed);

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
    final seed = widget.settings.accentSeed;
    if (mode == _mode && seed == _seed) return;
    setState(() {
      _mode = mode;
      if (seed != _seed) {
        _seed = seed;
        _light = buildTheme(Brightness.light, seed: seed);
        _dark = buildTheme(Brightness.dark, seed: seed);
      }
    });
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
