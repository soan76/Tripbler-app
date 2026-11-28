import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/duty_free/duty_free_travel.dart';
import '../providers/duty_free/duty_free_provider.dart';
import '../utils/duty_free/duty_free_format.dart';
import '../widgets/schedule/schedule_impact_dialog.dart';

/// 지난 여행(docs/mockups/duty-free.md 2절): 여행을 마칠 때 남긴 요약 목록과 줄마다 삭제.
class DutyFreePastTripsScreen extends ConsumerWidget {
  const DutyFreePastTripsScreen({super.key});

  static const String title = '지난 여행';
  static const String emptyMessage = '지난 여행이 없어요';

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const DutyFreePastTripsScreen()),
  );

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    PastDutyFreeTrip trip,
  ) async {
    final ok = await confirmScheduleImpact(
      context,
      title: '${trip.name} 여행 요약을 삭제할까요?',
      lines: [
        ScheduleImpactLine(
          '${DutyFreeFormat.period(trip.from, trip.to)} · '
          '${DutyFreeFormat.pastTrip(trip)}',
        ),
        const ScheduleImpactLine('지금 여행과 면세 계산에는 영향이 없어요.'),
        const ScheduleImpactLine('되돌릴 수 없어요.', warning: true),
      ],
      confirmLabel: '삭제',
    );
    if (!ok || !context.mounted) return;
    String message;
    try {
      await ref.read(dutyFreeProvider.notifier).deletePastTrip(trip.id);
      message = '지난 여행을 삭제했어요';
    } catch (_) {
      message = '삭제하지 못했어요. 다시 시도해 주세요.';
    }
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final past = ref.watch(dutyFreeProvider.select((s) => s.trip.pastTrips));
    final sub = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(title: const Text(title)),
      body: past.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      emptyMessage,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '여행을 마칠 때 요약을 남기면 여기에 모여요.',
                      textAlign: TextAlign.center,
                      style: sub,
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: Text('요약만 남아 있어요(물건 목록은 지움)', style: sub),
                ),
                for (final trip in past)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: colorScheme.surfaceContainerHighest,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 4, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: MergeSemantics(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    trip.name,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  Text(
                                    '${DutyFreeFormat.period(trip.from, trip.to)}'
                                    ' · ${DutyFreeFormat.pastTrip(trip)}',
                                    style: sub,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          TextButton(
                            key: ValueKey('duty-free-past-delete-${trip.id}'),
                            style: TextButton.styleFrom(
                              foregroundColor: colorScheme.error,
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: () => _delete(context, ref, trip),
                            child: const Text('삭제'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
