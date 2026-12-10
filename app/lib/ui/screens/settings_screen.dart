import 'package:file_selector/file_selector.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform.dart';
import '../../services/download_manager.dart';
import '../../services/instagram.dart';
import '../../services/settings_controller.dart';
import '../theme/neu_theme.dart';
import '../theme/accent_engine.dart';
import '../widgets/accent_picker.dart';
import '../widgets/brand.dart';
import '../widgets/common.dart';
import '../widgets/mobile_list.dart';
import '../widgets/neu.dart';
import 'instagram_sign_in.dart';
import '../widgets/mini_player.dart';

const kAppVersion = '2.0.0';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings, required this.manager, required this.compact});

  final SettingsController settings;
  final DownloadManager manager;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final pad = compact ? 20.0 : 36.0;
    final s = settings;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => ListView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: EdgeInsets.fromLTRB(pad, compact ? 16 : 36, pad, compact ? BottomInset.of(context) : 40),
        children: [
          const LargeTitle(title: 'Settings'),
          const SizedBox(height: 26),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SectionLabel('Appearance'),
                _Group(children: [
                  _Row(
                    icon: IconsaxPlusBroken.brush_2,
                    color: const Color(0xFFB57BFF),
                    title: 'Theme',
                    below: NeuSegmented<ThemeMode>(
                      height: 40,
                      value: s.themeMode,
                      onChanged: (v) => s.themeMode = v,
                      segments: const {
                        ThemeMode.system: 'Automatic',
                        ThemeMode.light: 'Light',
                        ThemeMode.dark: 'Dark',
                      },
                    ),
                  ),
                  _Row(
                    icon: IconsaxPlusBroken.colorfilter,
                    color: s.accentSeed,
                    title: 'Accent colour',
                    subtitle: AccentPreset.match(s.accentSeed)?.label ?? 'Custom',
                    below: AccentPicker(value: s.accentSeed, onChanged: (c) => s.accentSeed = c),
                  ),
                ]),
                const SizedBox(height: 26),
                const SectionLabel('Downloads'),
                _Group(children: [
                  if (Platforms.isDesktop)
                    _Row(
                      icon: IconsaxPlusBroken.folder_2,
                      color: const Color(0xFFFFB547),
                      title: 'Save to',
                      subtitle: s.downloadDir,
                      trailing: const _Chevron(),
                      onTap: () async {
                        final dir = await getDirectoryPath(
                          initialDirectory: s.downloadDir,
                          confirmButtonText: 'Use this folder',
                        );
                        if (dir != null) s.downloadDir = dir;
                      },
                    ),
                  if (Platforms.isAndroid)
                    const _Row(
                      icon: IconsaxPlusBroken.folder_2,
                      color: Color(0xFFFFB547),
                      title: 'Save to',
                      subtitle: 'Download › Grabby',
                    ),
                  _Row(
                    icon: IconsaxPlusBroken.folder_open,
                    color: const Color(0xFF0090FF),
                    title: 'Sort into folders',
                    subtitle: 'Video, Music, Documents, Compressed, Programs…',
                    trailing: NeuSwitch(value: s.organizeFolders, onChanged: (v) => s.organizeFolders = v),
                  ),
                  _Row(
                    icon: IconsaxPlusBroken.layer,
                    color: const Color(0xFF4D9DFF),
                    title: 'Simultaneous downloads',
                    subtitle: 'Others wait in the queue',
                    trailing: _Stepper(value: s.maxConcurrent, min: 1, max: 8, onChanged: (v) => s.maxConcurrent = v),
                  ),
                  _Row(
                    icon: IconsaxPlusBroken.flash_1,
                    color: const Color(0xFFFF6B6B),
                    title: 'Connections per file',
                    subtitle: 'Splits large files for more speed',
                    trailing: _Stepper(value: s.connections, min: 1, max: 16, onChanged: (v) => s.connections = v),
                  ),
                  if (Platforms.isMobile)
                    _Row(
                      icon: IconsaxPlusBroken.wifi,
                      color: const Color(0xFF26C6DA),
                      title: 'Wi-Fi only',
                      subtitle: 'Save mobile data',
                      trailing: NeuSwitch(value: s.wifiOnly, onChanged: (v) => s.wifiOnly = v),
                    ),
                  _Row(
                    icon: IconsaxPlusBroken.clipboard_text,
                    color: const Color(0xFF3DD5A0),
                    title: 'Detect copied links',
                    subtitle: 'Offer to download links you copy',
                    trailing: NeuSwitch(value: s.clipboardWatch, onChanged: (v) => s.clipboardWatch = v),
                  ),
                ]),
                const SizedBox(height: 26),
                SectionLabel(Platforms.isDesktop ? 'Background' : 'Notifications'),
                _Group(children: [
                  if (Platforms.isMobile)
                    _Row(
                      icon: IconsaxPlusBroken.notification,
                      color: const Color(0xFFF0506E),
                      title: 'Progress notifications',
                      subtitle: 'Speed, time left and completion alerts',
                      trailing: NeuSwitch(
                        value: s.notifications,
                        onChanged: (v) async {
                          if (v) await manager.requestNotificationPermission();
                          s.notifications = v;
                        },
                      ),
                    ),
                  if (Platforms.isDesktop) ...[
                    _Row(
                      icon: IconsaxPlusBroken.monitor,
                      color: const Color(0xFF4D9DFF),
                      title: 'Launch at login',
                      subtitle: 'Starts quietly in the tray',
                      trailing: NeuSwitch(value: s.launchAtStartup, onChanged: (v) => s.launchAtStartup = v),
                    ),
                    _Row(
                      icon: IconsaxPlusBroken.minus_square,
                      color: const Color(0xFF8E9BB0),
                      title: 'Keep running when closed',
                      subtitle: 'Closing the window hides grabby to the tray',
                      trailing: NeuSwitch(value: s.minimizeToTray, onChanged: (v) => s.minimizeToTray = v),
                    ),
                    _Row(
                      icon: IconsaxPlusBroken.chrome,
                      color: const Color(0xFF3DD5A0),
                      title: 'Browser extension',
                      subtitle: 'Catch browser downloads on port 9614',
                      trailing: NeuSwitch(value: s.extensionServer, onChanged: (v) => s.extensionServer = v),
                    ),
                  ],
                  if (Platforms.isAndroid)
                    _Row(
                      icon: IconsaxPlusBroken.notification_bing,
                      color: const Color(0xFF4D9DFF),
                      title: 'Sound & pop-ups',
                      subtitle: 'Choose how finished downloads alert you',
                      trailing: const _Chevron(),
                      onTap: manager.openNotificationSettings,
                    ),
                  if (Platforms.isMobile)
                    const _Row(
                      icon: IconsaxPlusBroken.shield_tick,
                      color: Color(0xFF1FB97A),
                      title: 'Background downloads',
                      subtitle: 'Downloads continue when grabby is closed',
                    ),
                ]),
                const SizedBox(height: 26),
                if (InstagramSession.supported) ...[
                  const SectionLabel('Accounts'),
                  const _Group(children: [_InstagramRow()]),
                  const SizedBox(height: 26),
                ],
                const SectionLabel('Storage'),
                _Group(children: [
                  _Row(
                    icon: IconsaxPlusBroken.broom,
                    color: const Color(0xFFF2A33A),
                    title: 'Clear finished from list',
                    subtitle: 'Files stay on your device',
                    trailing: const _Chevron(),
                    onTap: () async {
                      final ok = await confirm(
                        context,
                        title: 'Clear finished downloads?',
                        message: 'Completed, failed and canceled items are removed from the list. Your files are kept.',
                        confirmLabel: 'Clear',
                      );
                      if (ok) {
                        await manager.clearFinished();
                        if (context.mounted) showToast(context, 'List cleared', icon: IconsaxPlusBroken.tick_circle, iconColor: context.neu.success);
                      }
                    },
                  ),
                ]),
                const SizedBox(height: 26),
                const SectionLabel('About'),
                _Group(children: [
                  _Row(
                    leading: const GrabbyMark(size: 40),
                    title: 'grabby',
                    subtitle: 'Version $kAppVersion',
                  ),
                ]),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => InsetGroup(dividerIndent: 66, children: children);
}

