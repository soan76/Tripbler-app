import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../providers/translation/translation_provider.dart'
    show TranslationLanguage;
import '../../navigation/bottom_menu_capture_marks.dart';
import '../../navigation/navigation_capture_controller.dart';
import 'fake_translation_banner.dart';
import 'photo_language_pill.dart';

part 'photo_capture_zoom.dart';

/// 번역 촬영 화면(목업 docs/mockups/translation-camera.html). 사진 번역 화면과 기존 번역 화면이 함께 쓴다.
///
/// 미리보기가 화면 전체를 채우고(cover), 위 가운데에 "Tripbler"와 언어 막대,
/// 하단 메뉴 원 양옆에 사진 고르기·플래시를 둔다. 촬영은 하단 메뉴의 현재 화면 버튼이 맡는다.
/// 배율을 바꿀 수 있으면([canZoom]) 미리보기에서 두 손가락으로 줌한다. 줌할 때만 하단 가운데에
/// 배율 표시가 나왔다가 사라지며, 누르면 기본 배율로 돌아간다.
class PhotoCaptureView extends StatelessWidget {
  const PhotoCaptureView({
    super.key,
    required this.cameraController,
    required this.isCameraReady,
    required this.isFlashOn,
    required this.isCapturing,
    required this.sourceLanguageCode,
    required this.targetLanguageCode,
    required this.languages,
    required this.onSourceLanguageChanged,
    required this.onTargetLanguageChanged,
    required this.onToggleFlash,
    required this.onCapture,
    required this.onPickFromGallery,
    this.fakeMode = false,
    this.navigationCapture,
    this.onSwapLanguages,
    this.onBack,
    this.zoomLevel = const AlwaysStoppedAnimation<double>(1),
    this.canZoom = false,
    this.onZoomChanged,
    this.onZoomReset,
  });

  static const String brand = 'Tripbler';
  static const String backTooltip = '뒤로';
  static const String shutterTooltip = '사진 찍기';
  static const String galleryTooltip = '갤러리에서 사진 고르기';
  static const String flashOnTooltip = '플래시 켜기';
  static const String flashOffTooltip = '플래시 끄기';
  static const String zoomResetTooltip = '기본 배율로 되돌리기';

  /// 배율 표시 글자(예: 1×, 0.6×, 2.5×, 10×). 소수 첫째 자리까지, 정수면 소수점 없이.
  static String zoomLabel(double level) {
    final rounded = (level * 10).round() / 10;
    final text = rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(0)
        : rounded.toStringAsFixed(1);
    return '$text×';
  }

  final NavigationCaptureController? navigationCapture;
  final CameraController? cameraController;
  final bool isCameraReady;
  final bool isFlashOn;

  /// 촬영 중(앞 촬영이 기기에서 끝나지 않은 경우 포함)이면 셔터와 사진 고르기를 막는다.
  final bool isCapturing;
  final String sourceLanguageCode;
  final String targetLanguageCode;
  final List<TranslationLanguage> languages;
  final ValueChanged<String> onSourceLanguageChanged;
  final ValueChanged<String> onTargetLanguageChanged;
  final VoidCallback onToggleFlash;
  final VoidCallback onCapture;
  final VoidCallback onPickFromGallery;

  /// 개발용 가짜 번역 모드. 가짜 결과임을 알리는 띠를 하단 메뉴 위에 보인다.
  final bool fakeMode;

  /// 언어 바꾸기. 없으면 막대가 두 언어 변경 콜백으로 바꾼다.
  final VoidCallback? onSwapLanguages;

  /// 왼쪽 위 뒤로 버튼. 없으면 버튼을 두지 않는다.
  final VoidCallback? onBack;

  /// 지금 카메라 배율. 줌하는 동안 매 프레임 바뀌므로 배율 표시만 다시 그린다.
  final ValueListenable<double> zoomLevel;

  /// 기기가 배율을 바꿀 수 있는지. false면 두 손가락 줌과 배율 표시가 없다.
  final bool canZoom;

