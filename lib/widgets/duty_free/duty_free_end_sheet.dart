import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/duty_free/duty_free_provider.dart';
import '../../utils/duty_free/duty_free_format.dart';
import '../schedule/schedule_editor_fields.dart' show ScheduleFailureBanner;
import '../schedule/schedule_sheet_parts.dart';

/// 여행 마치기 카드(docs/mockups/duty-free.md 2절).
///
/// 나라·기간·산 물건 수·일반 물품 합계·별도 기준 요약을 보여 주고, 지난 여행에 요약 남기기
/// (기본)와 완전히 지우기 중에서 고른다. 마치면 화면에 보일 알림 글자를 돌려주며 닫는다.
class DutyFreeEndSheet extends ConsumerStatefulWidget {
  const DutyFreeEndSheet({super.key});

  static Future<String?> open(BuildContext context) =>
      ScheduleSheetFrame.show<String>(context, (_) => const DutyFreeEndSheet());

  @override
  ConsumerState<DutyFreeEndSheet> createState() => _DutyFreeEndSheetState();
}

class _DutyFreeEndSheetState extends ConsumerState<DutyFreeEndSheet> {
  bool _wipe = false;
  bool _saving = false;
  bool _failed = false;

  Future<void> _end() async {
    if (_saving) return;
    final wipe = _wipe;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await ref.read(dutyFreeProvider.notifier).endTravel(keepSummary: !wipe);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(wipe ? '여행 기록을 모두 지웠어요' : '지난 여행에 요약을 남겼어요');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // 지난 여행에 남길 값과 같은 요약을 보인다. 물건·규칙이 바뀌면 다시 그린다.
    ref.watch(dutyFreeProvider);
    ref.watch(dutyFreeRulesProvider);
    final preview = ref.read(dutyFreeProvider.notifier).endSummary();
    if (preview == null) return const SizedBox.shrink();
    final body = theme.textTheme.bodyMedium;
    final sub = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );

    Widget option(bool wipe, String title, String detail) =>
        RadioListTile<bool>(
          key: ValueKey('duty-free-end-${wipe ? 'wipe' : 'keep'}'),
          value: wipe,
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(detail),
        );

    return ScheduleSheetFrame(
      title: '여행 마치기',
      banner: _failed
          ? const ScheduleFailureBanner(message: '여행을 마치지 못했어요. 다시 시도해 주세요.')
          : null,
      rows: [
        ScheduleSheetRow(
          icon: Icons.luggage_outlined,
          label: '이번 여행',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${preview.name} 여행 · '
                '${DutyFreeFormat.period(preview.from, preview.to)}',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 2),
              Text(
                DutyFreeFormat.pastTrip(preview),
                key: const ValueKey('duty-free-end-summary'),
                style: body,
              ),
              const SizedBox(height: 4),
              Text('여행을 마치면 면세 화면이 비워지고 다음 여행을 새로 시작할 수 있어요.', style: sub),
            ],
          ),
        ),
        ScheduleSheetRow(
          icon: Icons.inventory_2_outlined,
          label: '기록',
          child: RadioGroup<bool>(
            groupValue: _wipe,
            onChanged: (v) {
              if (_saving || v == null) return;
              setState(() => _wipe = v);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                option(
                  false,
                  '지난 여행에 요약 남기기 (기본)',
                  '나라·기간·합계만 남기고 물건 목록과 영수증 기록은 지워요.',
                ),
                option(true, '완전히 지우기', '요약도 남기지 않아요. 되돌릴 수 없어요.'),
              ],
            ),
          ),
        ),
      ],
      footer: [
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          key: const ValueKey('duty-free-end-confirm'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            backgroundColor: _wipe ? colorScheme.error : null,
            foregroundColor: _wipe ? colorScheme.onError : null,
          ),
          onPressed: _saving ? null : _end,
          child: Text(_wipe ? '모두 지우고 마치기' : '요약 남기고 마치기'),
        ),
      ],
    );
  }
}
