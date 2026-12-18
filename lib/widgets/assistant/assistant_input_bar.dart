import 'package:flutter/material.dart';

/// 문장 입력과 보내기. 응답을 기다리는 동안 보내기 버튼은 취소 버튼이 된다.
class AssistantInputBar extends StatelessWidget {
  const AssistantInputBar({
    super.key,
    required this.controller,
    required this.isSending,
    required this.enabled,
    required this.onSend,
    required this.onCancel,
  });

  static const int maxLength = 500;

  // 걸으면서 한 손으로 누르기 쉽게 보이는 크기부터 48dp로 둔다.
  static final ButtonStyle _actionStyle = IconButton.styleFrom(
    minimumSize: const Size.square(48),
  );

  final TextEditingController controller;
  final bool isSending;
  final bool enabled;
  final VoidCallback onSend;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            enabled: enabled,
            minLines: 1,
            maxLines: 4,
            maxLength: maxLength,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => onSend(),
            decoration: const InputDecoration(
              hintText: '예: 오사카역 근처 카페 찾아줘',
              counterText: '',
            ),
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          // 한 줄일 때 입력란(56dp)과 가운데가 맞도록 띄운다.
          padding: const EdgeInsets.only(bottom: 4),
          child: isSending
              ? IconButton.filledTonal(
                  tooltip: '요청 취소',
                  style: _actionStyle,
                  onPressed: onCancel,
                  icon: const Icon(Icons.stop),
                )
              // 빈 문장은 보낼 수 없으니 글자가 들어올 때만 버튼을 켠다.
              : ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (context, value, _) => IconButton.filled(
                    tooltip: '보내기',
                    style: _actionStyle,
                    onPressed: enabled && value.text.trim().isNotEmpty
                        ? onSend
                        : null,
                    icon: const Icon(Icons.send),
                  ),
                ),
        ),
      ],
    );
  }
}
