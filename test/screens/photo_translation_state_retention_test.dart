import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/tab_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_provider.dart';
import 'package:tripbler/screens/photo_translation_screen.dart';
import 'package:tripbler/widgets/translation/photo/photo_capture_view.dart';
import 'package:tripbler/widgets/translation/photo/photo_result_view.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_camera_platform.dart';
import '../helpers/fake_photo_translation.dart';

void main() {
  testWidgets('완료 결과는 탭 왕복 후 유지되고 X를 누르면 사진을 정리한다', (tester) async {
    final originalCamera = CameraPlatform.instance;
    final camera = FakeCameraPlatform();
    CameraPlatform.instance = camera;
    addTearDown(() => CameraPlatform.instance = originalCamera);
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 1);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final normalizer = FakeNormalizer();
    final ocr = FakeOcr()..lines = [fakeLine('ラーメン', 0, 10)];
    final api = FakeApi();
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(FakeAuthNotifier.new),
        photoNormalizerProvider.overrideWithValue(normalizer),
        photoOutputDirectoryProvider.overrideWithValue('tmp'),
        ocrServiceProvider.overrideWithValue(ocr),
        photoConsentStoreProvider.overrideWithValue(
          FakeConsent()..valid = true,
        ),
        photoTranslationApiServiceProvider.overrideWithValue(api),
        photoAiTranslationProvider.overrideWithValue(true),
        authorizedRequestRunnerProvider.overrideWithValue(
          <T>(Future<T> Function(String) request) => request('Bearer test'),
        ),
      ],
    );
    addTearDown(container.dispose);
    final tabs = container.read(tabProvider.notifier);
    tabs.selectTab(2);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => IndexedStack(
                index: ref.watch(tabProvider).selectedIndex == 2 ? 0 : 1,
                children: const [PhotoTranslationScreen(), Text('다른 탭')],
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> flush() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
    }

    await flush();
    final notifier = container.read(photoTranslationProvider.notifier);
    final processing = notifier.processPhoto('source.jpg');
    await flush();
    api.calls.single.completer.complete(
      fakeResult(api.calls.single.paragraphs),
    );
    await processing;
    await flush();
    await tester.tap(find.byTooltip(PhotoResultView.showOriginalLabel));
    await flush();
    final before = container.read(photoTranslationProvider);
    expect(before.status, PhotoTranslationStatus.completed);
    expect(before.showOriginal, isTrue);
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    final transform = Matrix4.diagonal3Values(2, 2, 1);
    viewer.transformationController!.value = transform;
    final cameraStarts = camera.initializedCameraIds.length;

    for (final other in [0, 1, 3, 4, -1]) {
      if (other == TabState.homeIndex) {
        tabs.selectHome();
      } else {
        tabs.selectTab(other);
      }
      await flush();
      expect(find.text('다른 탭'), findsOneWidget);
      expect(normalizer.deleted, isEmpty);
      tabs.selectTab(2);
      await flush();
      expect(container.read(photoTranslationProvider), same(before));
      expect(
        find.byTooltip(PhotoResultView.showTranslationLabel),
        findsOneWidget,
      );
      expect(
        tester
            .widget<InteractiveViewer>(find.byType(InteractiveViewer))
            .transformationController!
            .value,
        transform,
      );
      expect(camera.initializedCameraIds, hasLength(cameraStarts));
      expect(api.calls, hasLength(1));
    }

    await tester.tap(find.byTooltip(PhotoResultView.retakeLabel));
    await flush();
    expect(
      container.read(photoTranslationProvider).status,
      PhotoTranslationStatus.idle,
    );
    expect(normalizer.deleted, ['tmp/photo_1.jpg']);
    expect(find.byType(PhotoCaptureView), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await flush();
  });
}
