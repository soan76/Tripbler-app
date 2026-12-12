import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth/auth_provider.dart';
import '../providers/translation/offline_language_packs_provider.dart';
import '../providers/translation/photo_translation_provider.dart';
import '../providers/translation/text_translation_provider.dart';
import '../providers/translation/translation_home_provider.dart';
import '../providers/translation/translation_provider.dart'
    show TranslationState;
import '../widgets/navigation/bottom_menu_capture_marks.dart';
import '../widgets/navigation/keyboard_visibility.dart';
import '../widgets/navigation/navigation_capture_controller.dart';
import '../widgets/translation/photo/photo_language_pill.dart';
import '../widgets/translation/offline_language_packs_dialog.dart';
import '../widgets/translation/translation_input_card.dart';
import '../widgets/translation/translation_language_swap.dart';
import '../widgets/translation/translation_model_picker.dart';

/// 번역 기본 화면: 언어 선택, 글 입력과 자동 번역, 카메라·음성 버튼, 언어팩 다운로드
/// (설계 docs/mockups/translation-home.md).
class TranslationHomeScreen extends ConsumerStatefulWidget {
  const TranslationHomeScreen({super.key, this.navigationCapture});

  /// 하단 메뉴를 펼치는 동안 아래쪽 조작을 흐리게 하는 데 쓴다.
  final NavigationCaptureController? navigationCapture;

  static const String cameraTooltip = '카메라 번역';
  static const String voiceTooltip = '음성 번역';
  static const String voiceMessage = '음성 번역은 준비 중이에요';
  static const String offlineLabel = '오프라인 번역 중';
  static const String packNeededLabel = '언어팩 다운로드 필요';

  @override
  ConsumerState<TranslationHomeScreen> createState() =>
      _TranslationHomeScreenState();
}

class _TranslationHomeScreenState extends ConsumerState<TranslationHomeScreen> {
  static final _languages = const TranslationState().languages;

  // 화면이 이보다 낮으면(가로 화면 등) 줄이지 않고 화면 전체를 스크롤한다.
  static const double _minHeight = 400;
  static const double _minHeightWithKeyboard = 140;

  static const double _actionSize = 56;

  // 안내(SnackBar)가 글자 2배에서 두 줄이 되어도 들어가는 높이.
  static const double _messageSpace = 160;

  late final TextEditingController _input = TextEditingController(
    text: ref.read(textTranslationProvider.notifier).text,
  );
  final FocusNode _inputFocus = FocusNode();

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  String _labelOf(String code) =>
      _languages.firstWhere((language) => language.code == code).label;

  Future<void> _pickLanguage({required bool source}) async {
    _inputFocus.unfocus();
    final languages = ref.read(photoTranslationProvider);
    final current = source
        ? languages.sourceLanguageCode
        : languages.targetLanguageCode;
    final other = source
        ? languages.targetLanguageCode
        : languages.sourceLanguageCode;
    final picked = await showTranslationLanguageSheet(
      context,
      title: source
          ? PhotoLanguagePill.sourceLabel
          : PhotoLanguagePill.targetLabel,
      current: current,
      options: source
          ? _languages
          : [
              for (final language in _languages)
                if (language.code != 'auto') language,
            ],
    );
    if (!mounted || picked == null || picked == current) return;
    // 반대쪽과 같은 언어를 고르면 맞바꾼다. 자동 감지는 번역 언어가 될 수 없어 다른 언어로 바꾼다.
    final nextOther = picked != other
        ? other
        : current != 'auto'
        ? current
        : picked == 'ko'
        ? 'en'
        : 'ko';
    ref
        .read(photoTranslationProvider.notifier)
        .changeLanguages(
          source: source ? picked : nextOther,
          target: source ? nextOther : picked,
        );
  }

  void _swapLanguages() {
    final languages = ref.read(photoTranslationProvider);
    ref
        .read(photoTranslationProvider.notifier)
        .changeLanguages(
          source: languages.targetLanguageCode,
          target: languages.sourceLanguageCode,
        );
  }

  void _openCamera() {
    _inputFocus.unfocus();
    ref.read(translationCameraOpenProvider.notifier).open();
  }

  void _openLanguagePacks() {
    _inputFocus.unfocus();
    unawaited(showOfflineLanguagePacks(context));
  }

