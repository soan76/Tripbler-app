import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth/auth_provider.dart';
import '../main_screen.dart';
import 'login_screen.dart';

/// 앱 시작 화면을 정한다.
///
/// - 저장된 토큰을 확인하는 동안 로딩을 보인다.
/// - 로그인 상태가 아니면(저장된 로그인이 없거나 세션 만료로 토큰을 지운 경우) 시작 로그인
///   화면을 먼저 보인다. 로그인하거나 건너뛰면 메인 화면으로 간다.
/// - 자동 로그인에 성공했거나, 일시적 오류로 복구에 실패해 토큰이 남은 경우
///   ([AuthState.sessionRestoreFailed], 메인 화면이 다시 시도 배너를 보임)는 바로 메인으로 간다.
/// - 메인 화면으로 간 뒤에는 로그아웃·세션 만료가 돼도 이번 실행 동안 메인에 남는다.
class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key, this.main = const MainScreen()});

  /// 메인 화면. 테스트에서 가벼운 화면으로 바꾼다.
  final Widget main;

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

enum _GateStage { restoring, startLogin, main }

class _AuthGateState extends ConsumerState<AuthGate> {
  _GateStage _stage = _GateStage.restoring;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }

      ref.read(authProvider.notifier).restoreSession();
    });
  }

  void _skipLogin() {
    setState(() => _stage = _GateStage.main);
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(
      authProvider.select(
        (auth) => (
          initialized: auth.isInitialized,
          signedIn: auth.isAuthenticated,
          restoreFailed: auth.sessionRestoreFailed,
        ),
      ),
    );

    // 단계는 앞으로만 간다(복구 중 → 시작 로그인 → 메인). 지금 인증 상태로 다음 단계를
    // 정할 뿐이라 같은 상태로 다시 그려도 결과가 같다.
    if (_stage == _GateStage.restoring && auth.initialized) {
      _stage = auth.signedIn || auth.restoreFailed
          ? _GateStage.main
          : _GateStage.startLogin;
    }
    if (_stage == _GateStage.startLogin && auth.signedIn) {
      _stage = _GateStage.main;
    }

    return switch (_stage) {
      _GateStage.restoring => const _RestoringView(),
      _GateStage.startLogin => LoginScreen(onSkip: _skipLogin),
      _GateStage.main => widget.main,
    };
  }
}

/// 저장된 로그인을 확인하는 동안의 화면. 토큰 재발급으로 몇 초 걸릴 수 있어
/// 무엇을 기다리는지 문구로 알린다.
class _RestoringView extends StatelessWidget {
  const _RestoringView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(
                  '로그인 정보를 확인하고 있어요',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
