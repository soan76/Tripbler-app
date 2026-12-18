import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/tab_provider.dart';
import '../providers/translation/photo_translation_provider.dart';
import '../providers/translation/translation_home_provider.dart';
import '../widgets/navigation/navigation_capture_controller.dart';

import 'photo_translation_screen.dart';
import 'translation_home_screen.dart';
import 'voice_translation_screen.dart';

/// 번역 탭: 기본 화면을 먼저 보이고, 카메라·음성 버튼을 누르면 카메라(결과 포함)·음성 번역 화면을 보인다.
class TranslationTabScreen extends ConsumerWidget {
  const TranslationTabScreen({super.key, this.navigationCapture});

  final NavigationCaptureController? navigationCapture;

  /// MainScreen 하단 탭에서 번역 탭의 인덱스.
  static const int tabIndex = 2;

  // 결과·진행 화면에서는 카메라 화면으로(재촬영과 같음), 카메라·음성 화면에서는 기본 화면으로 돌아간다.
  void _goBack(WidgetRef ref, TranslationTabView view) {
    if (view == TranslationTabView.camera &&
        ref.read(photoTranslationProvider).status !=
            PhotoTranslationStatus.idle) {
      ref.read(photoTranslationProvider.notifier).retake();
    } else {
      ref.read(translationTabViewProvider.notifier).close();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(translationTabViewProvider);
    final selected = ref.watch(
      tabProvider.select((state) => state.selectedIndex == tabIndex),
    );
    ref.listen(tabProvider, (previous, next) {
      // 다른 탭에 다녀오면 기본 화면부터 보인다. 끝난 사진 번역 결과는 유지한다.
      // 음성 번역 화면은 대화 카드를 유지하므로 그대로 둔다(듣던 발화는 화면이 버린다).
      if (previous?.selectedIndex == tabIndex &&
          next.selectedIndex != tabIndex &&
          ref.read(translationTabViewProvider) == TranslationTabView.camera &&
          ref.read(photoTranslationProvider).status !=
              PhotoTranslationStatus.completed) {
        ref.read(translationTabViewProvider.notifier).close();
      }
    });
    final voice = view == TranslationTabView.voice;

    return PopScope(
      canPop: !(selected && view != TranslationTabView.home),
      onPopInvokedWithResult: (didPop, _) {
        // 하단 메뉴가 펼쳐져 있으면 메뉴(BottomTabBar)만 접는다.
        final menuOpen = (navigationCapture?.expansion.value ?? 0) > 0;
        if (!didPop &&
            selected &&
            view != TranslationTabView.home &&
            !menuOpen) {
          _goBack(ref, view);
        }
      },
      child: IndexedStack(
        index: view.index,
        sizing: StackFit.expand,
        children: [
          TranslationHomeScreen(navigationCapture: navigationCapture),
          // 하단 메뉴의 현재 화면 버튼은 보이는 쪽 하나만 연결한다(음성 화면이면 마이크).
          PhotoTranslationScreen(
            navigationCapture: voice ? null : navigationCapture,
            active: view == TranslationTabView.camera,
            onBack: () => ref.read(translationTabViewProvider.notifier).close(),
          ),
          VoiceTranslationScreen(
            navigationCapture: voice ? navigationCapture : null,
            active: voice && selected,
            onBack: () => ref.read(translationTabViewProvider.notifier).close(),
          ),
        ],
      ),
    );
  }
}
