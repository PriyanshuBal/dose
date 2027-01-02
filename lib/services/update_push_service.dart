import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Top-level background handler required by `firebase_messaging`.
/// Keeps health-app updates completely silent on data messages — Android
/// automatically displays notification payloads on `dose_updates_channel`.
@pragma('vm:entry-point')
Future<void> firebaseUpdateBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

/// Safe, privacy-preserving FCM update notification service for **Dose**.
///
/// Safety rules for a health app:
/// - Subscribes to a single non-personal topic (`dose_updates`) — zero PII or
///   health data is ever sent or attached to FCM tokens.
/// - Uses a dedicated **quiet** channel (`dose_updates_channel`) with
///   `Importance.defaultImportance` so app updates NEVER sound like a loud
///   medication alarm or bypass Do Not Disturb.
/// - **Never** trusts URLs inside push payloads: tapping an update push only
///   triggers a verified HTTPS check against our trusted CDN `version.json`.
class UpdatePushService {
  UpdatePushService._();
  static final UpdatePushService instance = UpdatePushService._();

  static const String updatesTopic = 'dose_updates';
  static const String updatesChannelId = 'dose_updates_channel';
  static const String updatesChannelName = 'App Updates';
  static const String updatesChannelDescription =
      'Notifications when a new signed version of Dose is available.';
  static const int _updateNotificationId = 880100;

  bool _initialized = false;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  /// Called when an update push arrives or is tapped, prompting `UpdateBanner`
  /// to re-verify against the trusted CDN `version.json`.
  VoidCallback? onUpdateCheckRequested;

  /// Returns `true` only when a push message is a legitimate app-update alert.
  static bool isValidUpdatePayload(Map<String, dynamic> data) {
    final type = data['type'];
    return type == 'app_update';
  }

  Future<void> initialize({required bool firebaseConfigured}) async {
    if (_initialized || !firebaseConfigured || kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }

    try {
      FirebaseMessaging.onBackgroundMessage(firebaseUpdateBackgroundHandler);

      await _ensureQuietUpdateChannel();

      final messaging = FirebaseMessaging.instance;
      await messaging.subscribeToTopic(updatesTopic);

      // Foreground update push: show a gentle non-alarm notification and
      // immediately refresh the verified in-app UpdateBanner.
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        if (!isValidUpdatePayload(message.data)) return;
        onUpdateCheckRequested?.call();
        final version = (message.data['version'] as String? ?? '').trim();
        final title = message.notification?.title ?? 'Dose Update Available';
        final body = message.notification?.body ??
            (version.isNotEmpty
                ? 'Dose v$version is ready. Tap to update.'
                : 'A new version of Dose is ready. Tap to update.');
        _showQuietUpdateNotification(title: title, body: body);
      });

      // Background tap: wake verified CDN update check inside UpdateBanner.
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        if (isValidUpdatePayload(message.data)) {
          onUpdateCheckRequested?.call();
        }
      });

      // Cold-start tap from a killed state.
      final initial = await messaging.getInitialMessage();
      if (initial != null && isValidUpdatePayload(initial.data)) {
        onUpdateCheckRequested?.call();
      }

      _initialized = true;
    } catch (e) {
      debugPrint('UpdatePushService init skipped: $e');
    }
  }

  Future<void> _ensureQuietUpdateChannel() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          updatesChannelId,
          updatesChannelName,
          description: updatesChannelDescription,
          importance: Importance.defaultImportance,
          playSound: true,
          enableVibration: false,
        ),
      );
    } catch (_) {}
  }

  Future<void> _showQuietUpdateNotification({
    required String title,
    required String body,
  }) async {
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          updatesChannelId,
          updatesChannelName,
          channelDescription: updatesChannelDescription,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          channelBypassDnd: false,
          playSound: true,
          enableVibration: false,
          autoCancel: true,
          color: Color(0xFF4F6BFF),
          icon: '@mipmap/ic_launcher',
          largeIcon: DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
        ),
      );
      await _localNotifications.show(
        id: _updateNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (_) {}
  }
}
