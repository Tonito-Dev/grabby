import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoActivityIndicator;
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/platform.dart';
import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../../models/media_info.dart';
import '../../services/download_manager.dart';
import '../../services/instagram.dart';
import '../../services/media_resolver.dart';
import '../theme/neu_theme.dart';
import '../widgets/common.dart';
import '../widgets/grab_button.dart';
import '../widgets/top_toast.dart';
import '../widgets/neu.dart';
import 'instagram_sign_in.dart';
import '../viewer/open_download.dart';
import '../../services/music/youtube_music.dart';
import 'playlist_screen.dart';

/// Opens the "New download" flow: a sheet on phones, a dialog on wide screens.
Future<void> showAddDownload(BuildContext context, DownloadManager manager, {String? url, bool preferAudio = false}) {
  // A YouTube playlist link (not a single video in a playlist) opens the
  // playlist, where every song can be played or downloaded.
  final listId = url == null ? null : YouTubeMusic.playlistIdIn(url);
  if (listId != null && url!.contains('/playlist')) return openPlaylist(context, manager, listId);
  final wide = MediaQuery.sizeOf(context).width >= 760;
  final body = AddDownloadView(manager: manager, initialUrl: url, asDialog: wide, preferAudio: preferAudio);
  if (wide) {
    return showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
          child: body,
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      child: body,
    ),
  );
}

class AddDownloadView extends StatefulWidget {
  const AddDownloadView({super.key, required this.manager, this.initialUrl, this.asDialog = false, this.preferAudio = false});

  /// Pre-select the best sound-only format (downloads started from Music).
  final bool preferAudio;

  final DownloadManager manager;
  final String? initialUrl;
  final bool asDialog;

  @override
  State<AddDownloadView> createState() => _AddDownloadViewState();
}

enum _Phase { idle, loading, ready, error }

class _AddDownloadViewState extends State<AddDownloadView> {
  late final TextEditingController _url = TextEditingController(text: widget.initialUrl ?? '');
  _Phase _phase = _Phase.idle;
  MediaInfo? _info;
  MediaFormat? _selected;
  String? _error;
  bool _starting = false;
  int _request = 0;
  bool _noYtdlpHint = false;
  bool _needsInstagram = false;

