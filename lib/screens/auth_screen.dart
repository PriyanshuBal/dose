import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../layout/adaptive_layout.dart';
import '../layout/breakpoints.dart';
import '../providers/medication_controller.dart';
import '../services/email_link_auth_service.dart';
import '../services/telemetry_service.dart';
import '../theme/app_theme.dart';
import '../widgets/data_backup_sheet.dart';
import '../widgets/hud_components.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.isLaunchGate = false});

  /// When `true`, rendered as the mandatory launch sign-in gate with no back arrow.
  final bool isLaunchGate;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  late final AnimationController _ambientController;

  bool _useEmailLink = true;
  bool _isCreateMode = true;
  bool _obscurePassword = true;
  bool _busy = false;
  bool _googleBusy = false;
  bool _linkSent = false;
  int _cooldownSeconds = 0;
  String? _sentToEmail;
  String? _pendingIncomingLink;
  String? _errorMessage;
  Timer? _cooldownTimer;
  StreamSubscription<String>? _linkSub;

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat();
    if (widget.isLaunchGate) {
      TelemetryService.instance.logEvent('onboarding_auth_shown');
    }
    _initEmailLinkState();
  }

  Future<void> _initEmailLinkState() async {
    final pendingEmail = await EmailLinkAuthService.instance.loadPendingEmail();
    final remaining =
        await EmailLinkAuthService.instance.remainingCooldownSeconds();
    if (mounted) {
      setState(() {
        if (pendingEmail != null && _emailController.text.isEmpty) {
          _emailController.text = pendingEmail;
        }
        if (pendingEmail != null && remaining > 0) {
          _linkSent = true;
          _sentToEmail = pendingEmail;
        }
        _cooldownSeconds = remaining;
      });
      if (remaining > 0) _startCooldownTimer();
    }

    _linkSub = EmailLinkAuthService.instance.incomingLinks.listen(
      _handleIncomingEmailLink,
    );
    final initialLink =
        await EmailLinkAuthService.instance.initializeAndConsumeInitialLink();
    if (initialLink != null && mounted) {
      await _handleIncomingEmailLink(initialLink);
    }
  }

  void _startCooldownTimer() {
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _handleIncomingEmailLink(String link) async {
    final controller = context.read<MedicationController>();
    if (!controller.isSignInWithEmailLink(link)) return;

    final savedEmail = await EmailLinkAuthService.instance.loadPendingEmail();
    if (savedEmail == null || savedEmail.isEmpty) {
      // Anti-session-fixation guard: require explicit email entry when opened
      // on a device that did not initiate the request.
      if (!mounted) return;
      setState(() {
        _useEmailLink = true;
        _pendingIncomingLink = link;
        _errorMessage = null;
      });
      return;
    }

    await _completeEmailLinkSignIn(email: savedEmail, link: link);
  }

  Future<void> _completeEmailLinkSignIn({
    required String email,
    required String link,
  }) async {
    final controller = context.read<MedicationController>();
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    try {
      await controller.signInWithEmailLink(email: email, emailLink: link);
      await TelemetryService.instance.logEvent(
        'auth_signed_in',
        method: 'email_link',
      );
      if (!mounted) return;
      setState(() {
        _pendingIncomingLink = null;
        _linkSent = false;
      });
      if (!widget.isLaunchGate) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Signed in & synced.')),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _pendingIncomingLink = null;
          _errorMessage = _cleanError(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitEmailLink() async {
    if (!_formKey.currentState!.validate()) return;
    HapticFeedback.selectionClick();
    final email = _emailController.text.trim().toLowerCase();

    // If user is confirming a link opened on a different device, complete now.
    if (_pendingIncomingLink != null) {
      await _completeEmailLinkSignIn(
        email: email,
        link: _pendingIncomingLink!,
      );
      return;
    }

    final controller = context.read<MedicationController>();
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    try {
      await controller.sendEmailSignInLink(email: email);
      if (!mounted) return;
      setState(() {
        _linkSent = true;
        _sentToEmail = email;
        _cooldownSeconds = EmailLinkAuthService.resendCooldown.inSeconds;
      });
      _startCooldownTimer();
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = _cleanError(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _linkSub?.cancel();
    _ambientController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitEmail() async {
    if (!_formKey.currentState!.validate()) return;
    HapticFeedback.selectionClick();
    final controller = context.read<MedicationController>();
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    try {
      if (_isCreateMode) {
        await controller.createOrLinkAccount(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
      } else {
        await controller.signInWithEmail(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
      }
      await TelemetryService.instance.logEvent(
        'auth_signed_in',
        method: 'email',
      );
      if (!mounted) return;
      if (!widget.isLaunchGate) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isCreateMode
                  ? 'Account created & syncing.'
                  : 'Signed in & synced.',
            ),
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = _cleanError(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitGoogle() async {
    HapticFeedback.lightImpact();
    final controller = context.read<MedicationController>();
    setState(() {
      _busy = true;
      _googleBusy = true;
      _errorMessage = null;
    });

    try {
      await controller.signInWithGoogle();
      await TelemetryService.instance.logEvent(
        'auth_signed_in',
        method: 'google',
      );
      if (!mounted) return;
      if (!widget.isLaunchGate) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Signed in with Google & synced.'),
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = _cleanError(e));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _googleBusy = false;
        });
      }
    }
  }

  String _cleanError(Object error) {
    final text = error.toString();
    return text.replaceFirst('Bad state: ', '').replaceFirst('Exception: ', '');
  }

  Widget _buildAnimatedLogo(bool isDark) {
    return AnimatedBuilder(
      animation: _ambientController,
      builder: (context, child) {
        final wave = math.sin(_ambientController.value * 2 * math.pi);
        final pulse = (wave + 1) * 0.5;
        final scale = 1.0 + (pulse * 0.025);
        return Transform.scale(
          scale: scale,
          child: Container(
            width: 148,
            height: 148,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(36),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF4F6BFF).withValues(
                    alpha: (isDark ? 0.36 : 0.24) + pulse * 0.14,
                  ),
                  blurRadius: 34 + pulse * 14,
                  spreadRadius: 2 + pulse * 3,
                  offset: const Offset(-6, 6),
                ),
                BoxShadow(
                  color: const Color(0xFF2BD47D).withValues(
                    alpha: (isDark ? 0.28 : 0.18) + (1 - pulse) * 0.14,
                  ),
                  blurRadius: 32 + (1 - pulse) * 14,
                  spreadRadius: 1 + (1 - pulse) * 3,
                  offset: const Offset(6, 4),
                ),
              ],
            ),
            child: child,
          ),
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(36),
        child: Image.asset(
          'assets/branding/splash_logo.png',
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  Widget _buildEmailCard(
    BuildContext context,
    MedicationController controller,
    ThemeData theme,
    Color accent,
  ) {
    final isConfirmingLink = _pendingIncomingLink != null;

    return GlassHudCard(
      accentColor: accent,
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isConfirmingLink) ...[
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('EMAIL LINK')),
                      selected: _useEmailLink,
                      showCheckmark: false,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _useEmailLink = true;
                          _errorMessage = null;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('PASSWORD')),
                      selected: !_useEmailLink,
                      showCheckmark: false,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _useEmailLink = false;
                          _errorMessage = null;
                        });
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
            ] else ...[
              Text(
                'Confirm your email to finish signing in',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (!_useEmailLink && !isConfirmingLink) ...[
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _isCreateMode = true;
                          _errorMessage = null;
                        });
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: _isCreateMode
                            ? accent
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      child: Text(
                        'Create account',
                        style: TextStyle(
                          fontWeight: _isCreateMode
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _isCreateMode = false;
                          _errorMessage = null;
                        });
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: !_isCreateMode
                            ? accent
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      child: Text(
                        'Sign in',
                        style: TextStyle(
                          fontWeight: !_isCreateMode
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: _useEmailLink || isConfirmingLink
                  ? TextInputAction.done
                  : TextInputAction.next,
              onFieldSubmitted: (_) {
                if ((_useEmailLink || isConfirmingLink) &&
                    !_busy &&
                    controller.isCloudConfigured &&
                    (_cooldownSeconds == 0 || isConfirmingLink)) {
                  _submitEmailLink();
                }
              },
              decoration: const InputDecoration(
                labelText: 'Email address',
                prefixIcon: Icon(Icons.alternate_email_rounded),
              ),
              validator: (v) {
                if (v == null || !EmailLinkAuthService.isValidEmail(v)) {
                  return 'Enter a valid email address';
                }
                return null;
              },
            ),
            if (!_useEmailLink && !isConfirmingLink) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) {
                  if (!_busy && controller.isCloudConfigured) {
                    _submitEmail();
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
                validator: (v) {
                  if (v == null || v.length < 6) {
                    return 'Password must be at least 6 characters';
                  }
                  return null;
                },
              ),
            ],
            if (_useEmailLink && _linkSent && !isConfirmingLink) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF2BD47D).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF2BD47D).withValues(alpha: 0.36),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.mark_email_read_rounded,
                      size: 18,
                      color: Color(0xFF2BD47D),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Link sent to ${_sentToEmail ?? "your email"}. Tap it on this phone to sign in. Never forward this link.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.statusSkipped.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.statusSkipped.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.statusSkipped,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (_useEmailLink || isConfirmingLink) ...[
              FilledButton.icon(
                onPressed: (_busy ||
                        !controller.isCloudConfigured ||
                        (!isConfirmingLink && _cooldownSeconds > 0))
                    ? null
                    : _submitEmailLink,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: (_busy && !_googleBusy)
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        isConfirmingLink
                            ? Icons.verified_user_rounded
                            : Icons.mail_outline_rounded,
                        size: 18,
                      ),
                label: Text(
                  isConfirmingLink
                      ? 'CONFIRM & SIGN IN'
                      : _cooldownSeconds > 0
                          ? 'RESEND IN ${_cooldownSeconds}S'
                          : (_linkSent ? 'RESEND LINK' : 'SEND SIGN-IN LINK'),
                ),
              ),
              if (isConfirmingLink) ...[
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () =>
                      setState(() => _pendingIncomingLink = null),
                  child: const Text('Cancel'),
                ),
              ],
            ] else ...[
              FilledButton.icon(
                onPressed: (_busy || !controller.isCloudConfigured)
                    ? null
                    : _submitEmail,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: (_busy && !_googleBusy)
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        _isCreateMode
                            ? Icons.person_add_alt_1_rounded
                            : Icons.login_rounded,
                        size: 18,
                      ),
                label: Text(_isCreateMode ? 'CREATE ACCOUNT' : 'SIGN IN'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActiveSessionCard(
    BuildContext context,
    MedicationController controller,
    ThemeData theme,
    Color accent,
  ) {
    return GlassHudCard(
      accentColor: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ACTIVE SESSION',
            style: AppTheme.hudLabelStyle(
              context,
              fontSize: 10,
              color: accent,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            controller.authUserEmail ?? 'Authenticated Account',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'UID: ${controller.authUserId ?? "-"}',
            style: AppTheme.monoStyle(
              context,
              fontSize: 10.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          try {
                            await controller.syncNow();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('All records synced to cloud.'),
                              ),
                            );
                          } finally {
                            if (mounted) {
                              setState(() => _busy = false);
                            }
                          }
                        },
                  icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                  label: const Text('SYNC NOW'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          try {
                            await controller.pullFromCloud(merge: true);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Cloud backup restored & merged.',
                                ),
                              ),
                            );
                          } finally {
                            if (mounted) {
                              setState(() => _busy = false);
                            }
                          }
                        },
                  icon: const Icon(Icons.cloud_download_rounded, size: 18),
                  label: const Text('RESTORE'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      await controller.signOut();
                      if (context.mounted && !widget.isLaunchGate) {
                        Navigator.of(context).pop();
                      }
                    },
              icon: const Icon(
                Icons.logout_rounded,
                size: 18,
                color: AppTheme.statusSkipped,
              ),
              label: const Text(
                'SIGN OUT',
                style: TextStyle(color: AppTheme.statusSkipped),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDivider(ThemeData theme) {
    return Row(
      children: [
        Expanded(
          child: Divider(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.14),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'OR',
            style: AppTheme.hudLabelStyle(context, fontSize: 10),
          ),
        ),
        Expanded(
          child: Divider(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.14),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MedicationController>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    final isSignedIn = controller.isSignedInWithAccount;

    return Scaffold(
      appBar: widget.isLaunchGate
          ? null
          : AppBar(title: const Text('Account & Cloud Sync')),
      body: Stack(
        children: [
          Positioned.fill(
            child: _DoseAmbientBackdrop(
              animation: _ambientController,
              isDark: isDark,
            ),
          ),
          SafeArea(
            child: AdaptiveContentContainer(
              maxWidth: AdaptiveBreakpoints.formMaxWidth,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: math.max(0, constraints.maxHeight - 48),
                      ),
                      child: IntrinsicHeight(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.isLaunchGate) ...[
                              const SizedBox(height: 16),
                              Center(child: _buildAnimatedLogo(isDark)),
                              const SizedBox(height: 18),
                              Text(
                                'Dose',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(height: 28),
                            ] else ...[
                              GlassHudCard(
                                accentColor: controller.isCloudConfigured
                                    ? (isDark
                                        ? AppTheme.statusTaken
                                        : AppTheme.statusTakenLight)
                                    : AppTheme.statusSnoozed,
                                showCornerTicks: true,
                                child: Row(
                                  children: [
                                    BreathingGlowDot(
                                      color: controller.isCloudConfigured
                                          ? (isDark
                                              ? AppTheme.statusTaken
                                              : AppTheme.statusTakenLight)
                                          : AppTheme.statusSnoozed,
                                      size: 9,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        isSignedIn
                                            ? 'Signed in as ${controller.authUserEmail ?? controller.authUserId}'
                                            : controller.isCloudConfigured
                                                ? 'Cloud Sync Active'
                                                : 'Cloud Sync Unavailable',
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 20),
                            ],
                            if (isSignedIn) ...[
                              _buildActiveSessionCard(
                                context,
                                controller,
                                theme,
                                accent,
                              ),
                            ] else ...[
                              _buildEmailCard(
                                context,
                                controller,
                                theme,
                                accent,
                              ),
                              const Spacer(),
                              const SizedBox(height: 22),
                              _buildDivider(theme),
                              const SizedBox(height: 16),
                              _GooglePillButton(
                                animation: _ambientController,
                                isDark: isDark,
                                isLoading: _googleBusy,
                                enabled:
                                    !_busy && controller.isCloudConfigured,
                                onPressed: _submitGoogle,
                              ),
                              const SizedBox(height: 4),
                            ],
                            if (!widget.isLaunchGate) ...[
                              const SizedBox(height: 12),
                              TextButton.icon(
                                onPressed: () => DataBackupSheet.show(context),
                                icon:
                                    const Icon(Icons.shield_outlined, size: 18),
                                label: const Text('OPEN LOCAL BACKUP & EXPORT'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Thumb-friendly rounded pill Google button with smooth spring tap & subtle glow pulse.
class _GooglePillButton extends StatefulWidget {
  const _GooglePillButton({
    required this.animation,
    required this.isDark,
    required this.isLoading,
    required this.enabled,
    required this.onPressed,
  });

  final Animation<double> animation;
  final bool isDark;
  final bool isLoading;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  State<_GooglePillButton> createState() => _GooglePillButtonState();
}

class _GooglePillButtonState extends State<_GooglePillButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bgColor = widget.isDark ? Colors.white : const Color(0xFF0F1B29);
    final fgColor = widget.isDark ? const Color(0xFF07090D) : Colors.white;

    return GestureDetector(
      onTapDown: widget.enabled
          ? (_) => setState(() => _pressed = true)
          : null,
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: widget.enabled
          ? (_) => setState(() => _pressed = false)
          : null,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: AnimatedBuilder(
          animation: widget.animation,
          builder: (context, child) {
            final pulse =
                (math.sin(widget.animation.value * 2 * math.pi) + 1) * 0.5;
            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                boxShadow: widget.enabled
                    ? [
                        BoxShadow(
                          color: const Color(0xFF4F6BFF).withValues(
                            alpha: (widget.isDark ? 0.22 : 0.14) + pulse * 0.12,
                          ),
                          blurRadius: 20 + pulse * 8,
                          offset: const Offset(-4, 6),
                        ),
                        BoxShadow(
                          color: const Color(0xFF2BD47D).withValues(
                            alpha: (widget.isDark ? 0.16 : 0.10) +
                                (1 - pulse) * 0.10,
                          ),
                          blurRadius: 18 + (1 - pulse) * 8,
                          offset: const Offset(4, 6),
                        ),
                      ]
                    : null,
              ),
              child: child,
            );
          },
          child: FilledButton(
            onPressed: widget.enabled ? widget.onPressed : null,
            style: FilledButton.styleFrom(
              backgroundColor: bgColor,
              foregroundColor: fgColor,
              minimumSize: const Size(double.infinity, 58),
              shape: const StadiumBorder(),
              elevation: 0,
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: widget.isLoading
                  ? SizedBox(
                      key: const ValueKey('google_loading'),
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        valueColor: AlwaysStoppedAnimation<Color>(fgColor),
                      ),
                    )
                  : Row(
                      key: const ValueKey('google_label'),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.g_mobiledata_rounded, size: 30),
                        const SizedBox(width: 6),
                        const Text(
                          'CONTINUE WITH GOOGLE',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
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

/// GPU-friendly animated ambient backdrop matching the Dose capsule icon palette.
class _DoseAmbientBackdrop extends StatelessWidget {
  const _DoseAmbientBackdrop({
    required this.animation,
    required this.isDark,
  });

  final Animation<double> animation;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final baseColor =
        isDark ? const Color(0xFF080B12) : const Color(0xFFF1F4FA);
    return IgnorePointer(
      child: ColoredBox(
        color: baseColor,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _DoseBackdropPainter(
              animation: animation,
              isDark: isDark,
            ),
          ),
        ),
      ),
    );
  }
}

class _DoseBackdropPainter extends CustomPainter {
  _DoseBackdropPainter({
    required this.animation,
    required this.isDark,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value * 2 * math.pi;

    // Electric-indigo orb drifting behind upper-left of the Dose capsule
    final indigoCenter = Offset(
      size.width * (0.28 + 0.08 * math.sin(t)),
      size.height * (0.18 + 0.04 * math.cos(t)),
    );
    final indigoRadius = size.width * 0.62;
    canvas.drawCircle(
      indigoCenter,
      indigoRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF4F6BFF).withValues(alpha: isDark ? 0.22 : 0.12),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: indigoCenter, radius: indigoRadius),
        ),
    );

    // Emerald-teal orb drifting behind right / lower half
    final emeraldCenter = Offset(
      size.width * (0.76 + 0.07 * math.cos(t * 0.9)),
      size.height * (0.34 + 0.06 * math.sin(t)),
    );
    final emeraldRadius = size.width * 0.56;
    canvas.drawCircle(
      emeraldCenter,
      emeraldRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF2BD47D).withValues(alpha: isDark ? 0.16 : 0.10),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: emeraldCenter, radius: emeraldRadius),
        ),
    );

    // Soft bottom glow framing the thumb-zone Google Sign-In pill
    final bottomCenter = Offset(
      size.width * (0.50 + 0.06 * math.sin(t * 0.8)),
      size.height * 0.94,
    );
    final bottomRadius = size.width * 0.58;
    canvas.drawCircle(
      bottomCenter,
      bottomRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF4F6BFF).withValues(alpha: isDark ? 0.14 : 0.07),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: bottomCenter, radius: bottomRadius),
        ),
    );

    // Subtle animated heartbeat ECG wave across upper canvas echoing the Dose icon
    final yBase = size.height * 0.20;
    final path = Path();
    const steps = 120;
    final phase = animation.value;
    for (var i = 0; i <= steps; i++) {
      final xNorm = i / steps;
      final x = xNorm * size.width;
      // Moving pulse window
      var d = (xNorm - phase).abs();
      if (d > 0.5) d = 1.0 - d;
      double spike = 0;
      if (d < 0.09) {
        final local = (xNorm - phase + (xNorm - phase < -0.5 ? 1 : (xNorm - phase > 0.5 ? -1 : 0))) / 0.09;
        spike = math.sin(local * math.pi * 2.5) * math.exp(-local * local * 6.5) * 26;
      }
      final gentle = math.sin(xNorm * math.pi * 2 + t) * 2.5;
      final y = yBase - spike + gentle;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            const Color(0xFF4F6BFF).withValues(alpha: isDark ? 0.34 : 0.22),
            const Color(0xFF2BD47D).withValues(alpha: isDark ? 0.38 : 0.24),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, yBase - 30, size.width, 60)),
    );
  }

  @override
  bool shouldRepaint(covariant _DoseBackdropPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
