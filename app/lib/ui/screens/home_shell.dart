import 'dart:async';
import 'dart:math' as math;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:window_manager/window_manager.dart' show DragToMoveArea;

import '../../core/format.dart';
import '../../core/platform.dart';
import '../../services/download_manager.dart';
import '../../services/settings_controller.dart';
import '../theme/neu_theme.dart';
import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../widgets/brand.dart';
import '../widgets/common.dart';
import '../widgets/grab_button.dart';
import '../widgets/file_icons.dart';
import '../widgets/glass.dart';
import '../widgets/neu.dart';
import '../widgets/top_toast.dart';
import 'add_download_sheet.dart';
import 'downloads_screen.dart';
import 'library_screen.dart';
import 'settings_screen.dart';
import '../viewer/open_download.dart';
import '../../services/music/lyrics.dart';
import '../../services/music/music_player.dart';
import '../viewer/now_playing_screen.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_download.dart';
import 'music_screen.dart';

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
  double _dir = 1; // +1 moving right, -1 moving left
  FileKind? _category;
  String? _lastClipboard;
  StreamSubscription<String?>? _addSub;
  StreamSubscription<List<SharedMediaFile>>? _shareSub;
  StreamSubscription? _finishedSub;
  StreamSubscription? _tapSub;
  StreamSubscription? _musicSub;

  DownloadManager get m => widget.manager;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _addSub = widget.commands._addRequests.stream.listen((url) {
      if (mounted) showAddDownload(context, m, url: url);
    });
    _finishedSub = m.finished.listen((item) {
      // Finished songs and music videos keep their lyrics for offline use.
      keepLyricsFor(item);
      if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
      // The toast that started this download already shows the result.
      if (item.status == DownloadStatus.canceled || TopToast.isShowing(item.id)) return;
      showDownloadToast(context, item, onOpen: () => openDownload(context, m, item), onRetry: () => m.retry(item));
    });
    downloadLink = (context, url) => showAddDownload(context, m, url: url, preferAudio: true);
    songDownloads = m;
    moreDownloadOptions = (context, url) => showAddDownload(context, m, url: url);
    // Downloaded songs play from the phone instead of streaming.
    Music.player?.localFile = songLocalFile;
    LyricsService.aliasFor = songLyricsKey;
    LyricsService.isDownloaded = songIsDownloaded;
    _musicSub = Music.player?.errors.stream.listen((message) {
      if (mounted) showToast(context, message, icon: IconsaxPlusBroken.music, iconColor: context.neu.warning);
    });
    _tapSub = m.notificationTaps.listen((item) {
      if (mounted) openDownload(context, m, item);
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
    _tapSub?.cancel();
    _musicSub?.cancel();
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
      showToast(context, 'Copied link from $host', icon: IconsaxPlusBroken.link_21, actionLabel: 'Download', onAction: () {
        showAddDownload(context, m, url: link);
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final pages = [
      DownloadsScreen(
        key: const PageStorageKey('downloads'),
        manager: m,
        compact: !wide,
        category: _category,
        onCategory: (c) => setState(() => _category = c),
      ),
      if (Music.supported) MusicScreen(key: const PageStorageKey('music'), manager: m, compact: !wide),
      LibraryScreen(key: const PageStorageKey('library'), manager: m, compact: !wide),
      SettingsScreen(key: const PageStorageKey('settings'), settings: widget.settings, manager: m, compact: !wide),
    ];
    // Pages slide in from the side of the tab you moved to.
    final page = AnimatedSwitcher(
      duration: const Duration(milliseconds: 340),
      reverseDuration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) {
        final incoming = child.key == ValueKey(_tab);
        final dx = (incoming ? 0.06 : -0.06) * _dir;
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(begin: Offset(dx, 0), end: Offset.zero).animate(anim),
            child: ScaleTransition(scale: Tween(begin: 0.985, end: 1.0).animate(anim), child: child),
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey(_tab), child: pages[_tab]),
    );

    return _MacTitleBarSpace(
      child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => showAddDownload(context, m),
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () => showAddDownload(context, m),
        const SingleActivator(LogicalKeyboardKey.keyV, control: true, shift: true): _pasteAndAdd,
      },
      child: Focus(
        autofocus: true,
        child: AmbientBackground(
          child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            bottom: false,
            child: wide
                ? Row(children: [
                    _Sidebar(
                      tab: _tab,
                      manager: m,
                      category: _category,
                      onTab: (i) => setState(() {
                        _tab = i;
                        if (i == 0) _category = null;
                      }),
                      onCategory: (c) => setState(() {
                        _tab = 0;
                        _category = c;
                      }),
                    ),
                    Expanded(
                      child: Column(children: [
                        Expanded(child: page),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 22, 18),
                          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: const MiniPlayer())),
                        ),
                      ]),
                    ),
                  ])
                : MusicActive(builder: (context, music) => Stack(children: [
                    Positioned.fill(child: BottomInset(extra: music ? kMiniPlayerSpace : 0, child: page)),
                    // Floats just above the tab bar.
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: _tabBarBottom(context) + 66 + 10,
                      child: const MiniPlayer(),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _TabBar(
                        tab: _tab,
                        manager: m,
                        onTab: (i) => setState(() {
                          _dir = i >= _tab ? 1 : -1;
                          _tab = i;
                        }),
                        onAdd: () => showAddDownload(context, m),
                      ),
                    ),
                  ])),
          ),
        ),
        ),
      ),
    ),
    );
  }

  double _tabBarBottom(BuildContext context) {
    final b = MediaQuery.paddingOf(context).bottom;
    return b > 0 ? b : 16;
  }

  Future<void> _pasteAndAdd() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (mounted) showAddDownload(context, m, url: extractUrl(data?.text));
  }
}

