import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/main.dart' show TripblerApp;
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/map/map_provider.dart';
import 'package:tripbler/providers/tab_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/screens/main_screen.dart';
import 'package:tripbler/screens/photo_translation_screen.dart';
import 'package:tripbler/screens/translation_home_screen.dart';
import 'package:tripbler/screens/translation_screen.dart';
import 'package:tripbler/screens/voice_translation_screen.dart';
import 'package:tripbler/widgets/bottom_tab_bar.dart';
import 'package:tripbler/widgets/navigation/app_top_bar.dart';
import 'package:tripbler/widgets/translation/photo/photo_capture_view.dart';
import 'package:tripbler/widgets/translation/photo/photo_result_view.dart';
import 'package:tripbler/services/local_storage_service.dart';

import '../crypto/crypto_test.dart' show makeApi, FiatApi;
import '../helpers/exchange_handles.dart';
import '../helpers/fake_camera_platform.dart';
import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_place_api.dart';

// 번역 탭(2)은 기본 화면을 먼저 보이고, 카메라 버튼으로 사진 번역 화면을 연다(docs/mockups/translation-home.md).
// 하네스는 main_screen_coming_soon_test.dart의 _pumpMain을 그대로 옮겼다.

/// 메인 화면을 [tab] 탭으로 띄운다(main_screen_capture_test.dart와 같은 하네스).
Future<ProviderContainer> _pumpMain(
  WidgetTester tester, {
  required int tab,
  int permission = 0,
}) async {
  // 지도 위젯은 테스트 환경에서 지도 ID를 고르다 UnsupportedError를 낸다(map_tab_session_test 참고).
  final reportError = FlutterError.onError;
  addTearDown(() => FlutterError.onError = reportError);
  FlutterError.onError = (details) {
    final fromMapId =
        details.exception is UnsupportedError &&
        details.stack.toString().contains('MapIdConfig');
    if (!fromMapId) reportError?.call(details);
  };

  SharedPreferences.setMockInitialValues({});
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
  final messenger = tester.binding.defaultBinaryMessenger;
  // PermissionStatus 번호: 0 거부, 1 허용.
  messenger.setMockMethodCallHandler(permissions, (call) async => permission);
  addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));
  final camera = CameraPlatform.instance;
  CameraPlatform.instance = _camera = FakeCameraPlatform();
  addTearDown(() => CameraPlatform.instance = camera);

  final cryptoApi = makeApi();
  final fiatApi = FiatApi();
  addTearDown(() {
    cryptoApi.dispose();
    fiatApi.dispose();
  });
  final container = ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      ...exchangeOverrides(
        fiatApi: fiatApi,
        cryptoApi: cryptoApi,
        storage: LocalStorageService(),
      ),
      authProvider.overrideWith(FakeAuthNotifier.new),
      placeApiServiceProvider.overrideWithValue(HeldPlaceApi()),
      authorizedRequestRunnerProvider.overrideWithValue(passThroughRunner),
    ],
  );
  container.read(tabProvider.notifier).selectTab(tab);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const TripblerApp(home: MainScreen()),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
  return container;
}

late FakeCameraPlatform _camera;

