import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;

import '../providers/translation/photo_translation_provider.dart';
import '../providers/translation/voice_playback_provider.dart';
import '../providers/translation/voice_translation_provider.dart';
import '../widgets/navigation/bottom_menu_capture_marks.dart';
import '../widgets/navigation/navigation_capture_controller.dart';
import '../widgets/translation/offline_language_packs_dialog.dart';
import '../widgets/translation/translation_language_picker.dart';
import '../widgets/translation/translation_language_swap.dart';
import '../widgets/translation/voice/voice_mic_hint.dart';
import '../widgets/translation/voice/voice_translation_card.dart';

/// 대화형 음성 번역 화면(설계 docs/voice-translation.md). 하단 메뉴의 현재 화면 버튼이 마이크가 된다.
class VoiceTranslationScreen extends ConsumerStatefulWidget {
  const VoiceTranslationScreen({
    super.key,
    this.navigationCapture,
    this.active = true,
    this.onBack,
  });

  final NavigationCaptureController? navigationCapture;

  /// 번역 기본 화면으로 돌아간다. null이면 뒤로 버튼을 보이지 않는다.
  final VoidCallback? onBack;

  /// 화면이 보이는지(번역 탭에서 음성 화면을 열었고 번역 탭이 선택됨). 꺼지면 듣던 발화를 버린다.
  final bool active;

  static const String emptyHint = '마이크를 누르고 말해 보세요.\n말이 끝나면 자동으로 번역해요.';
  static const String permissionMessage = '음성 번역을 하려면 마이크와 음성 인식 권한이 필요해요.';
  static const String openSettingsLabel = '설정 열기';
  static const String backTooltip = '뒤로';
  static const String unavailableMessage = '이 기기에서는 음성 인식을 쓸 수 없어요.';
  static String localeUnavailableMessage(String language) =>
      '이 기기에서는 $language 음성 인식을 쓸 수 없어요. 위쪽에서 언어를 바꿔 주세요.';

  @override
  ConsumerState<VoiceTranslationScreen> createState() =>
      _VoiceTranslationScreenState();
}

