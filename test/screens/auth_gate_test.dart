import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/main.dart' show TripblerApp, buildAppScope;
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/screens/auth/auth_gate.dart';
import 'package:tripbler/screens/auth/login_screen.dart';

import '../helpers/fake_auth_notifier.dart';

/// 세션 복구를 테스트가 직접 끝내는 가짜 인증 상태. 로그인은 항상 성공한다.
class _RestoringAuthNotifier extends FakeAuthNotifier {
  int restoreCalls = 0;

  @override
  AuthState build() => const AuthState();

  @override
  Future<void> restoreSession() async => restoreCalls++;

  /// 저장된 토큰으로 자동 로그인에 성공했다.
  void restoredSignedIn() {
    state = state.copyWith(isInitialized: true, isAuthenticated: true);
  }

  /// 저장된 로그인이 없거나 세션 만료로 토큰을 지웠다.
  void restoredSignedOut() {
    state = state.withoutUser().copyWith(isInitialized: true);
  }

  /// 일시적 오류로 복구에 실패해 토큰을 남겼다.
  void restoreFailed() {
    state = state.withoutUser().copyWith(
      isInitialized: true,
      sessionRestoreFailed: true,
    );
  }

  @override
  Future<bool> login({
    required String loginId,
    required String password,
  }) async {
    signIn();
    return true;
  }
}

const _mainKey = ValueKey('main');

void main() {
  late _RestoringAuthNotifier auth;

  Future<void> pumpGate(WidgetTester tester) async {
    auth = _RestoringAuthNotifier();
    await tester.pumpWidget(
      buildAppScope(
        overrides: [authProvider.overrideWith(() => auth)],
        child: const TripblerApp(
          home: AuthGate(main: Scaffold(key: _mainKey)),
        ),
      ),
    );
    await tester.pump();
  }

  Finder startLogin() => find.byType(LoginScreen);
  Finder mainScreen() => find.byKey(_mainKey);

  testWidgets('토큰 확인 중에는 로딩만 보이고 복구를 한 번 요청한다', (tester) async {
    await pumpGate(tester);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(startLogin(), findsNothing);
    expect(mainScreen(), findsNothing);
    expect(auth.restoreCalls, 1);
  });

  testWidgets('자동 로그인에 성공하면 바로 메인 화면을 보인다', (tester) async {
    await pumpGate(tester);
    auth.restoredSignedIn();
    await tester.pump();

    expect(mainScreen(), findsOneWidget);
    expect(startLogin(), findsNothing);
  });

  testWidgets('로그인 상태가 아니면 시작 로그인 화면을 먼저 보인다', (tester) async {
    await pumpGate(tester);
    auth.restoredSignedOut();
    await tester.pump();

    expect(startLogin(), findsOneWidget);
    expect(mainScreen(), findsNothing);
    // 시작 화면에는 뒤로 가기 대신 건너뛰기가 있다.
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.byKey(const ValueKey('login-skip')), findsOneWidget);
  });

  testWidgets('일시적 오류로 복구에 실패하면 메인 화면(다시 시도 배너)으로 간다', (tester) async {
    await pumpGate(tester);
    auth.restoreFailed();
    await tester.pump();

    expect(mainScreen(), findsOneWidget);
    expect(startLogin(), findsNothing);
  });

  testWidgets('시작 로그인 화면에서 로그인하면 메인 화면으로 가고, 로그아웃해도 메인에 남는다', (tester) async {
    await pumpGate(tester);
    auth.restoredSignedOut();
    await tester.pump();

    await tester.enterText(find.byType(TextField).at(0), 'traveler');
    await tester.enterText(find.byType(TextField).at(1), 'password');
    await tester.tap(find.text('로그인'));
    await tester.pumpAndSettle();

    expect(mainScreen(), findsOneWidget);
    expect(startLogin(), findsNothing);

    auth.signOut();
    await tester.pump();

    expect(mainScreen(), findsOneWidget);
    expect(startLogin(), findsNothing);
  });

  testWidgets('건너뛰면 비로그인으로 메인 화면을 보인다', (tester) async {
    await pumpGate(tester);
    auth.restoredSignedOut();
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('login-skip')));
    await tester.pump();

    expect(mainScreen(), findsOneWidget);
    expect(auth.isAuthenticated, isFalse);
  });

  testWidgets('메인에서 연 로그인 화면은 그대로 뒤로 가기가 있고 성공하면 닫힌다', (tester) async {
    await pumpGate(tester);
    auth.restoredSignedOut();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('login-skip')));
    await tester.pump();

    Navigator.of(
      tester.element(mainScreen()),
    ).push(MaterialPageRoute<void>(builder: (_) => const LoginScreen()));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    expect(find.byKey(const ValueKey('login-skip')), findsNothing);

    await tester.enterText(find.byType(TextField).at(0), 'traveler');
    await tester.enterText(find.byType(TextField).at(1), 'password');
    await tester.tap(find.text('로그인'));
    await tester.pumpAndSettle();

    expect(startLogin(), findsNothing);
    expect(mainScreen(), findsOneWidget);
  });
}
