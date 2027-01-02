import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/app_update_service.dart';
import '../services/telemetry_service.dart';
import '../services/update_push_service.dart';
import 'hud_components.dart';

/// Mandatory, non-dismissible in-app update banner shown on every installed
/// device running an older version. Re-checks on startup and whenever the app
/// returns to the foreground so no device can miss a new release.
class UpdateBanner extends StatefulWidget {
  const UpdateBanner({super.key, this.service});

  final AppUpdateService? service;

  @override
  State<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends State<UpdateBanner>
    with WidgetsBindingObserver {
  late final AppUpdateService _service;
  AppUpdateInfo? _update;
  bool _checking = false;
  bool _loggedShown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service = widget.service ?? AppUpdateService();
    UpdatePushService.instance.onUpdateCheckRequested = _check;
    _check();
  }

  @override
  void dispose() {
    if (UpdatePushService.instance.onUpdateCheckRequested == _check) {
      UpdatePushService.instance.onUpdateCheckRequested = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _check();
    }
  }

  Future<void> _check() async {
    if (_checking) return;
    _checking = true;
    try {
      final info = await _service.checkForUpdate(ignoreDismissed: true);
      if (!mounted) return;
      if (info == null) return;
      setState(() => _update = info);
      if (!_loggedShown) {
        _loggedShown = true;
        await TelemetryService.instance.logEvent('update_banner_shown');
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _download(AppUpdateInfo info) async {
    await TelemetryService.instance.logEvent('update_download_clicked');
    final uri = Uri.tryParse(info.downloadUrl);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _update;
    if (info == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: GlassHudCard(
        accentColor: accent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.system_update_rounded, color: accent, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Update required (v${info.latestVersion})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Tap Update to install the latest version.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => _download(info),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: const Text('Update'),
            ),
          ],
        ),
      ),
    );
  }
}
