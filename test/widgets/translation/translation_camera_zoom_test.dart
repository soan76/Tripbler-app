import 'dart:async';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/widgets/translation/translation_camera.dart';

import '../../helpers/fake_camera_platform.dart';

// 번역 카메라 배율: 기기 범위와 앱 범위(0.6×~10×)의 겹침, 기본 1×, 기기에 보내기(마지막 값만),
// 이전 컨트롤러 요청 무시, 촬영 전 배율 반영.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CameraPlatform originalPlatform;

  setUp(() => originalPlatform = CameraPlatform.instance);
  tearDown(() => CameraPlatform.instance = originalPlatform);

  FakeCameraPlatform useFake({double min = 1, double max = 1}) {
    final platform = FakeCameraPlatform()
      ..minZoom = min
      ..maxZoom = max;
    CameraPlatform.instance = platform;
    return platform;
  }

  // 아직 보내지 않은 배율까지 기기에 보내질 만큼 기다린다.
  Future<void> settle() =>
      Future<void>.delayed(TranslationCameraZoom.sendInterval * 3);

  test('기기 범위가 넓으면 0.6×~10×로 자르고 1×로 시작하며 기기에 따로 보내지 않는다', () async {
    final platform = useFake(min: 0.5, max: 30);
    final camera = TranslationCamera();

    await camera.initialize();

    expect(camera.zoom.min, 0.6);
    expect(camera.zoom.max, 10);
    expect(camera.zoom.level.value, 1);
    expect(camera.zoom.isAdjustable, isTrue);
    expect(platform.zoomLevels, isEmpty);

    camera.setZoom(0.1);
    camera.setZoom(25);
    await settle();
    expect(camera.zoom.level.value, 10);
    expect(platform.zoomLevels.last.$2, 10);
    expect(
      platform.zoomLevels.map((call) => call.$2),
      everyElement(inInclusiveRange(0.6, 10)),
    );
    await camera.dispose();
  });

  test('기기 범위가 더 좁으면 실제 지원 범위로 자른다', () async {
    final platform = useFake(min: 1, max: 4);
    final camera = TranslationCamera();
    await camera.initialize();

    expect((camera.zoom.min, camera.zoom.max), (1.0, 4.0));
    camera.setZoom(0.6);
    await settle();
    // 이미 1×(가장 작은 값)이라 보낼 것이 없다.
    expect(platform.zoomLevels, isEmpty);

    camera.setZoom(8);
    await settle();
    expect(camera.zoom.level.value, 4);
    expect(platform.zoomLevels.single.$2, 4);
    await camera.dispose();
  });

  test('기기 최소 배율이 1×보다 크면 그 값으로 시작해 기기에 보낸다', () async {
    final platform = useFake(min: 2, max: 8);
    final camera = TranslationCamera();
    await camera.initialize();
    await settle();

    expect(camera.zoom.level.value, 2);
    expect(platform.zoomLevels.single.$2, 2);
    await camera.dispose();
  });

  test('배율 범위를 읽지 못해도 카메라는 준비되고 줌만 쓸 수 없다', () async {
    final platform = useFake(min: 0.5, max: 10)
      ..zoomRangeError = fakeCameraError();
    final camera = TranslationCamera();

    expect(await camera.initialize(), TranslationCameraInitResult.ready);
    expect(camera.zoom.isAdjustable, isFalse);
    camera.setZoom(3);
    await settle();
    expect(camera.zoom.level.value, 1);
    expect(platform.zoomLevels, isEmpty);
    await camera.dispose();
  });

  test('기기 응답을 기다리지 않고 간격마다 마지막 값을 보낸다', () async {
    final platform = useFake(min: 0.6, max: 10);
    final camera = TranslationCamera();
    await camera.initialize();
    // 기기가 끝까지 응답하지 않아도 다음 배율을 보낸다.
    platform.setZoomGate = Completer<void>();

    camera.setZoom(2);
    camera.setZoom(3);
    camera.setZoom(4);
    expect(camera.zoom.level.value, 4);
    expect(platform.zoomLevels.map((call) => call.$2), [2]);
    await settle();
    expect(platform.zoomLevels.map((call) => call.$2), [2, 4]);

    camera.setZoom(5);
    await settle();
    expect(platform.zoomLevels.map((call) => call.$2), [2, 4, 5]);
    await camera.dispose();
  });

  test('촬영하면 아직 보내지 않은 마지막 배율을 바로 보낸 뒤 찍는다', () async {
    final platform = useFake(min: 0.6, max: 10);
    final camera = TranslationCamera();
    await camera.initialize();

    camera.setZoom(2);
    camera.setZoom(3);
    await camera.takePicture();

    expect(platform.zoomLevels.map((call) => call.$2), [2, 3]);
    expect(platform.takePictureCameraIds, hasLength(1));
    await camera.dispose();
  });

  test('카메라를 닫았다 다시 준비하면 이전 배율 요청은 새 카메라에 반영되지 않고 1×로 시작한다', () async {
    final platform = useFake(min: 0.6, max: 10);
    final camera = TranslationCamera();
    await camera.initialize();
    final firstId = platform.lastCameraId!;
    final gate = platform.setZoomGate = Completer<void>();

    camera.setZoom(2);
    camera.setZoom(5);
    await camera.suspend();
    expect(camera.zoom.level.value, 1);
    camera.setZoom(7); // 닫힌 뒤 요청은 무시한다.

    platform.setZoomGate = null;
    await camera.initialize();
    gate.complete();
    await settle();

    expect(platform.zoomLevels, [(firstId, 2.0)]);
    expect(camera.zoom.level.value, 1);
    await camera.dispose();
  });

  test('촬영은 보내던 배율이 기기에 반영된 뒤 찍고, 촬영 중 배율 요청은 무시한다', () async {
    final platform = useFake(min: 0.6, max: 10);
    final camera = TranslationCamera();
    await camera.initialize();
    final gate = platform.setZoomGate = Completer<void>();

    camera.setZoom(3);
    final shot = camera.takePicture();
    await settle();
    expect(platform.takePictureCameraIds, isEmpty);

    camera.setZoom(6);
    expect(camera.zoom.level.value, 3);

    gate.complete();
    await shot;
    expect(platform.takePictureCameraIds, hasLength(1));
    expect(platform.zoomLevels.map((call) => call.$2), [3]);
    await camera.dispose();
  });

  test('resetZoom은 기본 1×로 되돌린다', () async {
    final platform = useFake(min: 0.6, max: 10);
    final camera = TranslationCamera();
    await camera.initialize();

    camera.setZoom(4);
    await settle();
    camera.resetZoom();
    await settle();

    expect(camera.zoom.level.value, 1);
    expect(platform.zoomLevels.map((call) => call.$2), [4, 1]);
    await camera.dispose();
  });
}