class _Row extends StatelessWidget {
  const _Row({
    this.icon,
    this.color,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.below,
    this.onTap,
  });

  final IconData? icon;
  final Color? color;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(children: [
        Row(children: [
          leading ?? IconBadge(icon: icon!, color: color!, size: 34),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500, fontSize: 15)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!, style: theme.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ]),
        if (below != null) ...[const SizedBox(height: 14), below!],
      ]),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(24), child: content);
  }
}

/// Instagram sign-in status, with sign in and sign out.
class _InstagramRow extends StatefulWidget {
  const _InstagramRow();

  @override
  State<_InstagramRow> createState() => _InstagramRowState();
}

class _InstagramRowState extends State<_InstagramRow> {
  bool? _signedIn;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final v = await InstagramSession.isSignedIn;
    if (mounted) setState(() => _signedIn = v);
  }

  Future<void> _tap() async {
    if (_signedIn == true) {
      final ok = await confirm(
        context,
        title: 'Sign out of Instagram?',
        message: 'grabby forgets your Instagram session. Sign in again to download Instagram posts.',
        confirmLabel: 'Sign out',
      );
      if (!ok) return;
      await InstagramSession.signOut();
      if (mounted) showToast(context, 'Signed out of Instagram', icon: IconsaxPlusBroken.logout);
    } else if (await signInToInstagram(context) && mounted) {
      showToast(context, 'Signed in to Instagram', icon: IconsaxPlusBroken.tick_circle, iconColor: context.neu.success);
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = _signedIn == true;
    return _Row(
      icon: IconsaxPlusBroken.instagram,
      color: const Color(0xFFE1306C),
      title: 'Instagram',
      subtitle: switch (_signedIn) {
        null => 'Checking…',
        true => 'Signed in · private accounts you follow work too',
        false => 'Optional · only for private accounts you follow',
      },
      trailing: signedIn
          ? Text('Sign out', style: TextStyle(color: context.neu.danger, fontWeight: FontWeight.w600))
          : const _Chevron(),
      onTap: _signedIn == null ? null : _tap,
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron();

  @override
  Widget build(BuildContext context) =>
      Icon(IconsaxPlusBroken.arrow_right_3, size: 18, color: context.neu.textTertiary);
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.min, required this.max, required this.onChanged});

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      NeuIconButton(
        icon: IconsaxPlusBroken.minus,
        size: 32,
        iconSize: 16,
        onPressed: value > min ? () => onChanged(value - 1) : null,
      ),
      SizedBox(
        width: 36,
        child: Text('$value',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
      ),
      NeuIconButton(
        icon: IconsaxPlusBroken.add,
        size: 32,
        iconSize: 16,
        onPressed: value < max ? () => onChanged(value + 1) : null,
      ),
    ]);
  }
}
