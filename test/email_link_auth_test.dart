import 'package:flutter_test/flutter_test.dart';
import 'package:medication_reminder_app/services/email_link_auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('EmailLinkAuthService.isValidAuthActionLink', () {
    test('uses distinct continueUrl (never self-referencing /__/auth/action)',
        () {
      expect(
        EmailLinkAuthService.continueUrl,
        isNot(equals(EmailLinkAuthService.actionUrl)),
      );
      final uri = Uri.parse(EmailLinkAuthService.continueUrl);
      expect(uri.scheme, 'https');
      expect(uri.host, EmailLinkAuthService.authHost);
    });

    test('accepts valid HTTPS Firebase Auth action link with oobCode', () {
      const valid =
          'https://medication-reminder-app-163a4.firebaseapp.com/__/auth/action?mode=signIn&oobCode=abc123xyz&apiKey=test';
      expect(EmailLinkAuthService.isValidAuthActionLink(valid), isTrue);
    });

    test('rejects HTTP, custom schemes, spoofed hosts, and missing oobCode', () {
      // Cleartext HTTP
      expect(
        EmailLinkAuthService.isValidAuthActionLink(
          'http://medication-reminder-app-163a4.firebaseapp.com/__/auth/action?mode=signIn&oobCode=abc',
        ),
        isFalse,
      );
      // Custom scheme hijacking attempt
      expect(
        EmailLinkAuthService.isValidAuthActionLink(
          'dose://__/auth/action?mode=signIn&oobCode=abc',
        ),
        isFalse,
      );
      // Spoofed subdomain / attacker host
      expect(
        EmailLinkAuthService.isValidAuthActionLink(
          'https://medication-reminder-app-163a4.firebaseapp.com.evil.com/__/auth/action?mode=signIn&oobCode=abc',
        ),
        isFalse,
      );
      // Wrong path
      expect(
        EmailLinkAuthService.isValidAuthActionLink(
          'https://medication-reminder-app-163a4.firebaseapp.com/other?mode=signIn&oobCode=abc',
        ),
        isFalse,
      );
      // Missing oobCode
      expect(
        EmailLinkAuthService.isValidAuthActionLink(
          'https://medication-reminder-app-163a4.firebaseapp.com/__/auth/action?mode=signIn',
        ),
        isFalse,
      );
    });
  });

  group('EmailLinkAuthService.isValidEmail', () {
    test('validates reasonable email addresses', () {
      expect(EmailLinkAuthService.isValidEmail('patient@example.com'), isTrue);
      expect(EmailLinkAuthService.isValidEmail('  User@Gmail.com '), isTrue);
      expect(EmailLinkAuthService.isValidEmail('invalid'), isFalse);
      expect(EmailLinkAuthService.isValidEmail('a@b'), isFalse);
      expect(EmailLinkAuthService.isValidEmail('has space@example.com'), isFalse);
    });
  });

  group('EmailLinkAuthService persistence & cooldown', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('persists pending email, enforces 60s cooldown, and clears cleanly',
        () async {
      final service = EmailLinkAuthService.instance;
      final t0 = DateTime.utc(2027, 1, 2, 10, 0, 0);

      expect(await service.loadPendingEmail(), isNull);
      expect(await service.remainingCooldownSeconds(now: t0), 0);

      await service.recordLinkSent(email: 'Patient@Example.com', sentAt: t0);
      expect(await service.loadPendingEmail(), 'patient@example.com');
      expect(
        await service.remainingCooldownSeconds(
          now: t0.add(const Duration(seconds: 25)),
        ),
        35,
      );
      expect(
        await service.remainingCooldownSeconds(
          now: t0.add(const Duration(seconds: 61)),
        ),
        0,
      );

      await service.clearPendingLink();
      expect(await service.loadPendingEmail(), isNull);
      expect(await service.remainingCooldownSeconds(now: t0), 0);
    });
  });
}
