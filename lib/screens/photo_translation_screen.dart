import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ConsumerState, ConsumerStatefulWidget;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../providers/tab_provider.dart';
import '../providers/translation/photo_translation_provider.dart';
import '../providers/translation/translation_provider.dart'
    show TranslationState, TranslationStatus;
import '../widgets/navigation/navigation_capture_controller.dart';
import '../widgets/translation/photo/photo_capture_view.dart';
import '../widgets/translation/photo/photo_consent_dialog.dart';
import '../widgets/translation/photo/photo_result_view.dart';
import '../widgets/translation/translation_camera.dart';
import '../widgets/translation/translation_state_views.dart';

/// 사진 번역 화면: 전체 화면 촬영 → (동의) → 사진 위 번역 상자.
///
/// 사진 번역 상태가 `idle`이면 촬영 화면, 그 밖이면 결과 화면을 보여 준다. 카메라는 번역 탭에서 이 화면이
/// 열린([PhotoTranslationScreen.active]) 촬영 화면에서만 켜 두고, 사진을 고르거나 탭을 떠나면 끈다. 상태가 다시 `idle`이 되면(재촬영·동의
/// 취소·세션 변경) 번역 탭일 때만 다시 켠다. MainScreen의 IndexedStack은 다른 탭에서도 이 화면을
/// 만들어 두므로, 탭 확인 없이 켜면 보이지 않는 카메라가 켜진다.
class PhotoTranslationScreen extends ConsumerStatefulWidget {
  const PhotoTranslationScreen({
    super.key,
    this.navigationCapture,
    this.active = true,
    this.onBack,
  });
  final NavigationCaptureController? navigationCapture;

  /// 번역 탭이 이 화면을 보이고 있는지. 번역 기본 화면이 보이는 동안은 false이며 카메라를 켜지 않는다.
  final bool active;

  /// 왼쪽 위 뒤로 버튼(번역 기본 화면으로). 없으면 버튼을 두지 않는다.
  final VoidCallback? onBack;

  @override
  ConsumerState<PhotoTranslationScreen> createState() =>
      _PhotoTranslationScreenState();
}

