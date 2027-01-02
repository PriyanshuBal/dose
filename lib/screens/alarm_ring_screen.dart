import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/medication.dart';
import '../theme/app_theme.dart';

/// Full-screen alarm ringing screen with exactly two prominent options:
/// **TAKEN** and **SNOOZE**.
///
/// Enables Android `showWhenLocked` / `turnScreenOn` ONLY while this screen is
/// actively displayed, and immediately restores normal lock-screen security on
/// close so the main Dose app never opens onto the lock screen.
class AlarmRingScreen extends StatefulWidget {
  const AlarmRingScreen({
    super.key,
    required this.medication,
    required this.onTaken,
    required this.onSnooze,
  });

  final Medication medication;
  final VoidCallback onTaken;
  final VoidCallback onSnooze;

  @override
  State<AlarmRingScreen> createState() => _AlarmRingScreenState();
}

class _AlarmRingScreenState extends State<AlarmRingScreen> {
  static const MethodChannel _lockChannel = MethodChannel(
    'com.medreminder.medication_reminder_app/window_lock',
  );

  @override
  void initState() {
    super.initState();
    _setLockScreenVisibility(true);
  }

  @override
  void dispose() {
    _setLockScreenVisibility(false);
    super.dispose();
  }

  Future<void> _setLockScreenVisibility(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _lockChannel.invokeMethod<void>(
        'setShowOverLockScreen',
        {'enabled': enabled},
      );
    } catch (_) {
      // Safe fallback in widget tests or non-Android hosts.
    }
  }

  void _finish(VoidCallback action) {
    _setLockScreenVisibility(false);
    action();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final medication = widget.medication;
    final mealLabel = medication.mealRelation.label;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppTheme.darkBackground,
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.35),
              radius: 1.05,
              colors: [
                Color(0xFF1A2448),
                AppTheme.darkBackground,
              ],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const SizedBox(height: 12),
                  Column(
                    children: [
                      Container(
                        width: 108,
                        height: 108,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.cyanAccent.withValues(alpha: 0.16),
                          border: Border.all(
                            color: AppTheme.cyanAccent.withValues(alpha: 0.55),
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  AppTheme.cyanAccent.withValues(alpha: 0.35),
                              blurRadius: 36,
                              spreadRadius: 4,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.alarm_on_rounded,
                          size: 52,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 28),
                      const Text(
                        'MEDICATION ALARM',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.6,
                          color: AppTheme.cyanAccent,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        medication.name,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        medication.dosageLabel,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFB4BED2),
                        ),
                      ),
                      if (mealLabel.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.cyanAccent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppTheme.cyanAccent.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            mealLabel,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 60,
                        child: FilledButton.icon(
                          onPressed: () => _finish(widget.onTaken),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.statusTaken,
                            foregroundColor: const Color(0xFF04140A),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 26),
                          label: const Text(
                            'TAKEN',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 58,
                        child: OutlinedButton.icon(
                          onPressed: () => _finish(widget.onSnooze),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.statusSnoozed,
                            side: const BorderSide(
                              color: AppTheme.statusSnoozed,
                              width: 1.5,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          icon: const Icon(Icons.snooze_rounded, size: 24),
                          label: const Text(
                            'SNOOZE',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