/// macOS: the title bar is hidden (see MainFlutterWindow.swift), so the
/// window buttons float over the app. This keeps content clear of them
/// and makes the strip at the top drag the window.
class _MacTitleBarSpace extends StatelessWidget {
  const _MacTitleBarSpace({required this.child});
  final Widget child;

  static const _height = 28.0;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || !Platform.isMacOS) return child;
    final mq = MediaQuery.of(context);
    return Stack(children: [
      MediaQuery(
        data: mq.copyWith(padding: mq.padding.copyWith(top: mq.padding.top + _height)),
        child: child,
      ),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: _height,
        child: DragToMoveArea(child: const SizedBox.expand()),
      ),
    ]);
  }
}

final _tabs = [
  (IconsaxPlusBroken.import_2, 'Downloads'),
  if (Music.supported) (IconsaxPlusBroken.music_play, 'Discover'),
  (IconsaxPlusBroken.folder_2, 'Library'),
  (IconsaxPlusBroken.setting_2, 'Settings'),
];

/// Desktop and tablet navigation.
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.tab,
    required this.manager,
    required this.category,
    required this.onTab,
    required this.onCategory,
  });

  final int tab;
  final DownloadManager manager;
  final FileKind? category;
  final ValueChanged<int> onTab;
  final ValueChanged<FileKind?> onCategory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 4, 22),
      child: Glass(
        width: 248,
        radius: 30,
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const GrabbyLogo(),
          ]),
          const SizedBox(height: 30),
          GrabButton(onPressed: () => showAddDownload(context, manager)),
          const SizedBox(height: 26),
          for (var i = 0; i < _tabs.length; i++) ...[
            _SideItem(
              icon: _tabs[i].$1,
              label: _tabs[i].$2,
              selected: tab == i && (i != 0 || category == null),
              onTap: () => onTab(i),
              badge: i == 0 ? _ActiveBadge(manager: manager) : null,
            ),
            // Category tree under Downloads, like IDM.
            if (i == 0) _CategoryTree(manager: manager, selected: tab == 0 ? category : null, onSelect: onCategory),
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

class _CategoryTree extends StatelessWidget {
  const _CategoryTree({required this.manager, required this.selected, required this.onSelect});

  final DownloadManager manager;
  final FileKind? selected;
  final ValueChanged<FileKind> onSelect;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final counts = <FileKind, int>{};
        for (final i in manager.items) {
          counts[i.kind] = (counts[i.kind] ?? 0) + 1;
        }
        return Padding(
          padding: const EdgeInsets.only(left: 22, top: 6),
          child: Container(
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: neu.shadowDark.withValues(alpha: 0.7), width: 1)),
            ),
            child: Column(children: [
              for (final k in FileKind.values)
                _TreeRow(
                  kind: k,
                  count: counts[k] ?? 0,
                  selected: selected == k,
                  onTap: () => onSelect(k),
                ),
            ]),
          ),
        );
      },
    );
  }
}

class _TreeRow extends StatelessWidget {
  const _TreeRow({required this.kind, required this.count, required this.selected, required this.onTap});

