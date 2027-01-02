import 'package:flutter_test/flutter_test.dart';
import 'package:medication_reminder_app/services/update_push_service.dart';

void main() {
  group('UpdatePushService safety invariants', () {
    test('accepts only legitimate app_update push payloads', () {
      expect(
        UpdatePushService.isValidUpdatePayload({
          'type': 'app_update',
          'version': '1.1.5',
        }),
        isTrue,
      );
      expect(UpdatePushService.isValidUpdatePayload({}), isFalse);
      expect(
        UpdatePushService.isValidUpdatePayload({'type': 'promo'}),
        isFalse,
      );
      expect(
        UpdatePushService.isValidUpdatePayload({'url': 'https://evil.test'}),
        isFalse,
      );
    });

    test('uses dedicated quiet update channel separate from alarm channel', () {
      expect(UpdatePushService.updatesChannelId, 'dose_updates_channel');
      expect(UpdatePushService.updatesChannelId, isNot(contains('alarm')));
      expect(UpdatePushService.updatesTopic, 'dose_updates');
    });
  });
}
