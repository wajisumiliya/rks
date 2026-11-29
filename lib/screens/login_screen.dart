import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_service.dart';
import '../services/notification_service.dart';
import 'admin_dashboard.dart';
import 'branch_dashboard.dart';
import 'employee_portal.dart';
import 'request_admin_dashboard.dart';

enum _LoginDesign { morning, afternoon, night }

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.showThemePreview = false});

  final bool showThemePreview;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final AppService service = AppService.instance;
  final usernameController = TextEditingController();
  final passwordController = TextEditingController();

  bool obscurePassword = true;
  bool loading = false;
  bool _lightsOn = false;
  Timer? _designTimer;
  _LoginDesign _design = _designAt(DateTime.now());

  static _LoginDesign _designAt(DateTime instant) {
    final hour = instant.toUtc().add(const Duration(hours: 8)).hour;
    if (hour >= 6 && hour < 12) return _LoginDesign.morning;
    if (hour >= 12 && hour < 18) return _LoginDesign.afternoon;
    return _LoginDesign.night;
  }

  late final _towerLighting = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  Future<void> _animateSignIn(dynamic user) async {
    if (!mounted || _lightsOn) return;
    setState(() {
      _towerLighting.stop();
      _lightsOn = true;
      loading = true;
    });
    if (!MediaQuery.disableAnimationsOf(context)) {
      await Future<void>.delayed(const Duration(milliseconds: 950));
    }
    if (mounted) _openCorrectPortal(user);
  }
  String? errorMessage;

  @override
  void initState() {
    super.initState();
    _designTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      final design = _designAt(DateTime.now());
      if (mounted && design != _design && !loading) {
        setState(() => _design = design);
      }
    });
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      await service.restore();

      if (!mounted) return;

      final user = service.currentUser;

      if (user != null) {
        _openCorrectPortal(user);
      }
    } catch (_) {
      // Session restoration failure is handled by the normal login flow.
    }
  }

  @override
  void dispose() {
    _designTimer?.cancel();
    _towerLighting.dispose();
    usernameController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  // ============================================================
  // LOGIN
  // ============================================================

  Future<void> _showForgotPasswordDialog() async {
    final username =
        TextEditingController(text: usernameController.text.trim());
    final identity = TextEditingController();
    final newPassword = TextEditingController();
    final confirmPassword = TextEditingController();
    String? resetToken;
    String? dialogError;
    bool submitting = false;
    bool obscureNew = true;
    bool obscureConfirm = true;

    final completed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> submit() async {
            if (submitting) return;
            if (resetToken == null) {
              if (username.text.trim().isEmpty ||
                  identity.text.trim().isEmpty) {
                setDialogState(
                    () => dialogError = 'Enter your username and IC number.');
                return;
              }
              setDialogState(() {
                submitting = true;
                dialogError = null;
              });
              final result = await service.verifyForgotPasswordIdentity(
                username: username.text,
                identityNumber: identity.text,
              );
              if (!dialogContext.mounted) return;
              setDialogState(() {
                submitting = false;
                if (result['ok'] == true && result['resetToken'] != null) {
                  resetToken = result['resetToken'].toString();
                } else {
                  dialogError = result['message']?.toString() ??
                      'The details entered do not match.';
                }
              });
              return;
            }

            if (newPassword.text.length < 8) {
              setDialogState(() =>
                  dialogError = 'Password must contain at least 8 characters.');
              return;
            }
            if (newPassword.text != confirmPassword.text) {
              setDialogState(() => dialogError = 'New passwords do not match.');
              return;
            }
            setDialogState(() {
              submitting = true;
              dialogError = null;
            });
            final result = await service.resetForgottenPassword(
              resetToken: resetToken!,
              newPassword: newPassword.text,
            );
            if (!dialogContext.mounted) return;
            if (result['ok'] == true) {
              Navigator.of(dialogContext).pop(true);
            } else {
              setDialogState(() {
                submitting = false;
                dialogError = result['message']?.toString() ??
                    'Unable to reset your password.';
              });
            }
          }

          InputDecoration fieldDecoration(String label, IconData icon) =>
              InputDecoration(
                  labelText: label,
                  prefixIcon: Icon(icon),
                  border: const OutlineInputBorder());

          return AlertDialog(
            title: Text(
                resetToken == null ? 'Forgot Password' : 'Create New Password'),
            content: SizedBox(
              width: 430,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(resetToken == null
                      ? 'Verify your account using the IC number in your employee record.'
                      : 'Identity verified. Choose a new password for your account.'),
                  const SizedBox(height: 18),
                  if (resetToken == null) ...[
                    TextField(
                        controller: username,
                        enabled: !submitting,
                        decoration: fieldDecoration(
                            'Username / Employee ID', Icons.person_outline)),
                    const SizedBox(height: 14),
                    TextField(
                        controller: identity,
                        enabled: !submitting,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => submit(),
                        decoration:
                            fieldDecoration('IC Number', Icons.badge_outlined)),
                  ] else ...[
                    TextField(
                        controller: newPassword,
                        enabled: !submitting,
                        obscureText: obscureNew,
                        decoration:
                            fieldDecoration('New Password', Icons.lock_outline)
                                .copyWith(
                                    suffixIcon: IconButton(
                                        onPressed: () => setDialogState(
                                            () => obscureNew = !obscureNew),
                                        icon: Icon(obscureNew
                                            ? Icons.visibility
                                            : Icons.visibility_off)))),
                    const SizedBox(height: 14),
                    TextField(
                        controller: confirmPassword,
                        enabled: !submitting,
                        obscureText: obscureConfirm,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => submit(),
                        decoration: fieldDecoration(
                                'Confirm New Password', Icons.lock_reset)
                            .copyWith(
                                suffixIcon: IconButton(
                                    onPressed: () => setDialogState(
                                        () => obscureConfirm = !obscureConfirm),
                                    icon: Icon(obscureConfirm
                                        ? Icons.visibility
                                        : Icons.visibility_off)))),
                  ],
                  if (dialogError != null) ...[
                    const SizedBox(height: 12),
                    Text(dialogError!,
                        style: const TextStyle(
                            color: Colors.red, fontWeight: FontWeight.w600)),
                  ],
                ]),
              ),
            ),
            actions: [
              TextButton(
                  onPressed:
                      submitting ? null : () => Navigator.pop(dialogContext),
                  child: const Text('CANCEL')),
              FilledButton(
                  onPressed: submitting ? null : submit,
                  child: submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(resetToken == null
                          ? 'VERIFY IDENTITY'
                          : 'RESET PASSWORD')),
            ],
          );
        },
      ),
    );
    username.dispose();
    identity.dispose();
    newPassword.dispose();
    confirmPassword.dispose();
    if (completed == true && mounted) {
      passwordController.clear();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Password reset successfully. Sign in with your new password.'),
        backgroundColor: Colors.green,
      ));
    }
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();

    final username = usernameController.text.trim();
    final password = passwordController.text;

    if (username.isEmpty) {
      _showError(
        'Please enter your username or Employee ID.',
      );
      return;
    }

    if (password.isEmpty) {
      _showError(
        'Please enter your password.',
      );
      return;
    }

    if (loading) return;

    setState(() {
      loading = true;
      errorMessage = null;
    });
    if (!MediaQuery.disableAnimationsOf(context)) {
      _towerLighting.repeat(reverse: true);
    }

    try {
      final result = await service.login(
        username,
        password,
      );

      if (!mounted) return;

      // ==========================================================
      // LOGIN FAILED
      // ==========================================================

      if (result != null && result != 'FIRST_LOGIN_PASSWORD_REQUIRED') {
        setState(() {
          loading = false;
          errorMessage = result;
        });


        return;
      }

      // ==========================================================
      // FIRST LOGIN
      //
      // The backend/app service has detected that the employee
      // must create a new password before opening the dashboard.
      // ==========================================================

      if (result == 'FIRST_LOGIN_PASSWORD_REQUIRED') {
        setState(() {
          loading = false;
        });

        await _showFirstLoginPasswordDialog();


        return;
      }

      // ==========================================================
      // NORMAL LOGIN SUCCESS
      // ==========================================================

      final user = service.currentUser;

      if (user == null) {
        setState(() {
          loading = false;

          errorMessage =
              'Login succeeded, but your account information could not be loaded.';
        });


        return;
      }

      setState(() {
        loading = false;
      });

      // Request-admin accounts do not represent an employee or branch device.
      // Notification setup must never prevent a successful login.
      if (!user.isRequestAdmin) {
        try {
          await NotificationService.registerCurrentDevice(
            employeeId: user.employeeId,
            branchId: user.branchId,
          );
        } catch (_) {
          // Device notification registration is best-effort.
        }
      }

      if (!mounted) return;
      await _animateSignIn(user);
    } catch (_) {
      if (!mounted) return;

      setState(() {
        loading = false;

        errorMessage = 'Unable to connect to the payroll server. '
            'Please check your connection and try again.';
      });
    } finally {
      if (mounted) _towerLighting.stop();
    }
  }

  // ============================================================
  // FIRST LOGIN PASSWORD CHANGE
  // ============================================================

  Future<void> _showFirstLoginPasswordDialog() async {
    final newPasswordController = TextEditingController();
    final confirmPasswordController = TextEditingController();
    bool savingPassword = false;
    bool obscureNewPassword = true;
    bool obscureConfirmPassword = true;
    String? dialogError;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: StatefulBuilder(
            builder: (context, setDialogState) {
              Future<void> savePassword() async {
                final newPassword = newPasswordController.text;
                final confirmPassword = confirmPasswordController.text;

                if (newPassword.length < 8) {
                  setDialogState(() {
                    dialogError =
                        'Password must contain at least 8 characters.';
                  });
                  return;
                }

                if (newPassword != confirmPassword) {
                  setDialogState(() {
                    dialogError = 'New passwords do not match.';
                  });
                  return;
                }

                if (newPassword == passwordController.text) {
                  setDialogState(() {
                    dialogError =
                        'Your new password must be different from the default password.';
                  });
                  return;
                }

                setDialogState(() {
                  savingPassword = true;
                  dialogError = null;
                });

                final result = await service.completeFirstLogin(newPassword);

                if (!mounted || !dialogContext.mounted) return;

                if (result != null) {
                  setDialogState(() {
                    savingPassword = false;
                    dialogError = result;
                  });
                  return;
                }

                Navigator.of(dialogContext).pop();
                passwordController.clear();

                final user = service.currentUser;
                if (user != null) {
                  try {
                    await NotificationService.registerCurrentDevice(
                      employeeId: user.employeeId,
                      branchId: user.branchId,
                    );
                  } catch (_) {
                    // Notification setup must not block first-login completion.
                  }
                  await _animateSignIn(user);
                }
              }

              return AlertDialog(
                title: const Row(
                  children: [
                    Icon(Icons.lock_reset_rounded),
                    SizedBox(width: 12),
                    Expanded(child: Text('Create Your New Password')),
                  ],
                ),
                content: SingleChildScrollView(
                  child: SizedBox(
                    width: 420,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'This is your first login. You must replace the default password before opening your dashboard.',
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: newPasswordController,
                          obscureText: obscureNewPassword,
                          enabled: !savingPassword,
                          autofocus: true,
                          decoration: _inputDecoration(
                            'New Password',
                            Icons.lock_outline,
                          ).copyWith(
                            helperText: 'Use at least 8 characters.',
                            suffixIcon: IconButton(
                              onPressed: () => setDialogState(() {
                                obscureNewPassword = !obscureNewPassword;
                              }),
                              icon: Icon(
                                obscureNewPassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: confirmPasswordController,
                          obscureText: obscureConfirmPassword,
                          enabled: !savingPassword,
                          onSubmitted: (_) {
                            if (!savingPassword) savePassword();
                          },
                          decoration: _inputDecoration(
                            'Retype New Password',
                            Icons.lock_outline,
                          ).copyWith(
                            suffixIcon: IconButton(
                              onPressed: () => setDialogState(() {
                                obscureConfirmPassword =
                                    !obscureConfirmPassword;
                              }),
                              icon: Icon(
                                obscureConfirmPassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                        ),
                        if (dialogError != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            dialogError!,
                            style: const TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: savingPassword ? null : savePassword,
                            icon: savingPassword
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.check_circle_outline),
                            label: Text(
                              savingPassword
                                  ? 'SAVING...'
                                  : 'SAVE PASSWORD & CONTINUE',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: savingPassword
                        ? null
                        : () {
                            service.cancelFirstLoginOtp();
                            Navigator.of(dialogContext).pop();
                          },
                    child: const Text('CANCEL'),
                  ),
                ],
              );
            },
          ),
        );
      },
    );

    newPasswordController.dispose();
    confirmPasswordController.dispose();
  }

  // ============================================================
  // PORTAL ROUTING
  // ============================================================

  void _openCorrectPortal(dynamic user) {
    if (!mounted) return;

    if (user.isAdmin) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => user.staffScope == 'requests'
              ? const RequestAdminDashboard()
              : const AdminDashboard(),
        ),
      );
      return;
    }

    if (user.isBranch) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const BranchPortal(),
        ),
      );
      return;
    }

    if (user.isEmployee) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const EmployeePortal(),
        ),
      );
      return;
    }

    setState(() {
      loading = false;

      errorMessage = 'Your account does not have a valid portal role.';
    });
  }

  // ============================================================
  // ERROR
  // ============================================================

  void _showError(String message) {
    if (!mounted) return;

    setState(() {
      errorMessage = message;
    });
  }


  InputDecoration _inputDecoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      border: const OutlineInputBorder(),
    );
  }

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF12243C);
    const red = Color(0xFFA3142B);
    const muted = Color(0xFF526279);
    final wide = MediaQuery.sizeOf(context).width >= 900;

    return Scaffold(
      backgroundColor: const Color(0xFFF0F4FA),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_design == _LoginDesign.morning)
            const CustomPaint(painter: _SignatureBackdrop())
          else
            Image.asset(
              _design == _LoginDesign.afternoon
                  ? 'assets/payroll_login_daylight.jpg'
                  : 'assets/payroll_login_background.jpg',
              fit: BoxFit.cover,
              alignment: Alignment.centerRight,
              excludeFromSemantics: true,
            ),
          if (_design == _LoginDesign.night)
          IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: _lightsOn ? 1 : 0),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 680),
              curve: Curves.easeOutCubic,
              builder: (context, light, _) => CustomPaint(
                painter: _OfficeLighting(
                  light,
                  loading && !_lightsOn,
                  _towerLighting,
                ),
              ),
            ),
          ),
          if (wide && _design == _LoginDesign.morning)
            const Align(
              alignment: Alignment(-.65, -.04),
              child: Text(
                'RK Success\nPayroll',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 55,
                  fontWeight: FontWeight.w700,
                  height: 1.04,
                ),
              ),
            ),
          if (wide)
            Positioned(
              top: 24,
              left: 24,
              child: SafeArea(
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Image.asset(
                      'assets/hasani_books_logo.jpg',
                      width: 160,
                      height: 88,
                      fit: BoxFit.contain,
                      semanticLabel: 'RK Success Sdn Bhd',
                    ),
                  ),
                ),
              ),
            ),
          SafeArea(
        child: Align(
          alignment: wide ? const Alignment(.72, 0) : Alignment.center,
          child: SingleChildScrollView(
            padding: EdgeInsets.all(wide ? 40 : 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 460),
              child: Material(
                color: Colors.white,
                elevation: 3,
                shadowColor: const Color(0x26203960),
                borderRadius: BorderRadius.circular(24),
                clipBehavior: Clip.antiAlias,
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.all(wide ? 46 : 24),
                        child: AutofillGroup(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Image.asset(
                                  'assets/hasani_books_logo.jpg',
                                  width: 250,
                                  height: 120,
                                    semanticLabel: 'RK Success',
                                  fit: BoxFit.contain,
                                ),
                              ),
                              const SizedBox(height: 22),
                              const Text('Sign in',
                                  style: TextStyle(
                                      color: navy,
                                      fontSize: 30,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 6),
                              const Text('Use your payroll account to continue.',
                                  style: TextStyle(color: muted)),
                              const SizedBox(height: 26),
                              TextField(
                                controller: usernameController,
                                enabled: !loading,
                                autofillHints: const [AutofillHints.username],
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Username or email',
                                  prefixIcon: Icon(Icons.person_outline),
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 16),
                              TextField(
                                controller: passwordController,
                                enabled: !loading,
                                autofillHints: const [AutofillHints.password],
                                obscureText: obscurePassword,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) {
                                  if (!loading) _login();
                                },
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  border: const OutlineInputBorder(),
                                  suffixIcon: IconButton(
                                    tooltip: obscurePassword
                                        ? 'Show password'
                                        : 'Hide password',
                                    icon: Icon(obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined),
                                    onPressed: () => setState(
                                        () => obscurePassword = !obscurePassword),
                                  ),
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: loading ? null : _showForgotPasswordDialog,
                                  child: const Text('Forgot password?'),
                                ),
                              ),
                              if (errorMessage != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Text(errorMessage!,
                                        style: TextStyle(
                                            color: Theme.of(context).colorScheme.error)),
                                  ),
                                ),
                              FilledButton(
                                onPressed: loading ? null : _login,
                                style: FilledButton.styleFrom(
                                  backgroundColor: red,
                                  minimumSize: const Size.fromHeight(50),
                                ),
                                child: loading
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Text('Sign in'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
          ),
        ],
      ),
    );
  }
}

