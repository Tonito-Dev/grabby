import 'dart:async';

import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../core/format.dart';
import '../../core/platform.dart';
import '../../services/download_manager.dart';
import '../../services/settings_controller.dart';
import '../theme/neu_theme.dart';
import '../widgets/common.dart';
import '../widgets/neu.dart';
import 'add_download_sheet.dart';
import 'downloads_screen.dart';
import 'library_screen.dart';
import 'settings_screen.dart';

/// Requests from outside the widget tree (tray menu, share sheet, extension).
class ShellCommands {
  final StreamController<String?> _addRequests = StreamController.broadcast();

  /// Opens the add sheet, optionally pre-filled with [url].
  void requestAdd([String? url]) => _addRequests.add(url);
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.manager, required this.settings, required this.commands});

  final DownloadManager manager;
  final SettingsController settings;
  final ShellCommands commands;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tab = 0;
  String? _lastClipboard;
  StreamSubscription<String?>? _addSub;
  StreamSubscription<List<SharedMediaFile>>? _shareSub;
  StreamSubscription? _finishedSub;

  DownloadManager get m => widget.manager;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _addSub = widget.commands._addRequests.stream.listen((url) {
      if (mounted) showAddDownload(context, m, url: url);
    });
    _finishedSub = m.finished.listen((item) {
      if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
      showToast(
        context,
        item.error == null ? 'Downloaded "${item.title}"' : 'Failed: ${item.title}',
      );
    });
    if (Platforms.isMobile) _listenForShares();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _firstRun();
      _checkClipboard();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _addSub?.cancel();
    _shareSub?.cancel();
    _finishedSub?.cancel();
    super.dispose();
  }

  /// Asks for notification permission once, so background progress shows.
  Future<void> _firstRun() async {
    if (widget.settings.onboarded) return;
    widget.settings.onboarded = true;
    if (Platforms.isMobile && widget.settings.notifications) {
      await m.requestNotificationPermission();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkClipboard();
  }

  /// Links shared from other apps (YouTube's Share → grabby, like Snaptube).
  void _listenForShares() {
    void handle(List<SharedMediaFile> files) {
      for (final f in files) {
        final link = extractUrl(f.path) ?? extractUrl(f.message);
        if (link != null) {
          widget.commands.requestAdd(link);
          break;
        }
      }
    }

    final intent = ReceiveSharingIntent.instance;
    _shareSub = intent.getMediaStream().listen(handle, onError: (_) {});
    intent.getInitialMedia().then((files) {
      handle(files);
      intent.reset();
    }).catchError((_) {});
  }

  /// Offers to download a link the user just copied.
  Future<void> _checkClipboard() async {
    if (!widget.settings.clipboardWatch || Platforms.isIOS) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final link = extractUrl(data?.text);
      if (link == null || link == _lastClipboard) return;
      final first = _lastClipboard == null;
      _lastClipboard = link;
      // Ignore whatever was on the clipboard before launch on desktop.
      if (first && Platforms.isDesktop) return;
      if (m.isDownloading(link) || !mounted) return;
      final host = Uri.tryParse(link)?.host.replaceFirst('www.', '') ?? 'link';
      showToast(context, 'Copied link from $host', actionLabel: 'Download', onAction: () {
        showAddDownload(context, m, url: link);
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final pages = [
      DownloadsScreen(key: const PageStorageKey('downloads'), manager: m, compact: !wide),
      LibraryScreen(key: const PageStorageKey('library'), manager: m, compact: !wide),
      SettingsScreen(key: const PageStorageKey('settings'), settings: widget.settings, manager: m, compact: !wide),
    ];
    final page = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.015), end: Offset.zero).animate(anim),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(_tab), child: pages[_tab]),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => showAddDownload(context, m),
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () => showAddDownload(context, m),
        const SingleActivator(LogicalKeyboardKey.keyV, control: true, shift: true): _pasteAndAdd,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: wide
                ? Row(children: [
                    _Sidebar(
                      tab: _tab,
                      manager: m,
                      onTab: (i) => setState(() => _tab = i),
                    ),
                    Expanded(child: page),
                  ])
                : Stack(children: [
                    Positioned.fill(child: page),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _TabBar(
                        tab: _tab,
                        manager: m,
                        onTab: (i) => setState(() => _tab = i),
                        onAdd: () => showAddDownload(context, m),
                      ),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }

  Future<void> _pasteAndAdd() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (mounted) showAddDownload(context, m, url: extractUrl(data?.text));
  }
}

const _tabs = [
  (IconsaxPlusBroken.import_2, 'Downloads'),
  (IconsaxPlusBroken.folder_2, 'Library'),
  (IconsaxPlusBroken.setting_2, 'Settings'),
];

