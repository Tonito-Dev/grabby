import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/instagram.dart';
import '../theme/neu_theme.dart';

/// Opens Instagram's own sign-in page in a built-in browser. Returns true once
/// the user is signed in.
Future<bool> signInToInstagram(BuildContext context) async {
  final ok = await Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => const InstagramSignInScreen()),
  );
  return ok ?? false;
}

class InstagramSignInScreen extends StatefulWidget {
  const InstagramSignInScreen({super.key});

  @override
  State<InstagramSignInScreen> createState() => _InstagramSignInScreenState();
}

class _InstagramSignInScreenState extends State<InstagramSignInScreen> {
  double _progress = 0;
  bool _done = false;

  Future<void> _check() async {
    if (_done || !await InstagramSession.isSignedIn) return;
    _done = true;
    HapticFeedback.mediumImpact();
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final neu = context.neu;
    return Scaffold(
      backgroundColor: neu.background,
      body: Column(children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 16, 10),
            child: Row(children: [
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(false),
                icon: Icon(IconsaxPlusBroken.close_circle, color: neu.textSecondary),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Sign in to Instagram', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Row(children: [
                    Icon(IconsaxPlusBroken.lock_1, size: 13, color: neu.success),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'instagram.com · grabby never sees your password',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: neu.textTertiary),
                      ),
                    ),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
        AnimatedOpacity(
          opacity: _progress < 1 ? 1 : 0,
          duration: const Duration(milliseconds: 250),
          child: LinearProgressIndicator(
            value: _progress == 0 ? null : _progress,
            minHeight: 2,
            color: theme.colorScheme.primary,
            backgroundColor: Colors.transparent,
          ),
        ),
        Expanded(
          child: InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri('https://www.instagram.com/accounts/login/')),
            initialSettings: InAppWebViewSettings(
              thirdPartyCookiesEnabled: true,
              sharedCookiesEnabled: true,
              transparentBackground: false,
            ),
            onProgressChanged: (_, p) => setState(() => _progress = p / 100),
            onLoadStop: (_, _) => _check(),
            onUpdateVisitedHistory: (_, _, _) => _check(),
          ),
        ),
      ]),
    );
  }
}
