import 'dart:async';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/tab_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/screens/photo_translation_screen.dart';
import 'package:tripbler/widgets/translation/photo/photo_capture_view.dart';

import '../helpers/fake_camera_platform.dart';

// 사진 번역 화면의 카메라 줌: 두 손가락 줌·배율 되돌리기가 기기에 반영되고, 탭을 떠났다 돌아오면
// 이전 요청 없이 1×로 시작하며, 줌 뒤에도 셔터가 그대로 동작한다.

const int _granted = 1;
const MethodChannel _permissionChannel = MethodChannel(
  'flutter.baseflow.com/permissions/methods',
);
const int _translationTab = 2;

class _FakePhotoNotifier extends PhotoTranslationNotifier {
  final List<String> processed = [];

  @override
  PhotoTranslationState build() => const PhotoTranslationState();

  @override
  Future<void> processPhoto(String sourcePath) async {
    processed.add(sourcePath);
  }

  @override
  void leave() {
    if (ref.mounted) {
      state = state.reset();
    }
  }
}

class _TabAt extends TabNotifier {
  @override
  TabState build() => const TabState(selectedIndex: _translationTab);
}

void main() {
  late CameraPlatform originalCameraPlatform;

  setUp(() => originalCameraPlatform = CameraPlatform.instance);
  tearDown(() => CameraPlatform.instance = originalCameraPlatform);

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
  }

  Future<({_FakePhotoNotifier notifier, FakeCameraPlatform camera})> pumpScreen(
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_permissionChannel, (call) async {
      return call.method == 'checkPermissionStatus' ? _granted : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(_permissionChannel, null),
    );

    final camera = FakeCameraPlatform()
      ..minZoom = 0.5
      ..maxZoom = 20;
    CameraPlatform.instance = camera;
    final notifier = _FakePhotoNotifier();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          photoTranslationProvider.overrideWith(() => notifier),
          tabProvider.overrideWith(_TabAt.new),
        ],
        child: const MaterialApp(
          home: Scaffold(body: PhotoTranslationScreen()),
        ),
      ),
    );
    await flush(tester);
    return (notifier: notifier, camera: camera);
  }

  Future<void> pinch(WidgetTester tester, double from, double to) async {
    const center = Offset(200, 400);
    final first = await tester.startGesture(center - Offset(from / 2, 0));
    final second = await tester.startGesture(center + Offset(from / 2, 0));
    await tester.pump();
    await first.moveTo(center - Offset(to / 2, 0));
    await second.moveTo(center + Offset(to / 2, 0));
    await tester.pump();
    await first.up();
    await second.up();
    await flush(tester);
    // 간격을 두고 보내는 마지막 배율까지 기다린다.
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await flush(tester);
  }

  testWidgets('두 손가락 줌을 기기 배율에 반영하고, 배율을 누르면 1×로 되돌린다', (tester) async {
    final h = await pumpScreen(tester);
    expect(find.text('1×'), findsOneWidget);

    await pinch(tester, 40, 120);
    expect(find.text('3×'), findsOneWidget);
    expect(h.camera.zoomLevels.last.$2, closeTo(3, 0.05));

    // 10배를 넘게 벌려도 10×에서 멈춘다.
    await pinch(tester, 20, 300);
    expect(find.text('10×'), findsOneWidget);
    expect(h.camera.zoomLevels.last.$2, 10);

    await tester.tap(find.text('10×'));
    await flush(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1×'), findsOneWidget);
    expect(h.camera.zoomLevels.last.$2, 1);

    await unmount(tester);
  });

  testWidgets('탭을 떠났다 돌아오면 이전 배율 요청 없이 새 카메라가 1×로 시작한다', (tester) async {
    final h = await pumpScreen(tester);
    final firstId = h.camera.lastCameraId!;
    final gate = h.camera.setZoomGate = Completer<void>();
    await pinch(tester, 40, 80);
    final sentBeforeLeave = h.camera.zoomLevels.length;

    final container = ProviderScope.containerOf(
      tester.element(find.byType(PhotoTranslationScreen)),
    );
    container.read(tabProvider.notifier).selectTab(0);
    await flush(tester);
    h.camera.setZoomGate = null;
    container.read(tabProvider.notifier).selectTab(_translationTab);
    await flush(tester);
    gate.complete();
    await flush(tester);

    expect(h.camera.lastCameraId, isNot(firstId));
    expect(h.camera.zoomLevels.map((call) => call.$1), everyElement(firstId));
    expect(h.camera.zoomLevels, hasLength(sentBeforeLeave));
    expect(find.text('1×'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('줌한 뒤에도 셔터는 배율을 반영한 다음 찍어 사진 번역을 시작한다', (tester) async {
    final h = await pumpScreen(tester);
    final gate = h.camera.setZoomGate = Completer<void>();
    await pinch(tester, 40, 100);

    await tester.tap(find.byTooltip(PhotoCaptureView.shutterTooltip));
    await flush(tester);
    expect(h.camera.takePictureCameraIds, isEmpty);

    gate.complete();
    await flush(tester);
    expect(h.camera.takePictureCameraIds, hasLength(1));
    expect(h.notifier.processed, [h.camera.picturePath]);

    await unmount(tester);
  });
}
