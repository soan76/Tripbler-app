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

  /// 일반 물품 합계를 낼 수 없을 때 "합계 없이 남기기"를 직접 골랐는지.
  bool _withoutGeneral = false;

  Future<void> _end() async {
    if (_saving) return;
    final wipe = _wipe;
    final withoutGeneral = _withoutGeneral;
    // 화면을 그린 뒤 합계를 낼 수 없게 됐으면(예: 물건이나 환율이 바뀜) 저장하지 않고 다시
    // 그려 이유와 "합계 없이 남기기"를 보인다. 오류로 보이지 않는다.
    if (_generalNowMissing(wipe, withoutGeneral)) {
      setState(() => _failed = false);
      return;
    }
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await ref
          .read(dutyFreeProvider.notifier)
          .endTravel(keepSummary: !wipe, allowMissingGeneral: withoutGeneral);
    } catch (_) {
      if (mounted) {
        // 저장하는 사이에 합계를 낼 수 없게 된 경우는 오류 대신 직접 고르게 한다.
        final missing = _generalNowMissing(wipe, withoutGeneral);
        setState(() {
          _saving = false;
          _failed = !missing;
        });
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(wipe ? '여행 기록을 모두 지웠어요' : '지난 여행에 요약을 남겼어요');
  }

  /// 요약을 남기는데 지금 일반 물품 합계를 낼 수 없고, 합계 없이 남기기도 고르지 않았는지.
  bool _generalNowMissing(bool wipe, bool withoutGeneral) {
    if (wipe || withoutGeneral) return false;
    final preview = ref.read(dutyFreeProvider.notifier).endSummary();
    return preview != null && preview.generalUsd == null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // 지난 여행에 남길 값과 같은 요약을 보인다. 물건·규칙이 바뀌면 다시 그린다.
    ref.watch(dutyFreeProvider);
    final rules = ref.watch(dutyFreeRulesProvider).value;
    final ratesAsync = ref.watch(dutyFreeRatesProvider);
    final preview = ref.read(dutyFreeProvider.notifier).endSummary();
    if (preview == null) return const SizedBox.shrink();
    // 일반 물품 합계를 낼 수 없는 이유. 환율이 오면 다시 그려져 합계가 생긴다.
    final noGeneral = preview.generalUsd == null;
    final ratesLoading =
        noGeneral && ratesAsync.isLoading && !ratesAsync.hasValue;
    final ratesFailed = noGeneral && !ratesLoading && !ratesAsync.hasValue;
    // 요약을 남기는데 합계를 낼 수 없으면 "합계 없이 남기기"를 골라야 마칠 수 있다.
    final blocked = !_wipe && noGeneral && !_withoutGeneral;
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
                DutyFreeFormat.pastTrip(preview, rules: rules),
                key: const ValueKey('duty-free-end-summary'),
                style: body,
              ),
              // 합계 없이 남기기를 고른 뒤 환율이 와서 합계를 낼 수 있게 됐다.
              if (!noGeneral && !_wipe && _withoutGeneral) ...[
                const SizedBox(height: 8),
                Text(
                  '환율을 받아 일반 물품 합계도 함께 남겨요.',
                  key: const ValueKey('duty-free-end-general-arrived'),
                  style: sub,
                ),
              ],
              if (noGeneral && !_wipe) ...[
                const SizedBox(height: 8),
                _GeneralMissing(
                  loading: ratesLoading,
                  failed: ratesFailed,
                  chosen: _withoutGeneral,
                  enabled: !_saving,
                  onRetry: () => ref.invalidate(dutyFreeRatesProvider),
                  onChosen: (v) => setState(() => _withoutGeneral = v),
                ),
              ],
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
          onPressed: _saving || blocked ? null : _end,
          child: Text(_wipe ? '모두 지우고 마치기' : '요약 남기고 마치기'),
        ),
      ],
    );
  }
}

/// 일반 물품 합계를 낼 수 없을 때의 안내: 환율을 받는 중(기다리기), 받지 못함(다시 시도),
/// 그리고 합계 없이 남기는 결과를 먼저 보인 뒤 직접 고르는 칸.
class _GeneralMissing extends StatelessWidget {
  const _GeneralMissing({
    required this.loading,
    required this.failed,
    required this.chosen,
    required this.enabled,
    required this.onRetry,
    required this.onChosen,
  });

  final bool loading;
  final bool failed;
  final bool chosen;
  final bool enabled;
  final VoidCallback onRetry;
  final ValueChanged<bool> onChosen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sub = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final reason = loading
        ? '환율을 받는 중이에요. 받으면 일반 물품 합계를 함께 남겨요.'
        : failed
        ? '환율을 받지 못해 일반 물품 합계를 낼 수 없어요.'
        : '환율이 없는 통화로 산 물건이 있어 일반 물품 합계를 낼 수 없어요.';
    return Column(
      key: const ValueKey('duty-free-end-general-missing'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (loading) ...[
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(child: Text(reason, style: sub)),
            if (failed)
              TextButton(
                key: const ValueKey('duty-free-end-rates-retry'),
                onPressed: enabled ? onRetry : null,
                child: const Text('다시 시도'),
              ),
          ],
        ),
        CheckboxListTile(
          key: const ValueKey('duty-free-end-without-general'),
          value: chosen,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          onChanged: enabled ? (v) => onChosen(v ?? false) : null,
          title: const Text('일반 물품 합계 없이 남기기'),
          subtitle: const Text('일반 물품 합계는 계산하지 않고 저장돼요. 마친 뒤에는 다시 계산하지 않아요.'),
        ),
      ],
    );
  }
}
