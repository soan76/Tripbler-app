import 'package:flutter/foundation.dart';

import '../../models/assistant/assistant_response.dart';

enum AssistantBubbleRole { user, assistant }

/// 말풍선 종류. 화면은 종류에 따라 버튼을 붙인다.
enum AssistantBubbleKind {
  /// 일반 문장.
  normal,

  /// 연결 불가: 일정·번역·환율·다시 시도 버튼(오프라인 안내).
  offline,

  /// 응답이 늦음: 다시 시도 버튼.
  slow,

  /// 오류 안내. [AssistantBubble.retryText]가 있으면 다시 시도 버튼.
  error,
}

@immutable
class AssistantBubble {
  const AssistantBubble({
    required this.id,
    required this.role,
    required this.text,
    this.kind = AssistantBubbleKind.normal,
    this.retryText,
    this.resultActionId,
  });

  final int id;
  final AssistantBubbleRole role;
  final String text;
  final AssistantBubbleKind kind;

  /// 다시 시도할 때 보낼 문장(새 requestId로 보낸다).
  final String? retryText;

  /// "결과 보기" 버튼이 실행할 지시. 응답을 기다리는 동안 사용자가 탭을 옮겼을 때만 있다.
  final String? resultActionId;

  AssistantBubble withoutResultAction() => AssistantBubble(
    id: id,
    role: role,
    text: text,
    kind: kind,
    retryText: retryText,
  );
}

/// AI 집사 화면 상태. 작업 중인 값(대화 ID, 실행한 지시 등)은 Notifier의 필드에 둔다.
@immutable
class AssistantState {
  const AssistantState({
    this.bubbles = const [],
    this.isSending = false,
    this.isLocating = false,
    this.pending,
    this.draftToRestore,
    this.draftRevision = 0,
  });

  final List<AssistantBubble> bubbles;

  /// 응답을 기다리는 중. 취소 버튼을 보인다.
  final bool isSending;

  /// 위치 답을 보내려고 현재 위치를 찾는 중.
  final bool isLocating;

  /// 답을 기다리는 질문(선택지·위치 요청·이어서 할지). 새 요청을 보내면 지운다.
  final AssistantPending? pending;

  /// 보내지 못한 문장. 화면이 [draftRevision]이 바뀔 때 입력란에 되돌린다.
  final String? draftToRestore;
  final int draftRevision;

  bool get isBusy => isSending || isLocating;

  AssistantState copyWith({
    List<AssistantBubble>? bubbles,
    bool? isSending,
    bool? isLocating,
    AssistantPending? pending,
    bool clearPending = false,
    String? draftToRestore,
    int? draftRevision,
  }) => AssistantState(
    bubbles: bubbles == null ? this.bubbles : List.unmodifiable(bubbles),
    isSending: isSending ?? this.isSending,
    isLocating: isLocating ?? this.isLocating,
    pending: clearPending ? null : pending ?? this.pending,
    draftToRestore: draftToRestore ?? this.draftToRestore,
    draftRevision: draftRevision ?? this.draftRevision,
  );
}