void main() {
  testWidgets('번역 탭을 고르면 기본 화면이 보이고 카메라는 켜지 않는다', (tester) async {
    await _pumpMain(tester, tab: 2, permission: 1);

    expect(find.byType(TranslationHomeScreen), findsOneWidget);
    expect(find.byType(PhotoTranslationScreen), findsNothing);
    expect(_camera.initializedCameraIds, isEmpty);
    expect(find.byType(AppTopBar), findsOneWidget);
    expect(find.byType(TranslationScreen), findsNothing);
  });

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<ProviderContainer> openCamera(WidgetTester tester) async {
    final container = await _pumpMain(tester, tab: 2, permission: 1);
    await tester.tap(find.byTooltip(TranslationHomeScreen.cameraTooltip));
    await flush(tester);
    expect(find.byType(PhotoCaptureView), findsOneWidget);
    return container;
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await flush(tester);
  }

  testWidgets('뒤로 버튼과 기기 뒤로 가기로 카메라에서 기본 화면에 돌아오고 글을 유지한다', (tester) async {
    await _pumpMain(tester, tab: 2, permission: 1);
    await tester.enterText(find.byType(TextField), 'hello');
    for (final useButton in [true, false]) {
      await tester.tap(find.byTooltip(TranslationHomeScreen.cameraTooltip));
      await flush(tester);
      expect(find.byType(PhotoCaptureView), findsOneWidget);
      expect(find.byType(AppTopBar), findsNothing);
      if (useButton) {
        await tester.tap(find.byTooltip(PhotoCaptureView.backTooltip));
      } else {
        await tester.binding.handlePopRoute();
      }
      await flush(tester);
      expect(find.byType(PhotoCaptureView), findsNothing);
      expect(find.text('hello'), findsOneWidget);
    }
    expect(
      tester.widget<BottomTabBar>(find.byType(BottomTabBar)).alwaysShowIcon,
      isFalse,
    );
    await unmount(tester);
  });

  testWidgets('결과 화면에서 뒤로 가면 카메라로, 한 번 더 가면 기본 화면으로 간다', (tester) async {
    final container = await openCamera(tester);
    final notifier = container.read(photoTranslationProvider.notifier);
    // 사진 파일이 없어 준비에 실패한 결과 화면으로 확인한다.
    await tester.runAsync(() => notifier.processPhoto('missing.jpg'));
    await flush(tester);
    expect(find.byType(PhotoResultView), findsOneWidget);

    await tester.binding.handlePopRoute();
    await flush(tester);
    expect(find.byType(PhotoCaptureView), findsOneWidget);

    await tester.binding.handlePopRoute();
    await flush(tester);
    expect(find.byType(PhotoTranslationScreen), findsNothing);
    expect(find.byType(TranslationHomeScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('카메라를 켠 채 다른 탭에 다녀오면 기본 화면부터 보인다', (tester) async {
    final container = await openCamera(tester);
    final starts = _camera.initializedCameraIds.length;
    container.read(tabProvider.notifier).selectTab(0);
    await flush(tester);
    container.read(tabProvider.notifier).selectTab(2);
    await flush(tester);
    expect(find.byType(TranslationHomeScreen), findsOneWidget);
    expect(container.read(translationTabViewProvider), TranslationTabView.home);
    expect(_camera.initializedCameraIds, hasLength(starts));
    await unmount(tester);
  });

  testWidgets('카메라 권한 안내 화면에서도 뒤로 갈 수 있다', (tester) async {
    await _pumpMain(tester, tab: 2);
    await tester.tap(find.byTooltip(TranslationHomeScreen.cameraTooltip));
    await flush(tester);
    expect(find.byType(PhotoCaptureView), findsNothing);
    await tester.tap(find.byTooltip(PhotoCaptureView.backTooltip));
    await flush(tester);
    expect(find.byType(TranslationHomeScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('음성 번역 화면에서 뒤로 버튼과 기기 뒤로 가기로 기본 화면에 돌아온다', (tester) async {
    final container = await _pumpMain(tester, tab: 2, permission: 1);
    for (final useButton in [true, false]) {
      await tester.tap(find.byTooltip(TranslationHomeScreen.voiceTooltip));
      await flush(tester);
      expect(
        container.read(translationTabViewProvider),
        TranslationTabView.voice,
      );
      if (useButton) {
        await tester.tap(find.byTooltip(VoiceTranslationScreen.backTooltip));
      } else {
        await tester.binding.handlePopRoute();
      }
      await flush(tester);
      expect(
        container.read(translationTabViewProvider),
        TranslationTabView.home,
      );
    }
    await unmount(tester);
  });

  testWidgets('글을 입력하는 동안 하단 메뉴를 숨기고 상단 바를 누르면 초점을 뺀다', (tester) async {
    await _pumpMain(tester, tab: 2);
    await tester.showKeyboard(find.byType(TextField));
    tester.view.viewInsets = FakeViewPadding(
      bottom: 250 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.reset);
    await flush(tester);
    expect(find.byType(BottomTabBar), findsNothing);

    await tester.tapAt(tester.getCenter(find.byType(AppTopBar)));
    tester.view.viewInsets = FakeViewPadding.zero;
    await flush(tester);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isFalse,
    );
    expect(find.byType(BottomTabBar), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('카메라에서 메뉴를 펼친 채 뒤로 가면 메뉴부터 접고 카메라는 유지한다', (tester) async {
    final container = await openCamera(tester);
    final menu = find.byKey(const ValueKey('bottom-menu-current-button'));
    await tester.drag(menu, const Offset(0, -200));
    await flush(tester);
    await flush(tester);
    final expansion = tester
        .widget<PhotoTranslationScreen>(find.byType(PhotoTranslationScreen))
        .navigationCapture!
        .expansion;
    expect(expansion.value, 1);

    await tester.binding.handlePopRoute();
    await flush(tester);
    await flush(tester);
    expect(expansion.value, 0);
    expect(
      container.read(translationTabViewProvider),
      TranslationTabView.camera,
    );

    await tester.binding.handlePopRoute();
    await flush(tester);
    expect(container.read(translationTabViewProvider), TranslationTabView.home);
    await unmount(tester);
  });
}
