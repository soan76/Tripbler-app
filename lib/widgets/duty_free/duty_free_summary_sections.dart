import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/duty_free/duty_free_calculator.dart';
import '../../models/duty_free/duty_free_codes.dart';
import '../../models/duty_free/duty_free_rates.dart';
import '../../models/duty_free/duty_free_rules.dart';
import '../../utils/duty_free/duty_free_format.dart';

/// 면세 화면 요약 칸들(docs/mockups/duty-free.md 2절 2~5번).
class DutyFreeSection extends StatelessWidget {
  const DutyFreeSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final String? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = theme.textTheme.labelLarge?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.surfaceContainerHighest),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: label),
                ),
              ),
              if (trailing != null) Text(trailing!, style: label),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// 일반 물품 한도: 남은 한도·초과 금액, 판정 불가면 그 이유, 현지 통화 환산, 진행 막대.
class GeneralLimitSection extends StatelessWidget {
  const GeneralLimitSection({
    super.key,
    required this.summary,
    required this.rates,
    required this.localCurrency,
    this.ratesLoading = false,
  });

  final GeneralLimitSummary summary;

  /// 환율을 처음 받는 중인지(저장값도 없음). 이때 판정하지 못한 금액 한도는 "판정할 수
  /// 없어요" 대신 불러오는 중으로 보인다.
  final bool ratesLoading;

  /// 현지 통화 환산에 쓴다. 없으면 환산을 보이지 않는다.
  final DutyFreeRates? rates;

  /// 남은 한도를 바꿔 보일 통화(여행의 기본 나라 통화).
  final String localCurrency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final over = summary.over;
    final unknown = summary.unknown;
    final loading = unknown && ratesLoading;
    final barColor = over
        ? colorScheme.error
        : unknown
        ? colorScheme.outline
        : summary.near
        ? colorScheme.warning
        : colorScheme.primary;
    final sub = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );

    final local = rates?.fromUsd(summary.remainingUsd, localCurrency);
    // 합계에서 빠진 물건: 환율이 없거나, 한도에 넣는지 모르는 출국 면세점 물건.
    final missing = [
      if (summary.unconvertible > 0) '환율이 없는 물건 ${summary.unconvertible}개',
      if (summary.domesticUnknown > 0)
        '한도에 넣는지 모르는 출국 면세점 물건 ${summary.domesticUnknown}개',
    ].join(', ');
    // 환율을 받는 중이면 모든 물건이 아직 환산 전이라 "환율이 없는 물건"은 환율을 받은 뒤에야
    // 알 수 있다. 환율과 상관없는 출국 면세점 사유는 함께 보인다.
    final subText = loading
        ? [
            '환율을 받으면 금액 한도를 판정해요',
            if (summary.domesticUnknown > 0)
              '한도에 넣는지 모르는 출국 면세점 물건 ${summary.domesticUnknown}개도 판정에서 빠져요',
          ].join('\n')
        : over
        ? '초과한 금액에 세금이 붙을 수 있어요'
        : unknown
        ? '$missing가 있어 한도 이내인지 알 수 없어요'
        : [
            if (local != null && localCurrency != 'USD')
              '현지 통화로 약 ${DutyFreeFormat.symbol(localCurrency)}${DutyFreeFormat.number(local.roundToDouble())}',
            if (summary.near) '한도의 90%를 넘었어요',
          ].join(' · ');

    return DutyFreeSection(
      title: '일반 물품 한도',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            over
                ? '한도 초과 ${DutyFreeFormat.usd(summary.overUsd)}'
                : loading
                ? '환율을 불러오는 중'
                : unknown
                ? '판정할 수 없어요'
                : '남은 한도 ${DutyFreeFormat.usd(summary.remainingUsd)}',
            key: const ValueKey('duty-free-general-headline'),
            // 판정 불가는 별도 기준의 '판정 불가' 꼬리표와 같은 주의색으로, 남은 한도(기본색)나
            // 초과(오류색)와 섞이지 않게 한다.
            style: theme.textTheme.headlineMedium?.copyWith(
              color: over
                  ? colorScheme.error
                  : unknown
                  ? colorScheme.warning
                  : colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (subText.isNotEmpty) Text(subText, style: sub),
          if (over && missing.isNotEmpty)
            Text('$missing는 빼고 계산했어요(빼도 초과)', style: sub),
          const SizedBox(height: 12),
          Semantics(
            label: '일반 물품 한도 사용률',
            value: loading
                ? '환율을 불러오는 중'
                : unknown
                ? '판정할 수 없음'
                : '${(summary.ratio * 100).clamp(0, 100).round()}%',
            // 물건을 넣고 빼면 막대가 새 값까지 짧게 움직여 무엇이 바뀌었는지 보인다.
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: summary.ratio.clamp(0, 1).toDouble()),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 250),
              curve: Curves.easeInOut,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
                color: barColor,
                backgroundColor: colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
          const SizedBox(height: 6),
          // 큰 금액·큰 글자에서는 줄을 바꿔 두 값이 겹치거나 넘치지 않게 한다.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text(
                '${unknown ? '계산한 것만 ' : '지금까지 '}${DutyFreeFormat.usd(summary.spentUsd)}',
                style: sub,
              ),
              Text('한도 ${DutyFreeFormat.usd(summary.limitUsd)}', style: sub),
            ],
          ),
        ],
      ),
    );
  }
}