class _OfficeLighting extends CustomPainter {
  _OfficeLighting(this.light, this.processing, this.colors)
      : super(repaint: colors);

  final double light;
  final bool processing;
  final Animation<double> colors;

  @override
  void paint(Canvas canvas, Size size) {
    // Match the background image's 2:1 aspect ratio and center-right cover.
    final width = size.width > size.height * 2 ? size.width : size.height * 2;
    final height = width / 2;
    final origin = Offset(size.width - width, (size.height - height) / 2);
    canvas.drawColor(
      Colors.black.withValues(alpha: .38 * (1 - light)),
      BlendMode.srcOver,
    );

    void glow(double x, double y, double radius, Color color, double opacity) {
      final center = origin + Offset(width * x, height * y);
      final area = Rect.fromCircle(center: center, radius: height * radius);
      canvas.drawOval(
        area,
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: opacity),
              color.withValues(alpha: 0),
            ],
          ).createShader(area),
      );
    }

    if (processing) {
      final intensity = .12 + .20 * Curves.easeInOut.transform(colors.value);
      const warmWhite = Color(0xFFFFEBD1);
      glow(.347, .225, .055, warmWhite, intensity);
      glow(.374, .24, .055, warmWhite, intensity);
    }

    if (processing || light > 0) {
      glow(.204, .348, .047, const Color(0xFFFFE3B2), .76);
      glow(.203, .382, .13, const Color(0xFFFFC674), .18 + light * .12);
      glow(.202, .642, .24, const Color(0xFFFFCC8A), .12 + light * .10);
    }
    glow(.35, .208, .11, const Color(0xFFF4DEAA), light * .52);
    glow(.367, .269, .15, const Color(0xFFFFE8B7), light * .32);
  }

  @override
  bool shouldRepaint(_OfficeLighting oldDelegate) => light != oldDelegate.light || processing != oldDelegate.processing;
}

class _SignatureBackdrop extends CustomPainter {
  const _SignatureBackdrop();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF142F53), Color(0xFF081529)],
        ).createShader(bounds),
    );
    final wire = Paint()
      ..color = const Color(0x557DA1CB)
      ..strokeWidth = 1;
    final w = size.width, h = size.height;
    final ridge = Offset(w * .06, h * .32);
    for (var i = 0; i < 10; i++) {
      final x = w * (.06 + i * .038);
      final y = ridge.dy + (x - ridge.dx) * .92;
      canvas.drawLine(Offset(x, y), Offset(x, h), wire);
    }
    for (var i = 0; i < 8; i++) {
      final y = h * (.32 + i * .09);
      canvas.drawLine(Offset(0, y + h * .10), Offset(ridge.dx, y), wire);
      canvas.drawLine(Offset(ridge.dx, y), Offset(w * .42, y + w * .33), wire);
    }
    canvas.drawLine(
      Offset(w * .34, h * .28),
      Offset(w * .57, 0),
      Paint()..color = const Color(0xFFC0243A)..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_SignatureBackdrop oldDelegate) => false;
}
