// Renders the phone layout to PNGs for design review.
//   flutter test tool/phone_screens_test.dart
// Output: build/screens/phone-*.png
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/models/download_item.dart';
import 'package:grabby/services/download_manager.dart';
import 'package:grabby/services/settings_controller.dart';
import 'package:grabby/ui/screens/home_shell.dart';
import 'package:grabby/ui/theme/neu_theme.dart';
import 'package:grabby/ui/widgets/top_toast.dart';
import 'package:material_ui/material_ui.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

List<DownloadItem> _sample() {
  final now = DateTime.now();
  DownloadItem d(String id, String name, DownloadStatus s, int total, double frac,
          {double speed = 0, Duration? eta, String? error, int ago = 0}) =>
      DownloadItem(
        id: id,
        url: 'https://example.com/$name',
        sourceUrl: 'https://example.com/$name',
        title: name,
        filename: name,
        engine: EngineKind.native,
        createdAt: now.subtract(Duration(minutes: ago)),
        status: s,
        total: total,
        received: (total * frac).round(),
        speed: speed,
        eta: eta,
        error: error,
        completedAt: s == DownloadStatus.completed ? now.subtract(Duration(minutes: ago)) : null,
      );
  const mb = 1024 * 1024;
  return [
    d('1', 'ubuntu-24.04-desktop.iso', DownloadStatus.running, 5900 * mb, 0.62,
        speed: 8.4 * mb, eta: const Duration(minutes: 4, seconds: 12)),
    d('2', 'Lofi beats - study mix.mp3', DownloadStatus.running, 96 * mb, 0.31,
        speed: 2.1 * mb, eta: const Duration(seconds: 32), ago: 1),
    d('3', 'project-assets.zip', DownloadStatus.paused, 812 * mb, 0.44, ago: 3),
    d('4', 'Annual report 2026.pdf', DownloadStatus.completed, 6 * mb, 1, ago: 12),
    d('5', 'Product launch keynote.mp4', DownloadStatus.completed, 1400 * mb, 1, ago: 60),
    d('6', 'setup-tools.dmg', DownloadStatus.failed, 220 * mb, 0.1, error: 'Server stopped responding', ago: 90),
  ];
}

void main() {
  testWidgets('phone screens', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    await tester.runAsync(_loadFonts);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    tester.view.padding = const FakeViewPadding(top: 63, bottom: 63);
    addTearDown(tester.view.reset);

    final settings = (await tester.runAsync(SettingsController.load))!
      ..onboarded = true
      ..clipboardWatch = false;
    // ignore: invalid_use_of_visible_for_testing_member
    final manager = DownloadManager.preview(settings, _sample());
    final key = GlobalKey();

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: tester.view.devicePixelRatio);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/screens/phone-$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    for (final dark in [false, true]) {
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(dark ? Brightness.dark : Brightness.light),
          home: HomeShell(manager: manager, settings: settings, commands: ShellCommands()),
        ),
      ));
      final suffix = dark ? '-dark' : '';
      await shot('downloads$suffix');

      // Top toasts: live progress, finished, and a plain message.
      final ctx = tester.element(find.byType(HomeShell));
      showDownloadToast(ctx, manager.items[0], onOpen: () {}, onRetry: () {});
      await shot('toast-progress$suffix');
      showDownloadToast(ctx, manager.items[3], onOpen: () {}, onRetry: () {});
      await shot('toast-done$suffix');
      showTopToast(ctx, 'Copied link from youtube.com', actionLabel: 'Download', onAction: () {});
      await shot('toast-message$suffix');
      TopToast.dismiss();
      await tester.pump(const Duration(seconds: 1));
      if (dark) continue;
      await tester.tap(find.text('Library').last);
      await shot('library');
      await tester.tap(find.text('Settings').last);
      await shot('settings');
      await tester.tap(find.text('Downloads').last);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('New download').last);
      await shot('add');
      await tester.tapAt(const Offset(200, 120));
      await tester.pump(const Duration(milliseconds: 600));
    }
    // Desktop layout, for comparison.
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    for (final dark in [false, true]) {
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(dark ? Brightness.dark : Brightness.light),
          home: HomeShell(manager: manager, settings: settings, commands: ShellCommands()),
        ),
      ));
      await shot(dark ? 'desktop-dark' : 'desktop');
    }

    await tester.pumpWidget(const SizedBox());
    manager.stats.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
}
