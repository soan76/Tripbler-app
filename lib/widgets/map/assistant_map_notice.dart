import 'package:flutter/material.dart';

/// 지도 검색창 아래에 띄우는 AI 집사 안내(예: "학교 1곳을 지도에 표시했어요.").
///
/// 집사가 장소를 지도에 띄우면 탭이 지도로 바뀌어 집사 말풍선이 보이지 않으므로, 같은 문구를
/// 여기에도 보여 준다. 닫기 버튼으로 숨길 수 있고 결과는 그대로 남는다.
class AssistantMapNotice extends StatelessWidget {
  const AssistantMapNotice({
    super.key,
    required this.message,
    required this.onDismissed,
  });

  final String message;
  final VoidCallback onDismissed;

  /// 누가 띄운 결과인지 알리는 머리말. 하단 메뉴 AI 버튼과 같은 아이콘을 쓴다.
  static const String sourceLabel = 'AI 집사';

  /// 지도를 덜 가리도록 문구는 세 줄까지만 보인다. 전체 문구는 집사 대화에 남아 있다.
  static const int maxMessageLines = 3;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // 탭이 바뀌며 나타나는 안내라 낭독기가 바로 읽게 한다("AI 집사, 학교 1곳을 …").
    return Semantics(
      liveRegion: true,
      child: Material(
        // 검색창과 같은 표면색·그림자로 한 묶음처럼 보이게 하고, 강조는 머리말에만 둔다.
        color: colorScheme.surfaceContainerHighest,
        elevation: 3,
        shadowColor: colorScheme.shadow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.auto_awesome,
                            size: 16,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              sourceLabel,
                              style: textTheme.labelMedium?.copyWith(
                                color: colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        message,
                        maxLines: maxMessageLines,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // 문구가 여러 줄이어도 닫기 버튼은 머리말 쪽 위에 둔다(터치 영역 48).
              IconButton(
                tooltip: '안내 닫기',
                color: colorScheme.onSurfaceVariant,
                icon: const Icon(Icons.close),
                onPressed: onDismissed,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