  final FileKind kind;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.symmetric(vertical: 1),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? neu.accent.withValues(alpha: 0.10) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [
          FolderIcon(color: kind.color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(kind.folder,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? neu.textPrimary : neu.textSecondary,
                )),
          ),
          if (count > 0)
            Text('$count',
                style: TextStyle(fontSize: 12, color: neu.textTertiary, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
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
      builder: (context, s, _) => Glass.frosted(
        radius: 18,
        shadow: false,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          IconBadge(
            icon: s.active == 0
                ? IconsaxPlusBroken.tick_circle
                : (s.allPaused ? IconsaxPlusBroken.pause_circle : IconsaxPlusBroken.import_1),
            color: s.active == 0 ? neu.success : (s.allPaused ? neu.warning : neu.accent),
            size: 36,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.active == 0 ? 'Idle' : (s.allPaused ? 'Paused' : formatSpeed(s.speed)),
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
class _TabBar extends StatefulWidget {
  const _TabBar({required this.tab, required this.manager, required this.onTab, required this.onAdd});

  final int tab;
  final DownloadManager manager;
  final ValueChanged<int> onTab;
  final VoidCallback onAdd;

  @override
  State<_TabBar> createState() => _TabBarState();
}

class _TabBarState extends State<_TabBar> with SingleTickerProviderStateMixin {
  // Moves the glass lens between tabs; it stretches mid-way like a drop.
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    value: 1,
  );
  late double _from = widget.tab.toDouble();
  late double _to = widget.tab.toDouble();
  bool _addDown = false;

  static const _spring = Cubic(0.3, 1.35, 0.55, 1);

  @override
  void didUpdateWidget(_TabBar old) {
    super.didUpdateWidget(old);
    if (old.tab != widget.tab) {
      _from = _position;
      _to = widget.tab.toDouble();
      _move.forward(from: 0);
    }
  }

  double get _position => _from + (_to - _from) * _spring.transform(_move.value);

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final bottom = MediaQuery.paddingOf(context).bottom;

    Widget item(int i) {
      final selected = widget.tab == i;
      final color = selected ? neu.accent : neu.textTertiary;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: _tabs[i].$2,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (!selected) HapticFeedback.selectionClick();
              widget.onTab(i);
            },
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Stack(clipBehavior: Clip.none, children: [
                // Pops when the tab becomes selected.
                TweenAnimationBuilder<double>(
                  key: ValueKey(selected),
                  tween: Tween(begin: selected ? 0.75 : 1.0, end: 1.0),
                  duration: const Duration(milliseconds: 460),
                  curve: selected ? Curves.elasticOut : Curves.easeOut,
                  builder: (context, v, child) => Transform.scale(scale: v, child: child),
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: color),
                    duration: const Duration(milliseconds: 240),
                    builder: (context, c, _) => Icon(_tabs[i].$1, size: 24, color: c),
                  ),
                ),
                if (i == 0)
                  Positioned(
                    right: -6,
                    top: -4,
                    child: ValueListenableBuilder<TransferStats>(
                      valueListenable: widget.manager.stats,
                      builder: (context, s, _) => AnimatedScale(
                        scale: s.active == 0 ? 0 : 1,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutBack,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: neu.accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: neu.background, width: 1.5),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 5),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 240),
                style: TextStyle(
                  fontFamily: 'Geist',
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: color,
                ),
                child: Text(_tabs[i].$2),
              ),
            ]),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom > 0 ? bottom : 16),
      child: Row(children: [
        Expanded(
          child: Glass(
            height: 66,
            radius: 33,
            padding: const EdgeInsets.all(5),
            child: LayoutBuilder(builder: (context, c) {
              final w = c.maxWidth / _tabs.length;
              return Stack(children: [
                AnimatedBuilder(
                  animation: _move,
                  builder: (context, _) {
                    final t = _move.value;
                    // Stretch while travelling, back to round at rest.
                    final stretch = 1 + 0.38 * (t < 1 ? math.sin(math.pi * t) : 0) * (_to - _from).abs().clamp(0, 1);
                    final lensW = w * stretch;
                    final left = _position * w - (lensW - w) / 2;
                    return Positioned(
                      left: left,
                      top: 0,
                      bottom: 0,
                      width: lensW,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          color: neu.isDark ? Colors.white.withValues(alpha: 0.11) : Colors.white.withValues(alpha: 0.8),
                          border: Border.all(
                            color: neu.isDark ? Colors.white.withValues(alpha: 0.12) : Colors.white,
                            width: 0.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: neu.isDark ? 0.25 : 0.06),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                Row(children: [for (var i = 0; i < _tabs.length; i++) item(i)]),
              ]);
            }),
          ),
        ),
        const SizedBox(width: 12),
        Tooltip(
          message: 'New download',
          child: GestureDetector(
            onTapDown: (_) => setState(() => _addDown = true),
            onTapCancel: () => setState(() => _addDown = false),
            onTapUp: (_) {
              setState(() => _addDown = false);
              HapticFeedback.lightImpact();
              widget.onAdd();
            },
            child: AnimatedScale(
              scale: _addDown ? 0.9 : 1,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              child: Glass(
                circle: true,
                width: 66,
                height: 66,
                child: Center(
                  child: Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: neu.accent,
                      boxShadow: [
                        BoxShadow(
                          color: neu.accent.withValues(alpha: _addDown ? 0.2 : 0.35),
                          blurRadius: _addDown ? 6 : 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(IconsaxPlusBroken.arrow_down, size: 24, color: neu.onAccent),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
