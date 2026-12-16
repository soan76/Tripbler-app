import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/tab_item.dart';
import '../providers/auth/auth_provider.dart';
import '../providers/schedule/schedule_alarm_provider.dart';
import '../providers/tab_provider.dart';
import '../providers/translation/photo_translation_provider.dart';
import '../providers/translation/translation_home_provider.dart';
import '../widgets/auth/session_restore_banner.dart';
import '../widgets/bottom_tab_bar.dart';
import '../widgets/navigation/app_top_bar.dart';
import '../widgets/navigation/keyboard_visibility.dart';
import '../widgets/navigation/navigation_capture_controller.dart';
import '../widgets/schedule/schedule_delete_all_action.dart';

import 'auth/login_screen.dart';
import 'coming_soon_screen.dart';
import 'duty_free_screen.dart';
import 'exchange_screen.dart';
import 'map_screen.dart';
import 'schedule_backup_screen.dart';
import 'schedule_screen.dart';
import 'translation_tab_screen.dart';
import 'user/user_page.dart';

// 메인 화면을 구성하는 StatelessWidget
class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();

  static const List<TabItem> tabs = [
    TabItem(label: '환율', icon: Icons.attach_money),
    TabItem(label: '지도', icon: Icons.map),
    TabItem(label: '번역', icon: Icons.translate),
    // 확장 메뉴(bottom-nav.md 10절).
    TabItem(label: '일정', icon: Icons.event_note),
    TabItem(label: '면세', icon: Icons.shopping_bag),
  ];
}

class _MainScreenState extends ConsumerState<MainScreen> {
  static const int _scheduleTabIndex = 3;

  final _capture = NavigationCaptureController();