/// 나이 기준 때문에 판정하지 못한 이유. 판정했으면 null.
String? dutyFreeAgeNote(AgeEligibility age) => switch (age) {
  AgeEligibility.needsBirthYear => '출생 연도를 넣으면 판정해요',
  AgeEligibility.needsReturnDate => '귀국일을 정하면 판정해요(나이 기준은 입국한 해로 정해요)',
  AgeEligibility.unsupportedBasis => '앱이 아직 계산하지 못하는 나이 기준이에요',
  AgeEligibility.eligible || AgeEligibility.ineligible => null,
};

/// 별도 기준(주류·담배·향수): 줄마다 없음 / 이내 / 초과 / 판정 불가.
class SeparateLimitsSection extends StatelessWidget {
  const SeparateLimitsSection({
    super.key,
    required this.summary,
    required this.rules,
    this.ratesLoading = false,
  });

  final DutyFreeSummary summary;
  final DutyFreeRules rules;

  /// 환율을 처음 받는 중인지(주류 금액 안내 문구만 바뀐다).
  final bool ratesLoading;

  @override
  Widget build(BuildContext context) {
    final l = summary.liquor;
    final t = summary.tobacco;
    final usd = DutyFreeFormat.usd;
    final n = DutyFreeFormat.number;
    final ageNote = dutyFreeAgeNote(summary.age);
    const minor = '나이 기준(입국한 해 − 출생 연도 19 미만)으로 면세 안 됨';
    final minorBlocked = summary.age == AgeEligibility.ineligible;
    String withAge(String code, String text) => [
      if (rules.ageApplies(code) && minorBlocked) minor,
      text,
      if (rules.ageApplies(code) && ageNote != null) ageNote,
    ].join('\n');

    String domesticNote(String name, int count) =>
        '기준에 넣는지 모르는 출국 면세점 $name $count개는 뺐어요';

    final bottles = rules.liquorMaxBottles;
    final liquorText = [
      '${n(l.liters)}L / ${n(rules.liquorMaxLiters)}L · ${usd(l.usd)} / ${usd(rules.liquorMaxUsd)}'
          '${bottles == null ? '' : ' · ${l.bottles}병 / $bottles병'}',
      if (l.unconvertible > 0)
        ratesLoading
            ? '환율을 받는 중이라 주류 금액은 아직 판정하지 않았어요'
            : '환율이 없는 주류 ${l.unconvertible}개는 금액에서 뺐어요',
      if (l.unknownVolumeItems > 0)
        '병당 용량을 모르는 주류 ${l.unknownVolumeItems}개(물건을 눌러 넣어 주세요)',
      if (l.domesticUnknown > 0) domesticNote('주류', l.domesticUnknown),
    ].join('\n');

    String limitText(String type) {
      final limit = rules.tobaccoLimits[type];
      return limit == null
          ? '규칙에 없는 종류'
          : DutyFreeFormat.tobaccoAmount(limit.quantity, type, rules);
    }

    final tobaccoText = [
      if (t.amounts.isEmpty && t.unknownItems == 0)
        rules.tobaccoLimits.keys
            .take(2)
            .map(
              (type) =>
                  '${DutyFreeCodes.tobaccoLabel(type)} ${limitText(type)}',
            )
            .join(' · '),
      for (final e in t.amounts.entries)
        '${DutyFreeCodes.tobaccoLabel(e.key)} '
            '${DutyFreeFormat.tobaccoAmount(e.value, e.key, rules)} / ${limitText(e.key)}',
      if (t.mixedTypes) '두 종류 이상이면 한 종류만 면세돼요',
      if (t.unknownItems > 0)
        '종류나 갑당 양을 모르는 담배 ${t.unknownItems}개(물건을 눌러 넣어 주세요)',
      if (t.domesticUnknown > 0) domesticNote('담배', t.domesticUnknown),
    ].join('\n');

    final p = summary.perfume;
    final perfumeText = [
      '${n(p.ml)}mL / ${n(rules.perfumeMaxMl)}mL',
      if (p.unknownVolumeItems > 0)
        '개당 용량을 모르는 향수 ${p.unknownVolumeItems}개(물건을 눌러 넣어 주세요)',
      if (p.domesticUnknown > 0) domesticNote('향수', p.domesticUnknown),
    ].join('\n');

    return DutyFreeSection(
      title: '별도 기준 (일반 한도와 따로 계산)',
      child: Column(
        children: [
          _LimitRow(
            name: '주류',
            value: withAge(DutyFreeCodes.liquor, liquorText),
            status: l.status,
          ),
          _LimitRow(
            name: '담배',
            value: withAge(DutyFreeCodes.tobacco, tobaccoText),
            status: t.status,
          ),
          _LimitRow(
            name: '향수',
            value: withAge(DutyFreeCodes.perfume, perfumeText),
            status: p.status,
          ),
        ],
      ),
    );
  }
}

