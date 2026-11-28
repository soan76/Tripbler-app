import 'package:flutter/material.dart';

import '../../utils/duty_free/duty_free_format.dart';

/// 면세 화면의 여행 조각(docs/mockups/duty-free.md 2절): 여행 없음 화면, 여행 마침 알림.

/// 여행 없음: 처음 열었거나 여행을 마친 뒤. 물건 입력 버튼은 없다.
class DutyFreeNoTripView extends StatelessWidget {
  const DutyFreeNoTripView({
    super.key,
    required this.pastCount,
    required this.onStart,
    required this.onOpenPast,
    required this.bottomClearance,
  });

  static const String title = '여행할 나라를 골라 주세요';

  final int pastCount;
  final VoidCallback onStart;
  final VoidCallback onOpenPast;

  /// 아래 가운데 하단 메뉴에 가리지 않게 비우는 높이.
  final double bottomClearance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return ListView(
      key: const ValueKey('duty-free-no-trip'),
      padding: EdgeInsets.only(bottom: bottomClearance),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 56, 28, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                '나라를 고르면 현지 통화로 금액을 넣고,\n한국에 들어올 때의 면세 한도를 계산해요.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const ValueKey('duty-free-start-trip'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: onStart,
                child: const Text('여행 시작하기'),
              ),
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.symmetric(
              horizontal: BorderSide(
                color: colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
          child: ListTile(
            key: const ValueKey('duty-free-open-past'),
            minTileHeight: 56,
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            title: const Text('지난 여행'),
            // 다른 화면으로 넘어간다는 것을 오른쪽 화살표로 알린다.
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$pastCount개',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
              ],
            ),
            onTap: onOpenPast,
          ),
        ),
      ],
    );
  }
}

/// 귀국일 다음 날부터 화면 위에 띄우는 "여행을 마쳤나요?". 자동으로 지우지 않는다.
class DutyFreeEndPrompt extends StatelessWidget {
  const DutyFreeEndPrompt({
    super.key,
    required this.returnDate,
    required this.onEnd,
    required this.onLater,
  });

  final DateTime returnDate;
  final VoidCallback onEnd;

  /// "아직 여행 중": 다음 날 다시 묻는다.
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final fg = colorScheme.onPrimaryContainer;
    final day = DutyFreeFormat.monthDay(returnDate);
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('duty-free-end-prompt'),
        color: colorScheme.primaryContainer,
        padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '여행을 마쳤나요? ',
                    style: theme.textTheme.titleSmall?.copyWith(color: fg),
                  ),
                  TextSpan(
                    text: '$day 귀국 일정이 지났어요. 여행을 마치면 이번 여행의 면세 계산을 정리해요.',
                  ),
                ],
              ),
              style: theme.textTheme.bodyMedium?.copyWith(color: fg),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  key: const ValueKey('duty-free-end-prompt-end'),
                  onPressed: onEnd,
                  child: const Text('여행 마치기'),
                ),
                TextButton(
                  key: const ValueKey('duty-free-end-prompt-later'),
                  style: TextButton.styleFrom(foregroundColor: fg),
                  onPressed: onLater,
                  child: const Text('아직 여행 중'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