/// Desktop and tablet navigation.
class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.tab, required this.manager, required this.onTab});

  final int tab;
  final DownloadManager manager;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 4, 22),
      child: Neu(
        width: 248,
        radius: 30,
        depth: 1.1,
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Neu(
              radius: 14,
              depth: 0.6,
              padding: const EdgeInsets.all(5),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset('assets/images/logo.png', width: 32, height: 32, cacheWidth: 96),
              ),
            ),
            const SizedBox(width: 12),
            Text('grabby', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 30),
          NeuButton(
            accent: true,
            onPressed: () => showAddDownload(context, manager),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(IconsaxPlusBroken.add, size: 20),
              SizedBox(width: 8),
              Text('New download'),
            ]),
          ),
          const SizedBox(height: 26),
          for (var i = 0; i < _tabs.length; i++) ...[
            _SideItem(
              icon: _tabs[i].$1,
              label: _tabs[i].$2,
              selected: tab == i,
              onTap: () => onTab(i),
              badge: i == 0 ? _ActiveBadge(manager: manager) : null,
            ),
            const SizedBox(height: 10),
          ],
          const Spacer(),
          _SpeedFooter(manager: manager),
          const SizedBox(height: 10),
          Text('Ctrl+N new  ·  Ctrl+Shift+V paste',
              textAlign: TextAlign.center, style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 0.2)),
        ]),
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({required this.icon, required this.label, required this.selected, required this.onTap, this.badge});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return NeuButton(
      selected: selected,
      depth: selected ? 0 : 0.0001,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onPressed: onTap,
      child: Row(children: [
        Icon(icon, size: 21, color: selected ? neu.accent : neu.textSecondary),
        const SizedBox(width: 14),
        Expanded(
          child: Text(label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? neu.textPrimary : neu.textSecondary,
              )),
        ),
        ?badge,
      ]),
    );
  }
}

class _ActiveBadge extends StatelessWidget {
  const _ActiveBadge({required this.manager});
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TransferStats>(
        valueListenable: manager.stats,
        builder: (context, s, _) => s.active == 0
            ? const SizedBox.shrink()
            : Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  gradient: context.neu.accentGradient,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('${s.active}',
                    style: TextStyle(color: context.neu.onAccent, fontSize: 11.5, fontWeight: FontWeight.w700)),
              ),
      );
}

class _SpeedFooter extends StatelessWidget {
  const _SpeedFooter({required this.manager});
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    return ValueListenableBuilder<TransferStats>(
      valueListenable: manager.stats,
      builder: (context, s, _) => Neu(
        inset: true,
        radius: 18,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          IconBadge(
            icon: s.active > 0 ? IconsaxPlusBroken.flash_1 : IconsaxPlusBroken.tick_circle,
            color: s.active > 0 ? neu.accent : neu.success,
            size: 36,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.active > 0 ? formatSpeed(s.speed) : 'Idle',
                  style: theme.textTheme.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              Text(s.active > 0 ? '${s.active} active' : 'Running in background',
                  style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Floating phone tab bar with a raised download button in the middle.
class _TabBar extends StatelessWidget {
  const _TabBar({required this.tab, required this.manager, required this.onTab, required this.onAdd});

  final int tab;
  final DownloadManager manager;
  final ValueChanged<int> onTab;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final bottom = MediaQuery.paddingOf(context).bottom;
    Widget item(int i) {
      final selected = tab == i;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (!selected) HapticFeedback.selectionClick();
            onTab(i);
          },
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              Icon(_tabs[i].$1, size: 24, color: selected ? neu.accent : neu.textTertiary),
              if (i == 0)
                Positioned(
                  right: -6,
                  top: -4,
                  child: ValueListenableBuilder<TransferStats>(
                    valueListenable: manager.stats,
                    builder: (context, s, _) => s.active == 0
                        ? const SizedBox.shrink()
                        : Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              gradient: neu.accentGradient,
                              shape: BoxShape.circle,
                              border: Border.all(color: neu.surface, width: 1.5),
                            ),
                          ),
                  ),
                ),
            ]),
            const SizedBox(height: 5),
            Text(_tabs[i].$2,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? neu.accent : neu.textTertiary,
                )),
          ]),
        ),
      );
    }

    // iOS-style: a floating pill of tabs, with the main action beside it.
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom > 0 ? bottom : 16),
      child: Row(children: [
        Expanded(
          child: Neu(
            height: 68,
            radius: 34,
            depth: 1.1,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(children: [item(0), item(1), item(2)]),
          ),
        ),
        const SizedBox(width: 14),
        Neu(
          circle: true,
          depth: 1.1,
          padding: const EdgeInsets.all(5),
          child: NeuIconButton(
            icon: IconsaxPlusBroken.add,
            size: 58,
            iconSize: 28,
            accent: true,
            tooltip: 'New download',
            onPressed: onAdd,
          ),
        ),
      ]),
    );
  }
}