class _VoiceTranslationScreenState
    extends ConsumerState<VoiceTranslationScreen> {
  /// 카드 목록 위에 안내가 뜰 때 목록에 남겨 둘 높이(안내와의 간격 8 포함).
  static const double _minListSpace = 80;

  final ScrollController _scroll = ScrollController();

  /// 사용자가 위로 올려 이전 카드를 보고 있지 않은지. 이때만 새 내용으로 따라 내려간다.
  bool _followBottom = true;

  // 정리(dispose) 때는 ref를 쓸 수 없으므로 처음에 받아 둔다.
  late final VoiceTranslationNotifier _notifier;
  late final VoicePlaybackNotifier _playback;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _notifier = ref.read(voiceTranslationProvider.notifier);
    _playback = ref.read(voicePlaybackProvider.notifier);
    _scroll.addListener(_onScroll);
    // 앱이 백그라운드로 가면 발음 재생을 멈추고 확정 전 발화를 버린다. 권한 창이 뜨는 inactive에서는 버리지 않는다.
    _lifecycle = AppLifecycleListener(onHide: _stopAudio, onPause: _stopAudio);
  }

  @override
  void didUpdateWidget(VoiceTranslationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) _stopAfterBuild();
  }

  void _stopAudio() {
    _notifier.cancelListening();
    _playback.stop();
  }

  /// 듣기와 재생을 멈춘다. 위젯 수명 주기(빌드 중)에서는 provider를 바꿀 수 없어 빌드가 끝난 뒤 한다.
  void _stopAfterBuild() => scheduleMicrotask(_stopAudio);

  @override
  void dispose() {
    _stopAfterBuild();
    _lifecycle.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    _followBottom = _scroll.position.extentAfter < 48;
  }

  void _scrollToEnd({required bool force}) {
    if (!force && !_followBottom) return;
    _followBottom = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(end);
      } else {
        unawaited(
          _scroll.animateTo(
            end,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  void _showNotice(VoiceNotice notice) {
    if (!widget.active) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(notice.message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          // 마이크 위 안내와 하단 메뉴 마이크를 가리지 않게 그 위에 띄운다.
          margin: const EdgeInsets.fromLTRB(
            16,
            0,
            16,
            BottomMenuMetrics.contentClearance + 64,
          ),
        ),
      );
  }

  Future<void> _fixLanguages(String source) => pickTranslationLanguage(
    context,
    ref,
    source: source == 'auto',
    allowAuto: false,
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(voiceTranslationProvider.select((state) => state.notice), (
      previous,
      next,
    ) {
      if (next != null && next != previous) _showNotice(next);
    });
    ref.listen(voicePlaybackProvider.select((state) => state.notice), (
      _,
      next,
    ) {
      if (next != null) _showNotice(next);
    });
    // 카드가 늘거나 마지막 카드의 글·상태가 바뀌면 아래로 따라간다. 새 카드는 늘 보이게 한다.
    ref.listen(
      voiceTranslationProvider.select(
        (state) => (
          state.cards.length,
          state.cards.lastOrNull?.original,
          state.cards.lastOrNull?.status,
        ),
      ),
      (previous, next) => _scrollToEnd(force: previous?.$1 != next.$1),
    );

    final state = ref.watch(voiceTranslationProvider);
    final playingId = ref.watch(
      voicePlaybackProvider.select((state) => state.cardId),
    );
    final (source, target) = ref.watch(
      photoTranslationProvider.select(
        (state) => (state.sourceLanguageCode, state.targetLanguageCode),
      ),
    );
    final canSpeak = VoiceMicHint.canSpeak(source, target);
    final micReady =
        widget.active &&
        canSpeak &&
        state.issue != VoiceIssue.localeUnavailable &&
        (state.listen == VoiceListenStatus.idle ||
            state.listen == VoiceListenStatus.listening);

    return NavigationCaptureBinding(
      controller: widget.navigationCapture,
      // build마다 새 클로저를 넘기면 메뉴가 매번 다시 그려지므로 메서드 tear-off를 넘긴다.
      onCapture: micReady ? _notifier.toggle : null,
      busy: widget.active && state.isListening,
      cameraScreen: true,
      kind: CaptureKind.mic,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            NavigationCaptureControls(
              controller: widget.navigationCapture,
              child: Row(
                children: [
                  if (widget.onBack case final onBack?)
                    IconButton(
                      tooltip: VoiceTranslationScreen.backTooltip,
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back),
                    ),
                  Expanded(
                    child: TranslationLanguageSwap(
                      oneWay: true,
                      sourceLabel: translationLanguageLabel(source),
                      targetLabel: translationLanguageLabel(target),
                      onPickSource: () => unawaited(
                        pickTranslationLanguage(
                          context,
                          ref,
                          source: true,
                          allowAuto: false,
                        ),
                      ),
                      onPickTarget: () => unawaited(
                        pickTranslationLanguage(context, ref, source: false),
                      ),
                      onSwap: source == 'auto'
                          ? null
                          : () => swapTranslationLanguages(ref),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(child: _buildBody(state, playingId)),
            const SizedBox(height: 8),
            NavigationCaptureControls(
              controller: widget.navigationCapture,
              child: Center(
                child: VoiceMicHint(
                  sourceCode: source,
                  targetCode: target,
                  speakingSource: state.speakingSource,
                  listening: state.isListening,
                  localeUnavailable:
                      state.issue == VoiceIssue.localeUnavailable,
                  onFixLanguages: () => unawaited(_fixLanguages(source)),
                ),
              ),
            ),
            const SizedBox(height: BottomMenuMetrics.contentClearance),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(VoiceTranslationState state, int? playingId) {
    final issue = _issueView(state);
    if (state.cards.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child:
              issue ??
              _message(VoiceTranslationScreen.emptyHint, icon: Icons.mic_none),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (issue != null) ...[
            // 작은 화면·큰 글자에서는 안내를 스크롤하게 해 카드 목록과 함께 화면 안에 둔다.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.max(
                  constraints.maxHeight - _minListSpace,
                  constraints.maxHeight / 2,
                ),
              ),
              child: SingleChildScrollView(child: issue),
            ),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: ListView.separated(
              controller: _scroll,
              padding: const EdgeInsets.only(bottom: 8),
              itemCount: state.cards.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final card = state.cards[index];
                return VoiceTranslationCard(
                  key: ValueKey('voice-card-${card.id}'),
                  card: card,
                  playing: card.id == playingId,
                  onTogglePlay: state.listen == VoiceListenStatus.idle
                      ? () => _playback.toggle(card)
                      : null,
                  onRetry: () => _notifier.retry(card.id),
                  onOpenLanguagePacks: () =>
                      unawaited(showOfflineLanguagePacks(context)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget? _issueView(VoiceTranslationState state) {
    switch (state.issue) {
      case null:
        return null;
      case VoiceIssue.permissionDenied:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _message(
              VoiceTranslationScreen.permissionMessage,
              icon: Icons.mic_off_outlined,
              problem: true,
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => unawaited(openAppSettings()),
              child: const Text(VoiceTranslationScreen.openSettingsLabel),
            ),
          ],
        );
      case VoiceIssue.unavailable:
        return _message(
          VoiceTranslationScreen.unavailableMessage,
          icon: Icons.mic_off_outlined,
          problem: true,
        );
      case VoiceIssue.localeUnavailable:
        return _message(
          VoiceTranslationScreen.localeUnavailableMessage(
            translationLanguageLabel(state.issueLanguageCode ?? 'auto'),
          ),
          icon: Icons.mic_off_outlined,
          problem: true,
        );
    }
  }

  /// 안내 문구. [problem]이면 아이콘을 오류색으로 두어 빈 화면 안내와 구분한다.
  Widget _message(String text, {required IconData icon, bool problem = false}) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Icon(
            icon,
            size: 32,
            color: problem ? colorScheme.error : colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
