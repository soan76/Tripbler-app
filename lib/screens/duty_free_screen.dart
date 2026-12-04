import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/duty_free/duty_free_item.dart';
import '../models/duty_free/duty_free_rates.dart';
import '../models/duty_free/duty_free_rules.dart';
import '../providers/duty_free/duty_free_provider.dart';
import '../utils/duty_free/duty_free_format.dart';
import '../widgets/duty_free/duty_free_declare_notice.dart';
import '../widgets/duty_free/duty_free_end_sheet.dart';
import '../widgets/duty_free/duty_free_item_sheet.dart';
import '../widgets/duty_free/duty_free_list_parts.dart';
import '../widgets/duty_free/duty_free_summary_sections.dart';
import '../widgets/duty_free/duty_free_travel_parts.dart';
import '../widgets/duty_free/duty_free_travel_sheet.dart';
import '../widgets/navigation/bottom_menu_capture_marks.dart';
import 'duty_free_past_trips_screen.dart';
import 'receipt_review_screen.dart';

/// 면세 탭(docs/mockups/duty-free.md): 여행이 없으면 여행 없음 화면, 있으면 여행 마침 알림·기준 줄,
/// 일반 한도·별도 기준 요약, 신고 안내, 산 물건 목록(여행 마치기),
/// 직접 입력·영수증 찍기.
///
/// 면세 기준은 서버 규칙([dutyFreeRulesProvider]), 환율은 따로 받은 USD 기준 환율
/// ([dutyFreeRatesProvider])이고, 저장·계산은 [dutyFreeProvider]·[dutyFreeSummaryProvider]가
/// 맡는다. 이 화면은 표시와 입력만 한다. 판정 불가는 "이내"나 "신고 불필요"로 보이지 않는다.
class DutyFreeScreen extends ConsumerStatefulWidget {
  const DutyFreeScreen({super.key});

  static const String emptyMessage = '산 물건을 추가해 보세요';
  static const String loadFailedMessage = '면세 기록을 불러오지 못했어요';
  static const String rulesFailedMessage =
      '면세 기준을 불러오지 못했어요. 저장된 기준도 없어 한도를 계산할 수 없어요.';
  static const String ratesFailedMessage =
      '환율을 불러오지 못했어요. 금액 기준(일반 물품 한도·주류 금액)과 세금은 판정하지 않아요.';
  static const String unknownMessage = '판정할 수 없는 항목이 있어요. 신고가 필요한지 확인해 주세요.';

  /// 아래 가운데 하단 메뉴가 버튼을 가리지 않게 두는 여백.
  ///
  /// 점(지름 48)을 누르면 4초 동안 현재 화면 버튼(지름 74, 아래에서 12)으로 커진다. 그때도 하단 버튼
  /// 줄과 겹치지 않도록 커진 원의 위 끝 + 8을 비운다(번역 화면과 같은 값).
  static const double bottomMenuClearance = BottomMenuMetrics.contentClearance;

  @override
  ConsumerState<DutyFreeScreen> createState() => _DutyFreeScreenState();
}

class _DutyFreeScreenState extends ConsumerState<DutyFreeScreen> {
  /// 카드·촬영이 열려 있는지(두 번 눌러 겹쳐 열리지 않게).
  bool _busy = false;

