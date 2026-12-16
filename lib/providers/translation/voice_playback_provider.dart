import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/text_to_speech_service.dart';
import 'voice_translation_provider.dart';

/// 번역문 발음 재생 상태.
@immutable
class VoicePlaybackState {
  const VoicePlaybackState({this.cardId, this.notice});

  /// 번역문을 읽고 있는 카드. 읽지 않으면 null이다.
  final int? cardId;

  /// 재생하지 못했을 때의 짧은 안내.
  final VoiceNotice? notice;
}

/// 음성 번역 카드의 번역문을 기기 음성으로 들려준다. 한 번에 카드 하나만 읽는다.
class VoicePlaybackNotifier extends Notifier<VoicePlaybackState> {
  static const String failedMessage = '발음을 재생하지 못했어요. 다시 시도해 주세요.';
  static const String languageUnavailableMessage =
      '이 기기에는 이 언어의 음성이 없어요. 기기의 음성 설정을 확인해 주세요.';

  /// 재생 번호. 앞 재생의 늦은 결과를 버린다.
  int _playId = 0;
  int _noticeId = 0;

  @override
  VoicePlaybackState build() {
    // 읽던 카드가 사라지면(로그인 세션 변경, 카드 수 상한) 멈춘다.
    ref.listen(voiceTranslationProvider.select((state) => state.cards), (
      _,
      cards,
    ) {
      final cardId = state.cardId;
      if (cardId != null && !cards.any((card) => card.id == cardId)) stop();
    });
    return const VoicePlaybackState();
  }

  /// [card]의 번역문을 읽는다. 그 카드를 읽는 중이면 멈춘다. 마이크를 쓰는 동안에는 읽지 않는다.
  void toggle(VoiceCard card) {
    if (state.cardId == card.id) {
      stop();
      return;
    }
    final text = card.translated;
    if (text == null || text.isEmpty) return;
    if (ref.read(voiceTranslationProvider).listen != VoiceListenStatus.idle) {
      return;
    }
    unawaited(_play(card.id, text, card.targetCode));
  }

  void stop() {
    if (!ref.mounted || state.cardId == null) return;
    _playId++;
    state = const VoicePlaybackState();
    unawaited(ref.read(textToSpeechServiceProvider).stop());
  }

  Future<void> _play(int cardId, String text, String languageCode) async {
    final playId = ++_playId;
    state = VoicePlaybackState(cardId: cardId);
    final result = await ref
        .read(textToSpeechServiceProvider)
        .speak(text, languageCode);
    if (!ref.mounted || playId != _playId) return;
    state = VoicePlaybackState(
      notice: switch (result) {
        SpeakResult.completed || SpeakResult.stopped => null,
        SpeakResult.languageUnavailable => VoiceNotice(
          ++_noticeId,
          languageUnavailableMessage,
        ),
        SpeakResult.failed => VoiceNotice(++_noticeId, failedMessage),
      },
    );
  }
}

final voicePlaybackProvider =
    NotifierProvider<VoicePlaybackNotifier, VoicePlaybackState>(
      VoicePlaybackNotifier.new,
    );