  @override
  void initState() {
    super.initState();
    if ((widget.initialUrl ?? '').isNotEmpty) {
      // Resolve after the first frame: FocusScope is not reachable in initState.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resolve();
      });
    }
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final link = extractUrl(data?.text);
    if (link == null) {
      if (mounted) showToast(context, 'No link found on the clipboard', icon: IconsaxPlusBroken.clipboard_close, iconColor: context.neu.warning);
      return;
    }
    _url.text = link;
    await _resolve();
  }

  Future<void> _resolve() async {
    final link = extractUrl(_url.text) ?? _url.text.trim();
    if (link.isEmpty) return;
    FocusScope.of(context).unfocus();
    final request = ++_request;
    setState(() {
      _phase = _Phase.loading;
      _error = null;
      _needsInstagram = false;
      _info = null;
      _selected = null;
    });
    try {
      final info = await widget.manager.resolver.resolve(link);
      final hint = Platforms.isDesktop &&
          MediaResolver.isYouTube(link) &&
          !await widget.manager.resolver.hasYtdlp;
      if (!mounted || request != _request) return;
      setState(() {
        _info = info;
        final photos = info.formats.where((f) => f.type == FormatType.image).toList();
        final hasVideo = info.formats.any((f) => f.type == FormatType.video);
        _selected = !hasVideo && photos.length > 1
            ? allPhotosFormat(photos)
            : (widget.preferAudio ? info.formats.where((f) => f.type == FormatType.audio && f.extension == 'm4a').firstOrNull : null) ??
                info.formats.firstWhere((f) => f.recommended, orElse: () => info.formats.first);
        _phase = _Phase.ready;
        _noYtdlpHint = hint;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _phase = _Phase.error;
        _error = _friendly(e);
        _needsInstagram = e is InstagramSignInRequired;
      });
    }
  }

  Future<void> _signInToInstagram() async {
    if (await signInToInstagram(context) && mounted) {
      showToast(context, 'Signed in to Instagram', icon: IconsaxPlusBroken.tick_circle, iconColor: context.neu.success);
      await _resolve();
    }
  }

  String _friendly(Object e) {
    final s = e.toString();
    if (e is FormatException) return e.message;
    if (s.contains('SocketException') || s.contains('Failed host lookup')) {
      return 'Could not reach the server. Check your connection.';
    }
    if (s.contains('VideoUnplayable') || s.contains('unavailable')) {
      return 'This video is unavailable or private.';
    }
    return s.replaceFirst(RegExp(r'^(Exception|HttpException): '), '');
  }

  Future<void> _download() async {
    final info = _info;
    final format = _selected;
    if (info == null || format == null || _starting) return;
    setState(() => _starting = true);
    final navigator = Navigator.of(context);
    final parent = navigator.context;
    try {
      final DownloadItem item;
      if (format.id == kAllPhotosId) {
        final photos = info.formats.where((f) => f.type == FormatType.image).toList();
        final items = [for (final p in photos) await widget.manager.add(info, p)];
        item = items.first;
      } else {
        item = await widget.manager.add(info, format);
      }
      HapticFeedback.mediumImpact();
      navigator.pop();
      if (parent.mounted) {
        showDownloadToast(
          parent,
          item,
          onOpen: () => openDownload(parent, widget.manager, item),
          onRetry: () => widget.manager.retry(item),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _starting = false;
          _phase = _Phase.error;
          _error = _friendly(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final neu = context.neu;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (!widget.asDialog) ...[const SizedBox(height: 10), const SheetGrabber()],
        Padding(
          padding: EdgeInsets.fromLTRB(22, widget.asDialog ? 22 : 18, 14, 4),
          child: Row(children: [
            Expanded(child: Text('New download', style: theme.textTheme.headlineSmall)),
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context),
              icon: Icon(IconsaxPlusBroken.close_circle, color: neu.textTertiary),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
          child: Row(children: [
            Expanded(
              child: NeuTextField(
                controller: _url,
                hint: 'Paste a link to a file or video',
                autofocus: (widget.initialUrl ?? '').isEmpty && Platforms.isDesktop,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _resolve(),
                prefix: Icon(IconsaxPlusBroken.link, size: 20, color: neu.accent),
                suffix: ListenableBuilder(
                  listenable: _url,
                  builder: (context, _) => _url.text.isEmpty
                      ? TextButton.icon(
                          onPressed: _paste,
                          icon: Icon(IconsaxPlusBroken.clipboard_text, size: 18, color: neu.accent),
                          label: Text('Paste', style: TextStyle(color: neu.accent, fontWeight: FontWeight.w600)),
                        )
                      : IconButton(
                          tooltip: 'Clear',
                          icon: Icon(IconsaxPlusBroken.close_circle, size: 18, color: neu.textTertiary),
                          onPressed: () {
                            _url.clear();
                            setState(() => _phase = _Phase.idle);
                          },
                        ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            NeuIconButton(
              icon: IconsaxPlusBroken.search_normal_1,
              size: 54,
              color: context.neu.accent,
              tooltip: 'Find formats',
              onPressed: _phase == _Phase.loading ? null : _resolve,
            ),
          ]),
        ),
        Flexible(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            child: switch (_phase) {
              _Phase.idle => const _IdleHint(key: ValueKey('idle')),
              _Phase.loading => const _Loading(key: ValueKey('loading')),
              _Phase.error => _needsInstagram
                  ? _InstagramCard(key: const ValueKey('instagram'), message: _error ?? '', onSignIn: _signInToInstagram)
                  : _ErrorCard(key: const ValueKey('error'), message: _error ?? '', onRetry: _resolve),
              _Phase.ready => _Result(
                  key: const ValueKey('ready'),
                  info: _info!,
                  selected: _selected,
                  noYtdlpHint: _noYtdlpHint,
                  onSelect: (f) => setState(() => _selected = f),
                ),
            },
          ),
        ),
        if (_phase == _Phase.ready)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: GrabButton(
              expand: true,
              showShortcut: false,
              busy: _starting,
              label: 'Download',
              trailing: _selected?.size != null ? formatBytes(_selected!.size!) : null,
              onPressed: _download,
            ),
          )
        else
          const SizedBox(height: 20),
      ]),
    );
  }
}

class _IdleHint extends StatelessWidget {
  const _IdleHint({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget chip(IconData icon, String label, Color color) => Column(children: [
          Neu(
            radius: 18,
            depth: 0.8,
            width: 58,
            height: 58,
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(height: 8),
          Text(label, style: theme.textTheme.labelMedium),
        ]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          for (final k in const [FileKind.video, FileKind.audio, FileKind.document, FileKind.archive])
            chip(k.icon, k.folder, k.color),
        ]),
        const SizedBox(height: 20),
        Text(
          'Works with YouTube, most video sites and direct file links. '
          'Files are sorted into folders by type.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
      ]),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CupertinoActivityIndicator(radius: 14),
          const SizedBox(height: 14),
          Text('Looking up the link…', style: Theme.of(context).textTheme.bodyMedium),
        ]),
      );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Neu(
        inset: true,
        radius: 20,
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          IconBadge(icon: IconsaxPlusBroken.danger, color: neu.danger, size: 40),
          const SizedBox(width: 14),
          Expanded(child: Text(message, style: Theme.of(context).textTheme.bodyMedium)),
          TextButton(onPressed: onRetry, child: Text('Retry', style: TextStyle(color: neu.accent))),
        ]),
      ),
    );
  }
}

/// Asks the user to sign in to Instagram, then resolves the link again.
class _InstagramCard extends StatelessWidget {
  const _InstagramCard({super.key, required this.message, required this.onSignIn});