  /// 다음 자정에 다시 그린다(날짜가 바뀌면 여행 마침 알림·기준 안내가 달라진다).
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    _scheduleMidnight();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    super.dispose();
  }

  /// [dutyFreeClockProvider] 기준 다음 자정(1초 여유)에 다시 그리고 그다음 자정을 예약한다.
  void _scheduleMidnight() {
    final now = ref.read(dutyFreeClockProvider)();
    final next = DateTime(now.year, now.month, now.day + 1);
    final wait = next.difference(now) + const Duration(seconds: 1);
    _midnight = Timer(wait.isNegative ? const Duration(minutes: 1) : wait, () {
      if (!mounted) return;
      setState(() {});
      _scheduleMidnight();
    });
  }

  void _toast(String? message) {
    if (message == null || !mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _guard(Future<void> Function() action) async {
    if (_busy || !ref.read(dutyFreeProvider).isReady) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  DutyFreeRules? get _rules => ref.read(dutyFreeRulesProvider).value;
  DutyFreeRates? get _rates => ref.read(dutyFreeRatesProvider).value;

  Future<void> _add() => _guard(() async {
    _toast(await DutyFreeItemSheet.open(context, rules: _rules, rates: _rates));
  });

  Future<void> _edit(DutyFreeItem item) => _guard(() async {
    _toast(
      await DutyFreeItemSheet.open(
        context,
        initial: item,
        rules: _rules,
        rates: _rates,
      ),
    );
  });

  /// 여행 시작·`변경`: 여행 정보 카드.
  Future<void> _editTravel() => _guard(() async {
    _toast(await DutyFreeTravelSheet.open(context));
  });

  Future<void> _endTravel() => _guard(() async {
    _toast(await DutyFreeEndSheet.open(context));
  });

  /// "아직 여행 중": 다음 날 다시 묻는다.
  Future<void> _snoozeEnd() => _guard(() async {
    try {
      await ref.read(dutyFreeProvider.notifier).snoozeEndPrompt();
      _toast('내일 다시 물어볼게요');
    } catch (_) {
      _toast('저장하지 못했어요');
    }
  });

  Future<void> _openPast() =>
      _guard(() => DutyFreePastTripsScreen.open(context));

  /// 영수증을 찍어 검토 화면을 연다. 검토 화면에서 `다시 찍기`를 누르면 촬영부터 다시 하고,
  /// 촬영을 취소하면 이 화면으로 돌아온다.
  Future<void> _scanReceipt() => _guard(() async {
    while (mounted) {
      final String? path;
      try {
        path = await ref.read(receiptPhotoPickerProvider)();
      } catch (_) {
        _toast('카메라를 열지 못했어요');
        return;
      }
      if (path == null || !mounted) return;
      final result = await ReceiptReviewScreen.scanAndOpen(context, path);
      if (result != ReceiptReviewScreen.retakeResult) {
        _toast(result);
        return;
      }
    }
  });

  Future<void> _openCustoms() async {
    var opened = false;
    try {
      opened = await ref.read(customsGuideLauncherProvider)();
    } catch (_) {}
    if (!opened) _toast('관세청 안내를 열지 못했어요');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dutyFreeProvider);
    switch (state.status) {
      case DutyFreeLoadStatus.loading:
        return const Center(child: CircularProgressIndicator());
      case DutyFreeLoadStatus.failed:
        // 일정 탭의 불러오기 실패 화면과 같은 모양(가운데 문구 + 다시 시도).
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              24,
              24,
              24,
              DutyFreeScreen.bottomMenuClearance,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  DutyFreeScreen.loadFailedMessage,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: ref.read(dutyFreeProvider.notifier).retry,
                  child: const Text('다시 시도'),
                ),
              ],
            ),
          ),
        );
      case DutyFreeLoadStatus.ready:
        return _ready(context, state);
    }
  }

  Widget _ready(BuildContext context, DutyFreeState state) {
    final travel = state.travel;
    if (travel == null) {
      return DutyFreeNoTripView(
        pastCount: state.trip.pastTrips.length,
        onStart: _editTravel,
        onOpenPast: _openPast,
        bottomClearance: DutyFreeScreen.bottomMenuClearance,
      );
    }
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final rulesAsync = ref.watch(dutyFreeRulesProvider);
    final rules = rulesAsync.value;
    final ratesAsync = ref.watch(dutyFreeRatesProvider);
    final rates = ratesAsync.value;
    // 저장값 없이 환율을 처음 받는 중: 수량·용량 판정은 먼저 보이고 금액은 받는 중으로 보인다.
    final ratesLoading = ratesAsync.isLoading && rates == null;
    final summary = ref.watch(dutyFreeSummaryProvider);
    final now = ref.read(dutyFreeClockProvider)();
    final items = [...state.items]
      ..sort((a, b) => b.purchasedAt.compareTo(a.purchasedAt));
    final returnDate = travel.returnDate;

    final children = <Widget>[
      if (returnDate != null && travel.isEndDue(now))
        DutyFreeEndPrompt(
          returnDate: returnDate,
          onEnd: _endTravel,
          onLater: _snoozeEnd,
        ),
      DutyFreeBasisRow(
        travelName: travel.name,
        returnDate: returnDate,
        returnFromSchedule: travel.returnFromSchedule,
        country: rules?.countryName ?? '한국',
        birthYear: state.birthYear,
        onChange: _editTravel,
      ),
      if (rulesAsync.isLoading && rules == null)
        const LinearProgressIndicator()
      else if (rules == null)
        DutyFreeNotice(
          error: true,
          text: DutyFreeScreen.rulesFailedMessage,
          action: '다시 시도',
          onAction: () => ref.invalidate(dutyFreeRulesProvider),
        )
      else if (summary == null)
        const LinearProgressIndicator()
      else ...[
        if (rules.stale)
          DutyFreeNotice(
            text:
                '저장된 면세 기준으로 계산했어요 · ${DutyFreeFormat.dateTime(rules.receivedAt)}에 받은 기준. 앱을 다시 켜면 새로 받아요.',
          ),
        if (ratesLoading)
          const LinearProgressIndicator(
            key: ValueKey('duty-free-rates-loading'),
          )
        else if (rates == null)
          DutyFreeNotice(
            error: true,
            text: DutyFreeScreen.ratesFailedMessage,
            action: '다시 시도',
            onAction: () => ref.invalidate(dutyFreeRatesProvider),
          )
        else if (rates.stale)
          DutyFreeNotice(
            text:
                '저장된 환율로 계산했어요 · ${DutyFreeFormat.dateTime(rates.fetchedAt)} 기준. 앱을 다시 켜면 새로 받아요.',
          ),
        GeneralLimitSection(
          summary: summary.general,
          rates: rates,
          localCurrency: travel.primary.currency,
          ratesLoading: ratesLoading,
        ),
        SeparateLimitsSection(
          summary: summary,
          rules: rules,
          ratesLoading: ratesLoading,
        ),
        DutyFreeRulesInfoRow(
          rules: rules,
          rates: rates,
          now: now,
          onOpenCustoms: _openCustoms,
        ),
        if (summary.anyOver)
          DeclareNotice(summary: summary, onOpenCustoms: _openCustoms)
        else if (summary.anyUnknown)
          DutyFreeNotice(
            key: const ValueKey('duty-free-unknown-notice'),
            text: DutyFreeScreen.unknownMessage,
            details: '판정하지 못한 항목: ${summary.unknownReasons.join(' · ')}',
          ),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '산 물건 ${items.length}개',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('duty-free-end-trip'),
              onPressed: _endTravel,
              child: const Text('여행 마치기'),
            ),
          ],
        ),
      ),
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
          child: Column(
            children: [
              Text(
                DutyFreeScreen.emptyMessage,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '출국 면세점·기내에서 산 것도 넣어 주세요.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      for (final item in items)
        DutyFreeItemRow(
          item: item,
          rules: rules,
          rates: rates,
          onTap: () => _edit(item),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('duty-free-list'),
            padding: const EdgeInsets.only(bottom: 16),
            children: children,
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              16,
              12,
              16,
              DutyFreeScreen.bottomMenuClearance,
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('duty-free-add'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: _add,
                    child: const Text('직접 입력'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('duty-free-scan'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: _scanReceipt,
                    child: const Text('영수증 찍기'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