  /// 앱이 다시 앞에 오면(설정에서 돌아온 경우 포함) 알림 권한과 예약을 다시 맞춘다.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.read(scheduleAlarmProvider.notifier).refresh(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _capture.dispose();
    super.dispose();
  }

  /// 상단 메뉴 버튼: 로그인했으면 내 정보, 아니면 로그인 화면을 연다.
  void _openAccount() {
    final isAuthenticated = ref.read(authProvider).isAuthenticated;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            isAuthenticated ? const UserPage() : const LoginScreen(),
      ),
    );
  }

  // 현재 선택된 화면 이름
  String _getScreenTitle(int selectedIndex) {
    switch (selectedIndex) {
      case 0:
        return '환율';

      case 1:
        return '맵';

      case 2:
        return '번역';

      case 3:
        return '일정';

      case 4:
        return '면세';

      default:
        return 'AI';
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabState = ref.watch(tabProvider);
    // 일정 알림 예약은 일정 탭을 열지 않아도 앱이 켜져 있는 동안 저장된 일정에 맞춘다.
    ref.listen(scheduleAlarmProvider, (_, _) {});
    // 세션 복구 배너에 쓰는 값만 읽는다. 배너가 없을 때의 로딩 변경이나 닉네임 같은
    // 다른 인증 필드가 바뀔 때는 화면 전체(탭 스택)를 다시 그리지 않는다.
    final restoreBanner = ref.watch(
      authProvider.select(
        (auth) => (
          show: auth.sessionRestoreFailed,
          retrying: auth.sessionRestoreFailed && auth.isLoading,
        ),
      ),
    );
    final colorScheme = Theme.of(context).colorScheme;

    final selectedIndex = tabState.selectedIndex;

    final isValidTabIndex =
        selectedIndex >= TabState.firstTabIndex &&
        selectedIndex < MainScreen.tabs.length;

    final stackIndex = isValidTabIndex ? selectedIndex : MainScreen.tabs.length;

    final showingPhotoResult = ref.watch(
      photoTranslationProvider.select(
        (state) => state.status != PhotoTranslationStatus.idle,
      ),
    );
    final inTranslation = selectedIndex == TranslationTabScreen.tabIndex;
    final translationView = ref.watch(translationTabViewProvider);
    // 번역 탭에서 카메라(결과 포함) 화면이 보이는지.
    final inCamera =
        inTranslation && translationView == TranslationTabView.camera;
    // 번역 탭에서 현재 화면 버튼이 촬영·음성 듣기 버튼인 화면(카메라·음성 번역)이 보이는지.
    final inCapture =
        inTranslation && translationView != TranslationTabView.home;
    final screenTitle = _getScreenTitle(selectedIndex);

    return KeyboardVisibility(
      child: Scaffold(
        backgroundColor: colorScheme.surface,

        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  // 번역 촬영 화면(기존·사진 번역 모두)은 카메라가 화면 전체를 채우고 위에 "Tripbler"를 두므로 상단 바를 숨긴다
                  // (목업 translation-camera.html). 내 정보는 다른 탭의 상단 메뉴 버튼으로 연다.
                  ValueListenableBuilder<bool>(
                    valueListenable: _capture.cameraScreen,
                    builder: (context, cameraScreen, child) =>
                        inCamera && (cameraScreen || showingPhotoResult)
                        ? const SizedBox.shrink()
                        : child!,
                    // 번역할 글을 입력하다 상단 바의 빈 곳을 누르면 키보드를 닫는다.
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      excludeFromSemantics: true,
                      onTap: () =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      child: AppTopBar(
                        title: screenTitle,
                        onMenuPressed: _openAccount,
                        // 일정 탭: 전체 삭제·보관함(설계 5-3, docs/mockups/schedule.md 4-2).
                        actions: selectedIndex == _scheduleTabIndex
                            ? [
                                const ScheduleDeleteAllAction(),
                                IconButton(
                                  key: const ValueKey('schedule-open-backup'),
                                  tooltip: ScheduleBackupScreen.title,
                                  onPressed: () =>
                                      ScheduleBackupScreen.open(context),
                                  icon: const Icon(Icons.inventory_2_outlined),
                                ),
                              ]
                            : const [],
                      ),
                    ),
                  ),

                  // 세션 만료가 확인되지 않은 오류로 세션 복구에 실패하면 상단 바 아래에서 다시 시도를 안내한다.
                  if (restoreBanner.show)
                    SessionRestoreBanner(
                      isRetrying: restoreBanner.retrying,
                      onRetry: ref
                          .read(authProvider.notifier)
                          .retryRestoreSession,
                    ),

                  Expanded(
                    child: IndexedStack(
                      index: stackIndex,
                      children: [
                        const ExchangeScreen(),
                        const MapScreen(),
                        // 번역 탭은 기본 화면(글 입력)과 사진 번역 화면(찍은 사진 위 흰 상자 결과)이다. 사진 번역 방식(기기 읽기 + 글자 번역,
                        // 사진 AI 번역, 개발용 가짜)은 photoAiTranslationProvider·photoFakeTranslationProvider가 정한다.
                        TranslationTabScreen(navigationCapture: _capture),
                        const ScheduleScreen(),
                        const DutyFreeScreen(),
                        // AI 버튼(홈)은 화면을 정하기 전까지 준비 중 화면을 보여 준다.
                        const ComingSoonScreen(title: 'AI'),
                      ],
                    ),
                  ),
                ],
              ),

              // 하단 메뉴는 펼치면 배경이 화면 전체로 커지므로 본문 전체 크기를 받는다(빈 곳은 아래 화면이 받는다).
              Positioned.fill(
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    _capture.action,
                    _capture.busy,
                    _capture.cameraScreen,
                    _capture.kind,
                  ]),
                  // 번역할 글을 입력하는 동안에는 메뉴가 입력 카드를 가리지 않게 숨긴다.
                  builder: (context, _) => Visibility(
                    visible: !(inTranslation && KeyboardVisibility.of(context)),
                    maintainState: true,
                    child: BottomTabBar(
                      tabs: MainScreen.tabs,
                      selectedIndex: selectedIndex,
                      isHomeSelected: tabState.isHomeSelected,
                      onTabTap: ref.read(tabProvider.notifier).selectTab,
                      onHomeTap: ref.read(tabProvider.notifier).selectHome,
                      onCurrentScreenTap: inCapture
                          ? _capture.action.value
                          : null,
                      isCapturing: inCapture && _capture.busy.value,
                      isCaptureScreen: inCapture && _capture.cameraScreen.value,
                      captureKind: _capture.kind.value,
                      // 카메라 화면은 사진·미리보기를 만지는 일이 잦아 바깥 누르기로 메뉴를 접지 않는다.
                      // 음성 번역 화면은 마이크를 늘 보인다.
                      alwaysShowIcon: inCapture,
                      onExpansionChanged: (value) =>
                          _capture.expansion.value = value,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