  final String message;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Neu(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const IconBadge(icon: IconsaxPlusBroken.instagram, color: Color(0xFFE1306C), size: 40),
            const SizedBox(width: 14),
            Expanded(child: Text(message, style: theme.textTheme.bodyMedium)),
          ]),
          const SizedBox(height: 14),
          SizedBox(
            height: 46,
            child: FilledButton.icon(
              onPressed: onSignIn,
              icon: const Icon(IconsaxPlusBroken.login, size: 20),
              label: const Text('Sign in to Instagram'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'You sign in on instagram.com. You only need to do this once.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: neu.textTertiary),
          ),
        ]),
      ),
    );
  }
}

/// A pseudo-format meaning "download every photo in this post".
const kAllPhotosId = '__all_photos';

MediaFormat allPhotosFormat(List<MediaFormat> photos) => MediaFormat(
      id: kAllPhotosId,
      type: FormatType.image,
      label: 'All ${photos.length} photos',
      detail: 'Saved as separate files',
      extension: photos.first.extension,
      filename: photos.first.filename,
      recommended: true,
    );

class _Result extends StatelessWidget {
  const _Result({
    super.key,
    required this.info,
    required this.selected,
    required this.onSelect,
    required this.noYtdlpHint,
  });

  final MediaInfo info;
  final MediaFormat? selected;
  final ValueChanged<MediaFormat> onSelect;
  final bool noYtdlpHint;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    final videos = info.formats.where((f) => f.type == FormatType.video).toList();
    final audio = info.formats.where((f) => f.type == FormatType.audio).toList();
    final files = info.formats.where((f) => f.type == FormatType.file).toList();
    final photos = info.formats.where((f) => f.type == FormatType.image).toList();
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      physics: const BouncingScrollPhysics(),
      children: [
        Neu(
          radius: 24,
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            if (info.thumbnail != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  width: 124,
                  height: 70,
                  child: Stack(fit: StackFit.expand, children: [
                    Image.network(
                      info.thumbnail!,
                      fit: BoxFit.cover,
                      cacheWidth: (124 * dpr).round(),
                      errorBuilder: (_, _, _) => Container(color: neu.shadowDark),
                    ),
                    if (info.duration != null)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(formatDuration(info.duration!),
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                        ),
                      ),
                  ]),
                ),
              )
            else
              IconBadge(
                icon: files.isNotEmpty ? IconsaxPlusBroken.document_download : IconsaxPlusBroken.video_play,
                color: neu.accent,
                size: 56,
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(info.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  info.author ?? Uri.tryParse(info.sourceUrl)?.host ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ]),
            ),
          ]),
        ),
        if (noYtdlpHint) ...[
          const SizedBox(height: 14),
          Row(children: [
            Icon(IconsaxPlusBroken.info_circle, size: 16, color: neu.textTertiary),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Install yt-dlp and ffmpeg to unlock 1080p, 4K and more.',
                  style: theme.textTheme.bodySmall),
            ),
          ]),
        ],
        if (videos.isNotEmpty) ..._section(context, 'Video', videos, IconsaxPlusBroken.video),
        if (audio.isNotEmpty) ..._section(context, 'Music', audio, IconsaxPlusBroken.music),
        if (photos.isNotEmpty)
          ..._section(
            context,
            photos.length > 1 ? 'Photos · ${photos.length}' : 'Photo',
            [if (photos.length > 1) allPhotosFormat(photos), ...photos],
            IconsaxPlusBroken.gallery,
          ),
        if (files.isNotEmpty) ..._section(context, 'File', files, IconsaxPlusBroken.document_download),
      ],
    );
  }

  List<Widget> _section(BuildContext context, String title, List<MediaFormat> formats, IconData icon) => [
        const SizedBox(height: 20),
        SectionLabel(title),
        for (final f in formats) ...[
          _FormatOption(format: f, icon: icon, selected: f.id == selected?.id, onTap: () => onSelect(f)),
          const SizedBox(height: 12),
        ],
      ];
}

class _FormatOption extends StatelessWidget {
  const _FormatOption({
    required this.format,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final MediaFormat format;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    final color = switch (format.type) {
      FormatType.video => FileKind.video.color,
      FormatType.audio => FileKind.audio.color,
      FormatType.image => FileKind.image.color,
      FormatType.file => FileKind.fromFilename(format.filename).color,
    };
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Neu(
            key: ValueKey(selected),
            inset: selected,
            depth: selected ? 0.8 : 0.7,
            radius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              IconBadge(icon: icon, color: color, size: 38),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                      child: Text(format.label,
                          style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
                    ),
                    if (format.recommended) ...[
                      const SizedBox(width: 8),
                      Text('Recommended',
                          style: TextStyle(color: neu.accent, fontSize: 11.5, fontWeight: FontWeight.w600)),
                    ],
                  ]),
                  if ((format.detail ?? '').isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(format.detail!, style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ]),
              ),
              Text(
                format.size != null ? formatBytes(format.size!) : '',
                style: theme.textTheme.labelMedium,
              ),
              const SizedBox(width: 10),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: selected ? neu.accentGradient : null,
                  border: selected ? null : Border.all(color: neu.textTertiary.withValues(alpha: 0.6), width: 1.5),
                ),
                child: selected ? Icon(Icons.check_rounded, size: 15, color: neu.onAccent) : null,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