  /// 두 손가락 줌으로 바꾼 배율(범위는 카메라가 자른다).
  final ValueChanged<double>? onZoomChanged;

  /// 배율 표시를 눌러 기본 배율로 되돌리기.
  final VoidCallback? onZoomReset;

  // 촬영 화면은 미리보기 위에 그려 바탕이 늘 사진이라 앱 테마와 상관없이 어두운 테마로 그린다.
  static final ThemeData _theme = AppTheme.darkTheme;

  // 메뉴 없이 쓸 때(navigationCapture 없음)만 보이는 셔터 지름.
  static const double _shutterIconSize = 64;

  // 양옆 버튼 지름과 화면 가장자리에서 띄운 거리.
  static const double _sideSize = 48;
  static const double _sideInset = 28;

  // 배율 표시 높이.
  static const double _zoomHeight = 36;

  // 사진 위에서도 글자가 읽히게 하는 그림자.
  static const List<Shadow> _textShadow = [
    Shadow(color: Color(0xB3000000), blurRadius: 4, offset: Offset(0, 1)),
  ];

  bool get _hasMenu => navigationCapture != null;

  @override
  Widget build(BuildContext context) {
    final colorScheme = _theme.colorScheme;
    final text = _theme.textTheme;
    // 양옆 버튼은 하단 메뉴 원과 같은 높이(중심)에 둔다.
    final sideBottom = _hasMenu
        ? BottomMenuMetrics.iconCenter.dy - _sideSize / 2
        : 12 + (_shutterIconSize + 16 - _sideSize) / 2;
    // 가짜 모드 띠는 하단 메뉴 원 위에 둔다(촬영 안내 문구는 2026-11-27 사용자 요청으로 뺐다).
    final zoomBottom = _hasMenu
        ? BottomMenuMetrics.contentClearance
        : 12 + _shutterIconSize + 16 + 12;
    final showZoom = canZoom && isCameraReady;
    return Theme(
      data: _theme,
      child: Material(
        color: colorScheme.surfaceContainerLowest,
        child: _ZoomBadgeScope(
          builder: (context, badgeVisible, showBadge) => Stack(
            fit: StackFit.expand,
            children: [
              if (isCameraReady)
                _PinchZoom(
                  enabled: showZoom && !isCapturing && onZoomChanged != null,
                  level: zoomLevel,
                  onChanged: onZoomChanged,
                  onPinch: showBadge,
                  child: _buildPreview(),
                ),
              // "Tripbler"와 언어 막대를 한 줄기로 쌓아, 글자 배율이 커져 제목이 높아지면 막대도 함께 내려가게 한다.
              Positioned(
                top: 22,
                left: 16,
                right: 16,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      brand,
                      textAlign: TextAlign.center,
                      style: text.headlineSmall?.copyWith(
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w800,
                        shadows: _textShadow,
                      ),
                    ),
                    const SizedBox(height: 8),
                    // 언어 이름이 길거나 화면이 좁아도 막대가 넘치지 않게 줄여 맞춘다.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: PhotoLanguagePill(
                        sourceLanguageCode: sourceLanguageCode,
                        targetLanguageCode: targetLanguageCode,
                        languages: languages,
                        onSourceLanguageChanged: onSourceLanguageChanged,
                        onTargetLanguageChanged: onTargetLanguageChanged,
                        onSwapLanguages: onSwapLanguages,
                      ),
                    ),
                  ],
                ),
              ),
              if (onBack case final onBack?)
                Positioned(
                  top: 12,
                  left: 12,
                  child: NavigationCaptureControls(
                    controller: navigationCapture,
                    child: _SideButton(
                      tooltip: backTooltip,
                      icon: Icons.arrow_back,
                      onPressed: onBack,
                    ),
                  ),
                ),
              // 가짜 모드 띠와 배율 표시를 한 줄기로 쌓아, 글자 배율이 커져 배율 표시가 높아져도 띠와 겹치지 않게 한다.
              if (fakeMode || showZoom)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: zoomBottom,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (fakeMode)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: NavigationCaptureControls(
                            controller: navigationCapture,
                            child: const FakeTranslationBanner(
                              message: FakeTranslationBanner.captureMessage,
                            ),
                          ),
                        ),
                      // 배율 표시는 위아래 6씩 터치 여백이 있어, 2를 더해 보이는 간격을 8로 맞춘다.
                      if (fakeMode && showZoom) const SizedBox(height: 2),
                      if (showZoom)
                        NavigationCaptureControls(
                          controller: navigationCapture,
                          child: _FadingZoomBadge(
                            visible: badgeVisible,
                            child: ValueListenableBuilder<double>(
                              valueListenable: zoomLevel,
                              builder: (context, level, _) => _ZoomBadge(
                                label: zoomLabel(level),
                                onPressed: isCapturing || onZoomReset == null
                                    ? null
                                    : () {
                                        // 되돌린 배율(1×)도 잠시 보이게 한다.
                                        showBadge();
                                        onZoomReset!();
                                      },
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Positioned(
                left: _sideInset,
                bottom: sideBottom,
                child: NavigationCaptureControls(
                  controller: navigationCapture,
                  child: _SideButton(
                    tooltip: galleryTooltip,
                    icon: Icons.photo_library_outlined,
                    onPressed: isCapturing ? null : onPickFromGallery,
                  ),
                ),
              ),
              Positioned(
                right: _sideInset,
                bottom: sideBottom,
                child: NavigationCaptureControls(
                  controller: navigationCapture,
                  child: _SideButton(
                    tooltip: isFlashOn ? flashOffTooltip : flashOnTooltip,
                    icon: isFlashOn ? Icons.flash_on : Icons.flash_off,
                    selected: isFlashOn,
                    onPressed: isCameraReady ? onToggleFlash : null,
                  ),
                ),
              ),
              if (!_hasMenu)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 12,
                  child: Center(child: _buildShutter(colorScheme)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreview() {
    final controller = cameraController;
    final previewSize = controller?.value.previewSize;
    if (controller == null ||
        !controller.value.isInitialized ||
        previewSize == null) {
      return const SizedBox.shrink();
    }
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          // 높이는 CameraPreview가 현재 기기 방향의 비율로 정한다.
          width: previewSize.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }

  Widget _buildShutter(ColorScheme colorScheme) {
    final shutterEnabled = isCameraReady && !isCapturing;
    // 촬영 중에는 셔터 자리에 진행 표시를 두어 눌렸음을 알린다.
    return IconButton(
      tooltip: shutterTooltip,
      iconSize: _shutterIconSize,
      color: colorScheme.onSurface,
      disabledColor: colorScheme.onSurface.withValues(alpha: 0.38),
      onPressed: shutterEnabled ? onCapture : null,
      icon: isCapturing
          ? const SizedBox.square(
              dimension: _shutterIconSize,
              child: Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
            )
          : const Icon(Icons.radio_button_checked),
    );
  }
}

/// 하단 메뉴 원 양옆의 반투명 원 버튼(48). 켜진 플래시는 노란 바탕으로 보인다.
class _SideButton extends StatelessWidget {
  const _SideButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.selected = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool selected;

  // 켜진 플래시는 카메라 앱에서 흔히 쓰는 노랑(목업 값)으로 보인다. 테마에 맞는 노랑이 없어 여기서 정한다.
  static const Color _selectedColor = Color(0xFFFFD54F);

  @override
  Widget build(BuildContext context) {
    // 촬영 화면의 어두운 테마: onSurface는 흰색에 가깝고 surface·scrim은 검정에 가깝다.
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = colorScheme.onSurface;
    return IconButton(
      tooltip: tooltip,
      isSelected: selected,
      onPressed: onPressed,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(PhotoCaptureView._sideSize),
        backgroundColor: selected
            ? _selectedColor
            : colorScheme.scrim.withValues(alpha: .45),
        foregroundColor: selected ? colorScheme.surface : foreground,
        disabledBackgroundColor: colorScheme.scrim.withValues(alpha: .3),
        disabledForegroundColor: foreground.withValues(alpha: .38),
      ),
    );
  }
}
