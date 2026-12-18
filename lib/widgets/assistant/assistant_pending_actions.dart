import 'package:flutter/material.dart';

import '../../models/assistant/assistant_response.dart';
import '../../presentation/assistant/assistant_phrases.dart';

/// 답을 기다리는 질문의 버튼: 선택지, 또는 위치 요청이면 "현재 위치 보내기".
/// 되묻기(clarification)는 버튼 없이 입력란으로 답한다.
/// 질문 말풍선 바로 아래에 두어 무엇에 대한 답인지 이어서 보이게 한다.
class AssistantPendingActions extends StatelessWidget {
  const AssistantPendingActions({
    super.key,
    required this.pending,
    required this.enabled,
    required this.onChoose,
    required this.onSendLocation,
  });

  final AssistantPending pending;
  final bool enabled;
  final ValueChanged<AssistantChoice> onChoose;
  final VoidCallback onSendLocation;

  @override
  Widget build(BuildContext context) {
    if (pending.kind == AssistantPending.location) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: enabled ? onSendLocation : null,
            icon: const Icon(Icons.my_location, size: 18),
            label: const Text('현재 위치 보내기'),
          ),
        ),
      );
    }
    if (pending.choices.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final choice in pending.choices)
            OutlinedButton(
              onPressed: enabled ? () => onChoose(choice) : null,
              child: Text(AssistantPhrases.message(choice.label)),
            ),
        ],
      ),
    );
  }
}
