import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/download_item.dart';
import '../../services/download_manager.dart';
import '../widgets/common.dart';

/// Full-screen photo viewer: pinch or double-tap to zoom, swipe sideways
/// between photos, swipe down to close.
class ImageViewerScreen extends StatefulWidget {
  const ImageViewerScreen({super.key, required this.manager, required this.images, required this.index});

  final DownloadManager manager;
  final List<DownloadItem> images;
  final int index;

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  late final PageController _pages = PageController(initialPage: widget.index);
  late final ScrollController _strip = ScrollController();
  late int _index = widget.index;
  bool _chrome = true;
  bool _zoomed = false;
  double _drag = 0; // Swipe-down distance.

  DownloadItem get _item => widget.images[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerStrip(jump: true));
  }

  @override
  void dispose() {
    _pages.dispose();
    _strip.dispose();
    super.dispose();
  }

  static const _thumb = 52.0, _gap = 8.0;

  void _centerStrip({bool jump = false}) {
    if (!_strip.hasClients) return;
    final w = MediaQuery.sizeOf(context).width;
    final target = (_index * (_thumb + _gap) - w / 2 + _thumb / 2).clamp(0.0, _strip.position.maxScrollExtent);
    jump
        ? _strip.jumpTo(target)
        : _strip.animateTo(target, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  Future<void> _share() async {
    if (!await widget.manager.share(_item) && mounted) {
      showToast(context, 'Could not share this file.', icon: IconsaxPlusBroken.warning_2, iconColor: Colors.orange);
    }
  }

  void _onPage(int i) {
    HapticFeedback.selectionClick();
    setState(() {
      _index = i;
      _zoomed = false;
    });
    _centerStrip();
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final fade = (1 - (_drag.abs() / (h * 0.5))).clamp(0.0, 1.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _pages.nextPage(duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _pages.previousPage(duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic),
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black.withValues(alpha: fade),
            body: Stack(fit: StackFit.expand, children: [
              GestureDetector(
                onVerticalDragUpdate: _zoomed ? null : (d) => setState(() => _drag += d.delta.dy),
                onVerticalDragEnd: _zoomed
                    ? null
                    : (d) {
                        if (_drag.abs() > 120 || (d.primaryVelocity ?? 0).abs() > 900) {
                          Navigator.maybePop(context);
                        } else {
                          setState(() => _drag = 0);
                        }
                      },
                child: AnimatedContainer(
                  duration: _drag == 0 ? const Duration(milliseconds: 220) : Duration.zero,
                  curve: Curves.easeOutCubic,
                  transform: Matrix4.translationValues(0, _drag, 0)..scaleByDouble(1 - (1 - fade) * 0.15, 1 - (1 - fade) * 0.15, 1, 1),
                  transformAlignment: Alignment.center,
                  child: PageView.builder(
                    controller: _pages,
                    physics: _zoomed ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
                    onPageChanged: _onPage,
                    itemCount: widget.images.length,
                    itemBuilder: (context, i) => _ZoomableImage(
                      key: ValueKey(widget.images[i].id),
                      item: widget.images[i],
                      onTap: () => setState(() => _chrome = !_chrome),
                      onZoomChanged: (z) {
                        if (i == _index && z != _zoomed) setState(() => _zoomed = z);
                      },
                    ),
                  ),
                ),
              ),
              _chromeLayer(fade),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _chromeLayer(double fade) {
    final visible = _chrome && _drag == 0;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: Row(children: [
                _GlassIcon(icon: IconsaxPlusBroken.arrow_left, tooltip: 'Back', onTap: () => Navigator.maybePop(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_item.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (widget.images.length > 1) '${_index + 1} of ${widget.images.length}',
                        if (_item.total > 0) formatBytes(_item.total),
                        fileExtension(_item.filename).toUpperCase(),
                      ].join(' · '),
                      style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                    ),
                  ]),
                ),
                if (widget.manager.canShare) ...[
                  _GlassIcon(icon: IconsaxPlusBroken.export_3, tooltip: 'Share', onTap: _share),
                  const SizedBox(width: 8),
                ],
                _GlassIcon(
                  icon: IconsaxPlusBroken.more,
                  tooltip: 'More',
                  onTap: () => showActionSheet(
                    context,
                    title: _item.title,
                    subtitle: _item.filename,
                    actions: [SheetAction(IconsaxPlusBroken.export, 'Open with another app', () => widget.manager.openFile(_item))],
                  ),
                ),
              ]),
            ),
            const Spacer(),
            if (widget.images.length > 1)
              SizedBox(
                height: _thumb + 16,
                child: ListView.separated(
                  controller: _strip,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: widget.images.length,
                  separatorBuilder: (_, _) => const SizedBox(width: _gap),
                  itemBuilder: (context, i) {
                    final selected = i == _index;
                    final dpr = MediaQuery.devicePixelRatioOf(context);
                    return GestureDetector(
                      onTap: () => _pages.animateToPage(i, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: _thumb,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: selected ? Colors.white : Colors.transparent, width: 2),
                        ),
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: selected ? 1 : 0.55,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.file(
                              File(widget.images[i].filePath!),
                              fit: BoxFit.cover,
                              cacheWidth: (_thumb * dpr).round(),
                              errorBuilder: (_, _, _) => const ColoredBox(color: Colors.white10),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({super.key, required this.item, required this.onTap, required this.onZoomChanged});
  final DownloadItem item;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> with SingleTickerProviderStateMixin {
  final _t = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  Animation<Matrix4>? _tween;
  Offset _tapAt = Offset.zero;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() => _t.value = _tween!.value);
    _t.addListener(() => widget.onZoomChanged(_t.value.getMaxScaleOnAxis() > 1.01));
  }

  @override
  void dispose() {
    _anim.dispose();
    _t.dispose();
    super.dispose();
  }

  void _doubleTap() {
    HapticFeedback.lightImpact();
    final zoomed = _t.value.getMaxScaleOnAxis() > 1.01;
    const scale = 2.6;
    final end = zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(-_tapAt.dx * (scale - 1), -_tapAt.dy * (scale - 1), 0, 1)
          ..scaleByDouble(scale, scale, 1, 1));
    _tween = Matrix4Tween(begin: _t.value, end: end).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: (d) => _tapAt = d.localPosition,
      onDoubleTap: _doubleTap,
      child: InteractiveViewer(
        transformationController: _t,
        minScale: 1,
        maxScale: 6,
        child: SizedBox.expand(
          child: Image.file(
            File(widget.item.filePath!),
            fit: BoxFit.contain,
            // Decode at about twice the screen size: sharp when zoomed, light on memory.
            cacheWidth: (size.width * dpr * 2).round(),
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, sync) => AnimatedOpacity(
              opacity: frame == null && !sync ? 0 : 1,
              duration: const Duration(milliseconds: 200),
              child: child,
            ),
            errorBuilder: (_, _, _) => const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(IconsaxPlusBroken.gallery_slash, color: Colors.white54, size: 44),
                SizedBox(height: 12),
                Text('This image cannot be shown.', style: TextStyle(color: Colors.white70)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassIcon extends StatelessWidget {
  const _GlassIcon({required this.icon, required this.onTap, required this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: GestureDetector(
          onTap: onTap,
          child: ClipOval(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.12),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 0.8),
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
            ),
          ),
        ),
      );
}