class _LimitRow extends StatelessWidget {
  const _LimitRow({
    required this.name,
    required this.value,
    required this.status,
  });

  final String name;
  final String value;
  final SeparateLimitStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final (String label, Color? bg, Color fg) = switch (status) {
      SeparateLimitStatus.none => ('없음', null, colorScheme.onSurfaceVariant),
      SeparateLimitStatus.within => (
        '이내',
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
      ),
      SeparateLimitStatus.over => (
        '초과',
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
      SeparateLimitStatus.unknown => (
        '판정 불가',
        colorScheme.warningContainer,
        colorScheme.onWarningContainer,
      ),
    };
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 44,
              child: Text(name, style: theme.textTheme.titleSmall),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                label,
                style:
                    (status == SeparateLimitStatus.over
                            ? theme.textTheme.labelLarge
                            : theme.textTheme.labelMedium)
                        ?.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 기준 정보 한 줄: 법령 확인일·규칙 판, 환율 참고 안내와 환율 시각, 관세청 링크.
class DutyFreeRulesInfoRow extends StatelessWidget {
  const DutyFreeRulesInfoRow({
    super.key,
    required this.rules,
    required this.rates,
    required this.now,
    required this.onOpenCustoms,
  });

  final DutyFreeRules rules;
  final DutyFreeRates? rates;
  final DateTime now;
  final VoidCallback onOpenCustoms;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rates = this.rates;
    final ratesText = rates == null
        ? '환율 없음'
        : '환율 ${now.difference(rates.fetchedAt).inMinutes < 1 ? '방금' : DutyFreeFormat.dateTime(rates.fetchedAt)} 기준(참고용, 세관 환율과 다를 수 있음)';
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.surfaceContainerHighest),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 4, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${rules.countryName} 기준 · 법령 확인 ${DutyFreeFormat.isoDay(rules.checkedDate)} · $ratesText',
              key: const ValueKey('duty-free-rules-info'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(onPressed: onOpenCustoms, child: const Text('관세청')),
        ],
      ),
    );
  }
}
