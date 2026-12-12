import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/tab_provider.dart';
import '../providers/translation/photo_translation_provider.dart';
import '../providers/translation/translation_home_provider.dart';
import '../widgets/navigation/navigation_capture_controller.dart';

import 'photo_translation_screen.dart';
import 'translation_home_screen.dart';

/// 번역 탭: 기본 화면을 먼저 보이고, 카메라 버튼을 누르면 카메라(결과 포함) 화면을 보인다.
class TranslationTabScreen extends ConsumerWidget {
  const TranslationTabScreen({super.key, this.navigationCapture});

  final NavigationCaptureController? navigationCapture;

  /// MainScreen 하단 탭에서 번역 탭의 인덱스.
  static const int tabIndex = 2;

  // 결과·진행 화면에서는 카메라 화면으로(재촬영과 같음), 카메라 화면에서는 기본 화면으로 돌아간다.
  void _goBack(WidgetRef ref) {
    if (ref.read(photoTranslationProvider).status !=
        PhotoTranslationStatus.idle) {
      ref.read(photoTranslationProvider.notifier).retake();
    } else {
      ref.read(translationCameraOpenProvider.notifier).close();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cameraOpen = ref.watch(translationCameraOpenProvider);
    final selected = ref.watch(
      tabProvider.select((state) => state.selectedIndex == tabIndex),
    );
    ref.listen(tabProvider, (previous, next) {
      // 다른 탭에 다녀오면 기본 화면부터 보인다. 끝난 사진 번역 결과는 유지한다.
      if (previous?.selectedIndex == tabIndex &&
          next.selectedIndex != tabIndex &&
          ref.read(photoTranslationProvider).status !=
              PhotoTranslationStatus.completed) {
        ref.read(translationCameraOpenProvider.notifier).close();
      }
    });

    return PopScope(
      canPop: !(selected && cameraOpen),
      onPopInvokedWithResult: (didPop, _) {
        // 하단 메뉴가 펼쳐져 있으면 메뉴(BottomTabBar)만 접는다.
        final menuOpen = (navigationCapture?.expansion.value ?? 0) > 0;
        if (!didPop && selected && cameraOpen && !menuOpen) _goBack(ref);
      },
      child: IndexedStack(
        index: cameraOpen ? 1 : 0,
        sizing: StackFit.expand,
        children: [
          TranslationHomeScreen(navigationCapture: navigationCapture),
          PhotoTranslationScreen(
            navigationCapture: navigationCapture,
            active: cameraOpen,
            onBack: () =>
                ref.read(translationCameraOpenProvider.notifier).close(),
          ),
        ],
      ),
    );
  }
}
