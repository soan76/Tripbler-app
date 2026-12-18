import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth/auth_provider.dart';
import '../settings_screen.dart';
import 'signup_screen.dart';
import 'find_id_screen.dart';
import 'find_password_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.onSkip});

  /// 앱 시작 로그인 화면일 때 [AuthGate]가 넘기는 건너뛰기 동작.
  ///
  /// 있으면 시작 화면으로 보인다: 뒤로 가기 대신 '로그인 없이 둘러보기'를 두고,
  /// 로그인에 성공해도 화면을 닫지 않는다(인증 상태를 보고 [AuthGate]가 메인으로 바꾼다).
  final VoidCallback? onSkip;

  bool get _isStartScreen => onSkip != null;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final TextEditingController _loginIdController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  final FocusNode _loginIdFocusNode = FocusNode();
  final FocusNode _passwordFocusNode = FocusNode();

  bool _obscurePassword = true;

  bool _loginIdHasError = false;
  bool _passwordHasError = false;

  @override
  void dispose() {
    _loginIdController.dispose();
    _passwordController.dispose();

    _loginIdFocusNode.dispose();
    _passwordFocusNode.dispose();

    super.dispose();
  }

  Future<void> _login() async {
    final loginId = _loginIdController.text.trim();
    final password = _passwordController.text;

    final loginIdMissing = loginId.isEmpty;
    final passwordMissing = password.isEmpty;

    if (loginIdMissing || passwordMissing) {
      setState(() {
        _loginIdHasError = loginIdMissing;
        _passwordHasError = passwordMissing;
      });

      _showMessage('아이디와 비밀번호를 입력해 주세요.');
      return;
    }

    setState(() {
      _loginIdHasError = false;
      _passwordHasError = false;
    });

    FocusScope.of(context).unfocus();

    final success = await ref
        .read(authProvider.notifier)
        .login(loginId: loginId, password: password);

    if (!mounted) {
      return;
    }

    if (success) {
      if (!widget._isStartScreen) {
        Navigator.of(context).pop();
      }
    } else {
      // 로그인 인증 실패 시 어느 값이 틀렸는지는
      // 보안상 구분하지 않으므로 두 입력칸 모두 오류 표시
      setState(() {
        _loginIdHasError = true;
        _passwordHasError = true;
      });

      final message = ref.read(authProvider).errorMessage;

      if (message != null) {
        _showMessage(message);
      }
    }
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);

    messenger.clearSnackBars();

    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final isLoading = ref.watch(authProvider.select((auth) => auth.isLoading));

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading: widget._isStartScreen
            ? null
            : IconButton(
                onPressed: isLoading
                    ? null
                    : () {
                        Navigator.of(context).pop();
                      },
                icon: const Icon(Icons.arrow_back),
              ),
        // 로그인하지 않아도 설정(자릿수, 화면 모드 등)을 바꿀 수 있게 한다.
        actions: [
          IconButton(
            key: const ValueKey('login-open-settings'),
            tooltip: '설정',
            onPressed: isLoading
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SettingsScreen(),
                    ),
                  ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          // 키보드가 아래쪽 버튼(둘러보기 등)을 가리면 화면을 끌어 키보드를 내릴 수 있게 한다.
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 36),

                  // 앱 이름
                  Text(
                    'Tripbler',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                      color: colorScheme.onSurface,
                    ),
                  ),

                  const SizedBox(height: 48),

                  // 아이디
                  TextField(
                    controller: _loginIdController,
                    focusNode: _loginIdFocusNode,
                    enabled: !isLoading,
                    keyboardType: TextInputType.text,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.username],
                    onChanged: (_) {
                      if (_loginIdHasError) {
                        setState(() {
                          _loginIdHasError = false;
                        });
                      }
                    },
                    onSubmitted: (_) {
                      _passwordFocusNode.requestFocus();
                    },
                    decoration: _buildInputDecoration(
                      context: context,
                      hintText: '아이디',
                      hasError: _loginIdHasError,
                    ),
                  ),

                  const SizedBox(height: 10),

                  // 비밀번호
                  TextField(
                    controller: _passwordController,
                    focusNode: _passwordFocusNode,
                    enabled: !isLoading,
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.password],
                    onChanged: (_) {
                      if (_passwordHasError) {
                        setState(() {
                          _passwordHasError = false;
                        });
                      }
                    },
                    onSubmitted: (_) {
                      if (!ref.read(authProvider).isLoading) {
                        _login();
                      }
                    },
                    decoration: _buildInputDecoration(
                      context: context,
                      hintText: '비밀번호',
                      hasError: _passwordHasError,
                      suffixIcon: IconButton(
                        onPressed: () {
                          setState(() {
                            _obscurePassword = !_obscurePassword;
                          });
                        },
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  // 로그인 버튼
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed: isLoading ? null : _login,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                        disabledBackgroundColor: colorScheme.primary.withValues(
                          alpha: 0.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: isLoading
                          ? SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: colorScheme.onPrimary,
                              ),
                            )
                          : const Text(
                              '로그인',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ),

                  const SizedBox(height: 28),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      TextButton(
                        onPressed: isLoading
                            ? null
                            : () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const FindIdScreen(),
                                  ),
                                );
                              },
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          '아이디 찾기',
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),

                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          '|',
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.outlineVariant,
                          ),
                        ),
                      ),

                      TextButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const FindPasswordScreen(),
                            ),
                          );
                        },
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          '비밀번호 찾기',
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 36),

                  Divider(color: colorScheme.outlineVariant),

                  const SizedBox(height: 22),

                  // 회원가입
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '계정이 없으신가요? ',
                        style: TextStyle(
                          fontSize: 14,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),

                      GestureDetector(
                        onTap: isLoading
                            ? null
                            : () async {
                                ref.read(authProvider.notifier).clearError();

                                final success = await Navigator.of(context)
                                    .push<bool>(
                                      MaterialPageRoute(
                                        builder: (_) => const SignupScreen(),
                                      ),
                                    );

                                if (!context.mounted) {
                                  return;
                                }

                                if (success == true) {
                                  _showMessage('회원가입이 완료되었습니다. 로그인해 주세요.');
                                }
                              },
                        child: Text(
                          '회원가입',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),

                  // 시작 화면에서는 로그인보다 한 단계 낮은 두 번째 선택지다.
                  // 폭 전체·높이 48로 한 손으로도 누르기 쉽게 하고, 글자는
                  // onSurface로 밝은 야외에서도 읽히게 한다(강조색은 로그인 버튼에만).
                  if (widget.onSkip case final onSkip?) ...[
                    const SizedBox(height: 16),
                    TextButton(
                      key: const ValueKey('login-skip'),
                      onPressed: isLoading ? null : onSkip,
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        foregroundColor: colorScheme.onSurface,
                      ),
                      child: const Text(
                        '로그인 없이 둘러보기',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],

                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _buildInputDecoration({
    required BuildContext context,
    required String hintText,
    Widget? suffixIcon,
    bool hasError = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
      filled: true,
      fillColor: colorScheme.surface,
      suffixIcon: suffixIcon,

      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),

      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color: hasError ? colorScheme.error : colorScheme.outlineVariant,
          width: hasError ? 1.5 : 1,
        ),
      ),

      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color: hasError ? colorScheme.error : colorScheme.primary,
          width: 1.5,
        ),
      ),

      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color: hasError ? colorScheme.error : colorScheme.outlineVariant,
        ),
      ),
    );
  }
}
