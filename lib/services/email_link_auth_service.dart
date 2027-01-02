import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Handles Firebase Passwordless Email Sign-In links securely on Android:
/// - Accepts ONLY HTTPS URLs on `medication-reminder-app-163a4.firebaseapp.com/__/auth/action`
/// - Persists pending email locally to prevent cross-device session fixation
/// - Enforces a 60-second resend cooldown to prevent email spam/quota drain
/// - Never logs the link URL, `oobCode`, or email address
class EmailLinkAuthService {
  EmailLinkAuthService._();
  static final EmailLinkAuthService instance = EmailLinkAuthService._();

  static const String authHost =
      'medication-reminder-app-163a4.firebaseapp.com';
  static const String authPathPrefix = '/__/auth/action';
  static const String actionUrl = 'https://$authHost$authPathPrefix';

  /// Distinct continue URL passed to Firebase `ActionCodeSettings.url`.
  /// Using `/__/auth/action` itself causes Firebase's hosted handler to throw
  /// "Continue URL is required for email sign-in!".
  static const String continueUrl = 'https://$authHost/signin';
  static const String androidPackageName =
      'com.medreminder.medication_reminder_app';
  static const Duration resendCooldown = Duration(seconds: 60);

  static const String _prefPendingEmail = 'dose_pending_email_link_addr';
  static const String _prefLastSentAtMs = 'dose_pending_email_link_sent_at_ms';
  static const MethodChannel _channel = MethodChannel(
    'com.medreminder.medication_reminder_app/auth_links',
  );

  final StreamController<String> _incomingLinksController =
      StreamController<String>.broadcast();
  bool _channelInitialized = false;

  /// Stream of validated incoming HTTPS email sign-in links while the app is open.
  Stream<String> get incomingLinks => _incomingLinksController.stream;

  /// Strictly validates an incoming link before passing it to Firebase Auth.
  static bool isValidAuthActionLink(String? rawUrl) {
    if (rawUrl == null || rawUrl.isEmpty) return false;
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (uri.host.toLowerCase() != authHost) return false;
    if (!uri.path.startsWith(authPathPrefix)) return false;
    final oobCode = uri.queryParameters['oobCode'];
    if (oobCode == null || oobCode.isEmpty) return false;
    return true;
  }

  /// Normalizes and validates an email address before sending a link.
  static bool isValidEmail(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length < 5 || trimmed.contains(' ')) return false;
    final parts = trimmed.split('@');
    if (parts.length != 2) return false;
    return parts[0].isNotEmpty && parts[1].contains('.');
  }

  /// Initializes the native Android link bridge and returns any cold-start link.
  Future<String?> initializeAndConsumeInitialLink() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }
    if (!_channelInitialized) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onLink') {
          final url = call.arguments as String?;
          if (isValidAuthActionLink(url)) {
            _incomingLinksController.add(url!);
          }
        }
      });
      _channelInitialized = true;
    }

    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      return isValidAuthActionLink(initial) ? initial : null;
    } catch (_) {
      return null;
    }
  }

  /// Persists the pending sign-in email and send timestamp locally.
  Future<void> recordLinkSent({
    required String email,
    DateTime? sentAt,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final timestampMs = (sentAt ?? DateTime.now()).millisecondsSinceEpoch;
    await prefs.setString(_prefPendingEmail, email.trim().toLowerCase());
    await prefs.setInt(_prefLastSentAtMs, timestampMs);
  }

  /// Returns the normalized email that requested the sign-in link on this device.
  Future<String?> loadPendingEmail() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_prefPendingEmail);
    if (value == null || value.isEmpty) return null;
    return value;
  }

  /// Remaining seconds before another sign-in link may be requested (0 = ready).
  Future<int> remainingCooldownSeconds({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final lastSentMs = prefs.getInt(_prefLastSentAtMs);
    if (lastSentMs == null) return 0;
    final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final elapsedMs = currentMs - lastSentMs;
    if (elapsedMs < 0) return 0;
    final remainingMs = resendCooldown.inMilliseconds - elapsedMs;
    if (remainingMs <= 0) return 0;
    return (remainingMs / 1000).ceil();
  }

  /// Clears stored pending email after sign-in completes or user cancels.
  Future<void> clearPendingLink() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefPendingEmail);
    await prefs.remove(_prefLastSentAtMs);
  }
}