  void _showVoiceMessage() {
    final keyboardOpen = KeyboardVisibility.of(context);
    final height = context.size?.height ?? 0;
    // 카메라·음성 버튼과 언어팩 버튼을 가리지 않게 그 위에 띄운다. 낮은 화면에서는 안내가 놓일 자리를 남겨
    // 화면 밖으로 나가지 않게 한다. 키보드 위에 오프라인 안내 줄이 있으면 카드가 그만큼 올라간다.
    final onDevice = ref.read(textTranslationProvider).onDevice;
    final bottom = math.min(
      !keyboardOpen
          ? 238.0
          : onDevice
          ? 120.0
          : 92.0,
      math.max(height / 2, height - _messageSpace),
    );
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(TranslationHomeScreen.voiceMessage),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          margin: EdgeInsets.fromLTRB(16, 0, 16, bottom),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    // 로그인 세션이 바뀌면 이전 세션에서 입력한 글을 비운다(번역 상태는 Notifier가 비운다).
    ref.listen(authProvider, (previous, next) {
      if (previous != null && previous.sessionId != next.sessionId) {
        _input.clear();
      }
    });
    final keyboardOpen = KeyboardVisibility.of(context);
    final languages = _buildLanguages();
    final card = _buildCard(keyboardOpen);
    final footer = _buildFooter(keyboardOpen);
    // 카드 밖 빈 곳을 누르면 키보드를 닫는다.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _inputFocus.unfocus,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: SizedBox(
            height: math.max(
              constraints.maxHeight,
              keyboardOpen ? _minHeightWithKeyboard : _minHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  languages,
                  const SizedBox(height: 12),
                  Expanded(child: card),
                  if (keyboardOpen)
                    footer
                  else ...[
                    const SizedBox(height: 12),
                    NavigationCaptureControls(
                      controller: widget.navigationCapture,
                      child: footer,
                    ),
                    const SizedBox(height: BottomMenuMetrics.contentClearance),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLanguages() {
    final (source, target) = ref.watch(
      photoTranslationProvider.select(
        (state) => (state.sourceLanguageCode, state.targetLanguageCode),
      ),
    );
    return TranslationLanguageSwap(
      sourceLabel: _labelOf(source),
      targetLabel: _labelOf(target),
      onPickSource: () => unawaited(_pickLanguage(source: true)),
      onPickTarget: () => unawaited(_pickLanguage(source: false)),
      onSwap: source == 'auto' ? null : _swapLanguages,
    );
  }

  Widget _buildCard(bool keyboardOpen) {
    final notifier = ref.read(textTranslationProvider.notifier);
    return TranslationInputCard(
      controller: _input,
      focusNode: _inputFocus,
      state: ref.watch(textTranslationProvider),
      keyboardOpen: keyboardOpen,
      onChanged: notifier.setText,
      onRetry: notifier.retry,
      onOpenLanguagePacks: _openLanguagePacks,
      actions: NavigationCaptureControls(
        controller: widget.navigationCapture,
        child: _buildActions(),
      ),
    );
  }

  Widget _buildActions() {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: TranslationModelPicker(
              models: ref.watch(translationModelListProvider),
              selectedId: ref.watch(translationModelProvider),
              onSelected: ref.read(translationModelProvider.notifier).select,
              onReload: () => ref.invalidate(translationModelListProvider),
            ),
          ),
        ),
        const SizedBox(width: 12),
        IconButton.filled(
          tooltip: TranslationHomeScreen.cameraTooltip,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(_actionSize),
          ),
          onPressed: _openCamera,
          icon: const Icon(Icons.photo_camera),
        ),
        const SizedBox(width: 12),
        _VoiceButton(size: _actionSize, onPressed: _showVoiceMessage),
      ],
    );
  }

  /// 고른 언어 가운데 내려받지 않은 언어팩이 있는지. 확인하지 못했으면 없다고 단정하지 않는다.
  bool _needsLanguagePack() {
    final (source, target) = ref.watch(
      photoTranslationProvider.select(
        (state) => (state.sourceLanguageCode, state.targetLanguageCode),
      ),
    );
    final installed = ref.watch(
      offlineLanguagePacksProvider.select((packs) => packs.installed),
    );
    return source != target &&
        (installed[source] == false || installed[target] == false);
  }

  /// 카드 아래 줄: 왼쪽 안내와 오른쪽 언어팩 다운로드 버튼. 키보드가 열려 있으면 오프라인 안내만 보인다.
  Widget _buildFooter(bool keyboardOpen) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final onDevice = ref.watch(
      textTranslationProvider.select((state) => state.onDevice),
    );
    final needsPack = _needsLanguagePack();
    final status = onDevice
        ? TranslationHomeScreen.offlineLabel
        : needsPack && !keyboardOpen
        ? TranslationHomeScreen.packNeededLabel
        : null;
    if (keyboardOpen && status == null) return const SizedBox(height: 8);
    // 한 줄에 안내와 버튼이 나란히 들어가도록 글자는 조금만 키운다.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: keyboardOpen ? 36 : 48),
        child: Row(
          children: [
            Expanded(
              child: status == null
                  ? const SizedBox.shrink()
                  : Semantics(
                      liveRegion: true,
                      child: Text(
                        status,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: onDevice
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          fontWeight: onDevice ? FontWeight.w500 : null,
                        ),
                      ),
                    ),
            ),
            if (!keyboardOpen) ...[
              const SizedBox(width: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(7)),
                  ),
                ),
                onPressed: _openLanguagePacks,
                child: const Text(TranslationInputCard.languagePackLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 누르는 동안 0.92배로 줄고 색이 바뀌는 음성 버튼.
class _VoiceButton extends StatefulWidget {
  const _VoiceButton({required this.size, required this.onPressed});

  final double size;
  final VoidCallback onPressed;

  @override
  State<_VoiceButton> createState() => _VoiceButtonState();
}

class _VoiceButtonState extends State<_VoiceButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? .92 : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: IconButton(
          tooltip: TranslationHomeScreen.voiceTooltip,
          style: IconButton.styleFrom(
            fixedSize: Size.square(widget.size),
            backgroundColor: _pressed
                ? colorScheme.primaryContainer
                : colorScheme.surface,
            foregroundColor: colorScheme.onSurface,
          ),
          onPressed: widget.onPressed,
          icon: const Icon(Icons.mic),
        ),
      ),
    );
  }
}