class _PhotoTranslationScreenState extends ConsumerState<PhotoTranslationScreen>
    with WidgetsBindingObserver {
  // MainScreen 하단 탭에서 번역 탭의 인덱스.
  static const int _translationTabIndex = 2;

  // 언어 목록은 기존 번역 화면과 같다.
  static final _languages = const TranslationState().languages;

  final ImagePicker _imagePicker = ImagePicker();
  final TranslationCamera _camera = TranslationCamera();

  // 화면 제거 때(ref를 쓸 수 없을 때) 이탈을 알리려고 미리 받아 둔다.
  late final PhotoTranslationNotifier _notifier;

  TranslationStatus _cameraStatus = TranslationStatus.checkingPermission;
  String? _cameraError;
  bool _hasRequestedPermission = false;
  bool _isRequestingPermission = false;
  bool _isTakingPicture = false;
  PhotoConsentPrompt? _consentPrompt;

  /// 권한 확인·카메라 준비 흐름 번호. 늦게 끝난 이전 흐름은 반영하지 않는다.
  int _flowId = 0;

  @override
  void initState() {
    super.initState();
    _notifier = ref.read(photoTranslationProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    _camera.captureInFlight.addListener(_refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startCamera());
  }

  @override
  void didUpdateWidget(PhotoTranslationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startCamera());
    } else {
      _flowId++;
      unawaited(_camera.suspend());
    }
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera.captureInFlight.removeListener(_refresh);
    unawaited(_camera.dispose());
    // 위젯 트리를 정리하는 중에는 provider 상태를 바꿀 수 없으므로 정리가 끝난 뒤 떠난다.
    // ProviderScope까지 사라졌으면 Notifier가 이미 정리되어 leave가 아무것도 하지 않는다.
    final notifier = _notifier;
    Future.microtask(notifier.leave);
    super.dispose();
  }

  bool get _inCaptureMode =>
      ref.read(photoTranslationProvider).status == PhotoTranslationStatus.idle;

  bool get _isTabSelected =>
      ref.read(tabProvider).selectedIndex == _translationTabIndex;

  /// 카메라를 켜도 되는지: 번역 탭에서 이 화면이 열려 있고 촬영 화면일 때.
  bool get _wantsCamera => widget.active && _isTabSelected && _inCaptureMode;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_camera.suspend());
      _refresh();
      return;
    }
    if (state == AppLifecycleState.resumed && !_isRequestingPermission) {
      _startCamera();
    }
  }

  // 번역 탭의 촬영 화면일 때만 권한을 확인하고 카메라를 켠다.
  Future<void> _startCamera() async {
    if (!mounted || !_wantsCamera) {
      return;
    }
    final flowId = ++_flowId;
    setState(() => _cameraStatus = TranslationStatus.checkingPermission);
    final status = await Permission.camera.status;
    await _applyPermission(status, flowId);
  }

  Future<void> _requestPermission() async {
    _hasRequestedPermission = true;
    final flowId = ++_flowId;
    setState(() => _cameraStatus = TranslationStatus.checkingPermission);
    final PermissionStatus status;
    _isRequestingPermission = true;
    try {
      status = await Permission.camera.request();
    } finally {
      _isRequestingPermission = false;
    }
    await _applyPermission(status, flowId);
  }

  Future<void> _applyPermission(PermissionStatus status, int flowId) async {
    if (!mounted || flowId != _flowId || !_wantsCamera) {
      return;
    }
    if (!status.isGranted) {
      await _camera.suspend();
      if (mounted && flowId == _flowId) {
        setState(() {
          _cameraStatus = status.isPermanentlyDenied || status.isRestricted
              ? TranslationStatus.permissionPermanentlyDenied
              : _hasRequestedPermission
              ? TranslationStatus.permissionDenied
              : TranslationStatus.permissionRequired;
        });
      }
      return;
    }

    setState(() => _cameraStatus = TranslationStatus.initializingCamera);
    final result = await _camera.initialize();
    if (!mounted ||
        flowId != _flowId ||
        result == TranslationCameraInitResult.ignored) {
      return;
    }
    if (!_wantsCamera) {
      // 준비하는 사이 사진을 골랐거나 탭을 떠났다: 카메라는 필요 없다.
      unawaited(_camera.suspend());
      return;
    }
    setState(() {
      _cameraError = switch (result) {
        TranslationCameraInitResult.ready ||
        TranslationCameraInitResult.ignored => null,
        TranslationCameraInitResult.noCamera =>
          '카메라를 사용할 수 없습니다.\n기기의 카메라 상태를 확인해 주세요.',
        TranslationCameraInitResult.noBackCamera => '사용 가능한 후면 카메라가 없습니다.',
        TranslationCameraInitResult.failed =>
          '카메라를 시작할 수 없습니다.\n카메라 상태를 확인한 뒤 다시 시도해 주세요.',
      };
      _cameraStatus = _cameraError == null
          ? TranslationStatus.cameraReady
          : TranslationStatus.cameraUnavailable;
    });
  }

  // 사진을 고른 뒤: 진행 중인 카메라 흐름을 끊고 카메라를 끈 다음 사진 번역을 시작한다.
  void _startPhoto(String path) {
    _flowId++;
    unawaited(_camera.suspend());
    unawaited(_notifier.processPhoto(path));
  }

  Future<void> _capture() async {
    if (!_wantsCamera ||
        _isTakingPicture ||
        !_camera.isReady ||
        _camera.isCaptureInFlight) {
      return;
    }
    setState(() => _isTakingPicture = true);
    final flowId = _flowId;
    try {
      final shot = await _camera.takePicture();
      if (mounted && flowId == _flowId && _wantsCamera) {
        _startPhoto(shot.path);
      }
    } catch (error) {
      debugPrint('사진 촬영 실패: ${error.runtimeType}');
      // 탭을 떠나 카메라를 멈추면 찍던 촬영이 오류로 끝난다. 사용자가 실패한 것이 아니므로 알리지 않는다.
      if (!mounted || flowId != _flowId || !_wantsCamera) return;
      _showSnackBar('사진을 촬영하지 못했습니다.\n다시 시도해 주세요.');
    } finally {
      if (mounted) {
        setState(() => _isTakingPicture = false);
      }
    }
  }

  // 줌은 번역 탭의 촬영 화면에서만 받는다. 카메라가 바뀌었거나 닫혔으면 카메라가 무시한다.
  void _setZoom(double level) {
    if (_wantsCamera) {
      _camera.setZoom(level);
    }
  }

  void _resetZoom() {
    if (_wantsCamera) {
      _camera.resetZoom();
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (mounted && picked != null && widget.active && _inCaptureMode) {
        _startPhoto(picked.path);
      }
    } catch (error) {
      debugPrint('이미지 선택 실패: ${error.runtimeType}');
      _showSnackBar('이미지를 선택하지 못했습니다.\n다시 시도해 주세요.');
    }
  }

  Future<void> _toggleFlash() async {
    final result = await _camera.toggleFlash();
    if (result == TranslationFlashResult.failed) {
      _showSnackBar('이 기기에서는 플래시를 사용할 수 없습니다.');
    }
    _refresh();
  }

  void _showSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  // 동의 대화상자. 사용자가 닫으면 콜백보다 먼저 [_consentPrompt]를 비워, 콜백이 바꾼 상태를 보고
  // 대화상자를 다시 닫으려 하지 않게 한다. 상태가 먼저 바뀌어(세션 변경 등) 코드로 닫은 경우에는
  // 취소를 알리지 않는다(이미 동의를 기다리지 않는다).
  void _askConsent() {
    _consentPrompt = showPhotoConsentDialog(
      context,
      onAccept: () {
        _consentPrompt = null;
        unawaited(_notifier.acceptConsentAndTranslate());
      },
      onCancel: () {
        _consentPrompt = null;
        if (mounted &&
            ref.read(photoTranslationProvider).status ==
                PhotoTranslationStatus.awaitingConsent) {
          _notifier.cancelConsent();
        }
      },
    );
  }

  void _onStateChanged(
    PhotoTranslationState? previous,
    PhotoTranslationState next,
  ) {
    final wasAwaiting =
        previous?.status == PhotoTranslationStatus.awaitingConsent;
    final isAwaiting = next.status == PhotoTranslationStatus.awaitingConsent;
    if (isAwaiting && !wasAwaiting && _consentPrompt == null) {
      _askConsent();
    } else if (wasAwaiting && !isAwaiting) {
      // 이 대화상자 경로만 닫는다. 이미 닫혔으면 아무것도 하지 않는다.
      final prompt = _consentPrompt;
      _consentPrompt = null;
      prompt?.close();
    }
    if (next.status == PhotoTranslationStatus.idle &&
        previous?.status != PhotoTranslationStatus.idle) {
      unawaited(_startCamera());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(photoTranslationProvider, _onStateChanged);
    // 탭을 떠나면 카메라는 끄되 완료된 사진·결과는 유지한다. 진행 중인 작업은 취소한다.
    ref.listen(tabProvider, (previous, next) {
      final wasSelected = previous?.selectedIndex == _translationTabIndex;
      final isSelected = next.selectedIndex == _translationTabIndex;
      if (wasSelected && !isSelected) {
        _flowId++;
        unawaited(_camera.suspend());
        if (ref.read(photoTranslationProvider).status !=
            PhotoTranslationStatus.completed) {
          _notifier.leave();
        }
      } else if (!wasSelected && isSelected) {
        unawaited(_startCamera());
      }
    });

    final state = ref.watch(photoTranslationProvider);
    final selected =
        widget.active &&
        ref.watch(tabProvider).selectedIndex == _translationTabIndex;
    final capturing = _isTakingPicture || _camera.isCaptureInFlight;
    return NavigationCaptureBinding(
      controller: widget.navigationCapture,
      // build마다 새 클로저를 넘기면 메뉴가 매번 다시 그려지므로 메서드 tear-off를 넘긴다.
      onCapture:
          selected &&
              state.status == PhotoTranslationStatus.idle &&
              _cameraStatus == TranslationStatus.cameraReady &&
              _camera.isReady &&
              !capturing
          ? _capture
          : null,
      busy:
          selected && state.status == PhotoTranslationStatus.idle && capturing,
      // 탭 선택과 상관없이 알린다. 메뉴가 탭을 고른 프레임에 바로 쓰도록 보이지 않는 동안에도 남긴다.
      // 권한 확인·카메라 준비 중은 촬영 화면(흐린 카메라 버튼), 권한 안내·카메라를 쓸 수 없음은 아니다.
      cameraScreen:
          state.status == PhotoTranslationStatus.idle &&
          (_cameraStatus == TranslationStatus.checkingPermission ||
              _cameraStatus == TranslationStatus.initializingCamera ||
              _cameraStatus == TranslationStatus.cameraReady),
      child: _buildBody(state),
    );
  }

  Widget _buildBody(PhotoTranslationState state) {
    if (state.status != PhotoTranslationStatus.idle) {
      return PhotoResultView(
        navigationCapture: widget.navigationCapture,
        state: state,
        onRetake: _notifier.retake,
        onRetry: () => unawaited(_notifier.retry()),
        onToggleOriginal: _notifier.toggleOriginal,
      );
    }

    if (_cameraStatus != TranslationStatus.cameraReady) {
      return Stack(
        fit: StackFit.expand,
        children: [
          TranslationCameraStatusView(
            status: _cameraStatus,
            errorMessage: _cameraError,
            onRequestPermission: _requestPermission,
            onOpenSettings: openAppSettings,
            onRetry: _startCamera,
          ),
          if (widget.onBack case final onBack?)
            Positioned(
              top: 12,
              left: 12,
              child: IconButton(
                tooltip: PhotoCaptureView.backTooltip,
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back),
              ),
            ),
        ],
      );
    }

    return PhotoCaptureView(
      onBack: widget.onBack,
      navigationCapture: widget.navigationCapture,
      cameraController: _camera.controller,
      isCameraReady: _camera.isReady,
      isFlashOn: _camera.isFlashOn,
      isCapturing: _isTakingPicture || _camera.isCaptureInFlight,
      sourceLanguageCode: state.sourceLanguageCode,
      targetLanguageCode: state.targetLanguageCode,
      languages: _languages,
      onSourceLanguageChanged: _notifier.changeSourceLanguage,
      onTargetLanguageChanged: _notifier.changeTargetLanguage,
      onToggleFlash: () => unawaited(_toggleFlash()),
      onCapture: () => unawaited(_capture()),
      onPickFromGallery: () => unawaited(_pickFromGallery()),
      fakeMode: ref.watch(photoFakeTranslationProvider),
      zoomLevel: _camera.zoom.level,
      canZoom: _camera.zoom.isAdjustable,
      onZoomChanged: _setZoom,
      onZoomReset: _resetZoom,
    );
  }
}
