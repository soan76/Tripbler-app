import 'package:flutter/foundation.dart' show immutable, listEquals;

import '../../models/translation/translation_model.dart';

enum VoiceCardStatus { listening, translating, completed, failed }

/// 발화 하나의 원문과 번역. 언어와 모델은 발화를 확정할 때 정하며 나중에 바뀌어도 그대로다.
@immutable
class VoiceCard {
  const VoiceCard({
    required this.id,
    required this.sourceCode,
    required this.targetCode,
    required this.original,
    this.incoming = false,
    this.modelId,
    this.translated,
    this.status = VoiceCardStatus.listening,
    this.errorMessage,
    this.rateLimited = false,
    this.needsLanguagePack = false,
    this.modelUnavailable = false,
    this.usedModel,
    this.onDevice = false,
    this.attempt = 0,
  });

  final int id;
  final String sourceCode;
  final String targetCode;
  final String original;

  /// 상대가 말해(번역 언어 차례) 내 언어로 번역을 받는 카드인지. 언어를 맞바꿔도 바뀌지 않는다.
  final bool incoming;

  /// 확정할 때 고른 번역 모델. null이면 서버가 정한다.
  final String? modelId;
  final String? translated;
  final VoiceCardStatus status;
  final String? errorMessage;

  /// 호출 한도를 넘어 실패했는지.
  final bool rateLimited;

  /// 언어팩을 내려받으면 나아질 수 있는 오프라인 실패인지.
  final bool needsLanguagePack;

  /// 고른 모델이 서버에서 사라져 실패했는지. 다시 시도하면 지금 고른 모델을 쓴다.
  final bool modelUnavailable;
  final TranslationModel? usedModel;
  final bool onDevice;

  /// 번역 시도 번호. 다시 시도할 때마다 올라가며, 번호가 다른 늦은 응답은 버린다.
  final int attempt;

  VoiceCard copyWith({
    String? original,
    String? modelId,
    String? translated,
    VoiceCardStatus? status,
    String? errorMessage,
    bool? rateLimited,
    bool? needsLanguagePack,
    bool? modelUnavailable,
    TranslationModel? usedModel,
    bool? onDevice,
    int? attempt,
    bool clearError = false,
  }) => VoiceCard(
    id: id,
    sourceCode: sourceCode,
    targetCode: targetCode,
    original: original ?? this.original,
    incoming: incoming,
    modelId: modelId ?? this.modelId,
    translated: translated ?? this.translated,
    status: status ?? this.status,
    errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    rateLimited: clearError ? false : rateLimited ?? this.rateLimited,
    needsLanguagePack: clearError
        ? false
        : needsLanguagePack ?? this.needsLanguagePack,
    modelUnavailable: clearError
        ? false
        : modelUnavailable ?? this.modelUnavailable,
    usedModel: usedModel ?? this.usedModel,
    onDevice: onDevice ?? this.onDevice,
    attempt: attempt ?? this.attempt,
  );
}

/// 마이크 상태. [preparing]·[stopping] 중에는 마이크를 다시 눌러도 무시한다.
enum VoiceListenStatus { idle, preparing, listening, stopping }

/// 마이크를 쓸 수 없는 이유.
enum VoiceIssue { permissionDenied, unavailable, localeUnavailable }

/// 잠깐 보이는 안내. 같은 문구도 다시 보이도록 번호를 붙인다.
@immutable
class VoiceNotice {
  const VoiceNotice(this.id, this.message);
  final int id;
  final String message;
}

@immutable
class VoiceTranslationState {
  const VoiceTranslationState({
    this.cards = const [],
    this.listen = VoiceListenStatus.idle,
    this.speakingSource = true,
    this.issue,
    this.issueLanguageCode,
    this.notice,
  });

  /// 만든 순서대로 쌓인 카드.
  final List<VoiceCard> cards;
  final VoiceListenStatus listen;

  /// true면 원문 언어로, false면 번역 언어로 말할 차례다.
  final bool speakingSource;
  final VoiceIssue? issue;

  /// [VoiceIssue.localeUnavailable]일 때 인식할 수 없는 언어.
  final String? issueLanguageCode;
  final VoiceNotice? notice;

  bool get isListening =>
      listen == VoiceListenStatus.listening ||
      listen == VoiceListenStatus.stopping;

  VoiceTranslationState copyWith({
    List<VoiceCard>? cards,
    VoiceListenStatus? listen,
    bool? speakingSource,
    VoiceIssue? issue,
    String? issueLanguageCode,
    VoiceNotice? notice,
    bool clearIssue = false,
  }) => VoiceTranslationState(
    cards: cards ?? this.cards,
    listen: listen ?? this.listen,
    speakingSource: speakingSource ?? this.speakingSource,
    issue: clearIssue ? null : issue ?? this.issue,
    issueLanguageCode: clearIssue
        ? null
        : issueLanguageCode ?? this.issueLanguageCode,
    notice: notice ?? this.notice,
  );

  @override
  bool operator ==(Object other) =>
      other is VoiceTranslationState &&
      listEquals(other.cards, cards) &&
      other.listen == listen &&
      other.speakingSource == speakingSource &&
      other.issue == issue &&
      other.issueLanguageCode == issueLanguageCode &&
      other.notice == notice;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(cards),
    listen,
    speakingSource,
    issue,
    issueLanguageCode,
    notice,
  );
}

/// [maxCards]를 넘으면 가장 오래된 끝난 카드부터 뺀다. 듣는 중·번역 중 카드는 남긴다.
List<VoiceCard> cappedVoiceCards(List<VoiceCard> cards, int maxCards) {
  var excess = cards.length - maxCards;
  if (excess <= 0) return cards;
  final kept = <VoiceCard>[];
  for (final card in cards) {
    final ended =
        card.status == VoiceCardStatus.completed ||
        card.status == VoiceCardStatus.failed;
    if (excess > 0 && ended) {
      excess--;
    } else {
      kept.add(card);
    }
  }
  return kept;
}
