import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/platform.dart';
import 'services/desktop_shell.dart';
import 'services/download_manager.dart';
import 'services/extension_server.dart';
import 'services/settings_controller.dart';
import 'ui/screens/home_shell.dart';
import 'services/music/music_player.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // grabby spends most of its life in the background: keep the decoded
  // image cache small (it only ever holds thumbnails).
  PaintingBinding.instance.imageCache
    ..maximumSize = 100
    ..maximumSizeBytes = 24 << 20;

  final startHidden = args.contains('--hidden') || args.contains('--background');
  final settings = await SettingsController.load();
  final manager = await DownloadManager.create(settings);
  await Music.init();
  final commands = ShellCommands();

  if (Platforms.isDesktop) {
    final shell = DesktopShell(manager: manager, settings: settings)
      ..onNewDownload = commands.requestAdd;
    await shell.init(startHidden: startHidden);

    final server = ExtensionServer(manager);
    Future<void> syncServer() =>
        settings.extensionServer ? server.start() : server.stop();
    settings.addListener(syncServer);
    await syncServer();
  }

  runApp(GrabbyApp(settings: settings, manager: manager, commands: commands));
}
