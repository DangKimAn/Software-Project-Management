import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/errors/app_failure.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../domain/entities/user.dart';
import '../view_models/auth_notifier.dart';

class VerifyEmailScreen extends ConsumerStatefulWidget {
  final String email;
  final String registrationTicket;
  final String? redirectTo;

  const VerifyEmailScreen({
    super.key,
    required this.email,
    required this.registrationTicket,
    this.redirectTo,
  });

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  static const int _otpLength = 6;
  static const int _otpResendSeconds = 60;

  final _formKey = GlobalKey<FormState>();
  final _otpController = TextEditingController();

  int _resendCountdown = _otpResendSeconds;
  Timer? _resendTimer;
  bool _isLoading = false;
  String? _errorMessage;
  late String _registrationTicket;

  @override
  void initState() {
    super.initState();
    _registrationTicket = widget.registrationTicket;
    _startResendTimer();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  String _resolveErrorMessage(Object error) {
    if (error is AppFailure) {
      return error.message;
    }
    return error.toString().replaceFirst('Exception: ', '');
  }

  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() {
      _resendCountdown = _otpResendSeconds;
    });
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_resendCountdown <= 1) {
        timer.cancel();
        setState(() {
          _resendCountdown = 0;
        });
      } else {
        setState(() {
          _resendCountdown--;
        });
      }
    });
  }

  bool get _isOtpComplete => _otpController.text.trim().length == _otpLength;

  void _navigateAfterAuth(User user) {
    final target = AuthNotifier.resolvePostAuthRedirectPath(
      user,
      redirectTo: widget.redirectTo,
    );
    context.go(target);
  }

  Future<void> _handleConfirm() async {
    if (_isLoading) return;
    if (!_isOtpComplete) {
      setState(() {
        _errorMessage = 'Vui lòng nhập đủ $_otpLength chữ số OTP';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final user = await ref.read(authNotifierProvider.notifier).confirmRegister(
            registrationTicket: _registrationTicket,
            otp: _otpController.text.trim(),
          );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Xác thực tài khoản thành công!'),
            backgroundColor: AppColors.successGreen,
          ),
        );
        _navigateAfterAuth(user);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = _resolveErrorMessage(e);
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleResendOtp() async {
    if (_resendCountdown > 0 || _isLoading) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await ref.read(authNotifierProvider.notifier).resendRegisterOtp(
            identifier: widget.email,
          );

      if (mounted) {
        _startResendTimer();
        setState(() {
          _isLoading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Mã OTP mới đã được gửi vào email của bạn.'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = _resolveErrorMessage(e);
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceBase,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, color: AppColors.iconStrong),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/dang-ky');
            }
          },
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s24),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: const BoxDecoration(
                        color: AppColors.brandSoft,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.mailCheck,
                        size: 32,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),
                  Text(
                    'Xác thực tài khoản',
                    style: AppTypography.displayMedium.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.textStrong,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.s8),
                  Text(
                    'Chúng tôi đã gửi mã xác thực 6 chữ số đến địa chỉ email:',
                    style: AppTypography.body.copyWith(
                      color: AppColors.textMuted,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.s8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s12,
                      vertical: AppSpacing.s8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      widget.email,
                      style: AppTypography.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textStrong,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s24),

                  if (_errorMessage != null) ...[
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.s12),
                      margin: const EdgeInsets.only(bottom: AppSpacing.s16),
                      decoration: BoxDecoration(
                        color: AppColors.errorSoft,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            LucideIcons.circleAlert,
                            color: AppColors.iconStrong,
                            size: 20,
                          ),
                          const SizedBox(width: AppSpacing.s8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: AppTypography.caption.copyWith(
                                color: AppColors.errorRed,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  TextFormField(
                    controller: _otpController,
                    readOnly: _isLoading,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 8,
                    ),
                    enableSuggestions: false,
                    autocorrect: false,
                    enableIMEPersonalizedLearning: false,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(_otpLength),
                    ],
                    decoration: InputDecoration(
                      hintText: '------',
                      hintStyle: const TextStyle(
                        letterSpacing: 8,
                        color: AppColors.textMuted,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    onChanged: (val) {
                      setState(() {
                        if (_errorMessage != null) _errorMessage = null;
                      });
                      if (val.trim().length == _otpLength) {
                        _handleConfirm();
                      }
                    },
                  ),

                  const SizedBox(height: AppSpacing.s16),

                  Align(
                    alignment: Alignment.center,
                    child: TextButton.icon(
                      onPressed: _resendCountdown > 0 || _isLoading
                          ? null
                          : _handleResendOtp,
                      icon: const Icon(
                        LucideIcons.refreshCw,
                        size: 16,
                      ),
                      label: Text(
                        _resendCountdown > 0
                            ? 'Gửi lại sau 00:${_resendCountdown.toString().padLeft(2, '0')}'
                            : 'Gửi lại mã OTP',
                        style: AppTypography.caption.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: AppSpacing.s24),

                  AppButton(
                    text: _isLoading ? 'Đang kích hoạt...' : 'Xác nhận kích hoạt',
                    isLoading: _isLoading,
                    onPressed: _isOtpComplete ? _handleConfirm : null,
                  ),

                  const SizedBox(height: AppSpacing.s16),

                  Center(
                    child: TextButton(
                      onPressed: () {
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go('/dang-ky');
                        }
                      },
                      child: Text(
                        'Đổi địa chỉ email khác',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textMuted,
                          decoration: TextDecoration.underline,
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
    );
  }
}
