import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/duty_free/duty_free_codes.dart';
import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_rates.dart';
import '../../models/duty_free/duty_free_rules.dart';
import '../../utils/duty_free/duty_free_format.dart';

/// 면세 화면의 줄들: 기준 줄, 안내 띠, 산 물건 한 줄(docs/mockups/duty-free.md 2절 1·6번).

/// 면세 화면의 SegmentedButton(분류·구매처·나이·영수증 넣는 방식) 모양.
///
/// 앱 규칙대로 모서리 4를 쓰고(Material 3 기본은 알약 모양), 누르는 높이를 48로 맞춘다.
/// 폭 320 화면에서 칸이 좁아도 글자가 들어가도록 좌우 여백을 줄이고, 넘치면 두 줄로 감싼다.
ButtonStyle dutyFreeSegmentStyle(BuildContext context) {
  final theme = Theme.of(context);
  return SegmentedButton.styleFrom(
    minimumSize: const Size(0, 48),
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    textStyle: theme.textTheme.labelLarge,
    selectedBackgroundColor: theme.colorScheme.primaryContainer,
    selectedForegroundColor: theme.colorScheme.onPrimaryContainer,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppTheme.cornerRadius)),
    ),
  );
}

/// 기준 줄: "일본 여행 · 11/30 귀국(일정) · 대한민국 입국 기준 · 2001년생"과 변경
/// (docs/mockups/duty-free.md 3절 1번). `변경`은 여행 정보 카드를 연다.
class DutyFreeBasisRow extends StatelessWidget {
  const DutyFreeBasisRow({
    super.key,
    required this.travelName,
    required this.returnDate,
    required this.returnFromSchedule,
    required this.country,
    required this.birthYear,
    required this.onChange,
  });

  final String travelName;

  /// 귀국일. 정하지 않았으면 null("귀국일 없음").
  final DateTime? returnDate;

  /// 귀국일을 일정에서 가져오는지("(일정)"을 붙인다).
  final bool returnFromSchedule;

  /// 입국 국가.
  final String country;

  /// 출생 연도. 없으면 "출생 연도 확인 필요"로 보인다.
  final int? birthYear;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final returnDate = this.returnDate;
    final returnText = returnDate == null
        ? '귀국일 없음'
        : '${DutyFreeFormat.monthDay(returnDate)} 귀국'
              '${returnFromSchedule ? '(일정)' : ''}';
    // 판정에 필요한데 빠진 값(귀국일·출생 연도)은 주의색으로 보여 `변경`에서 채울 곳을 알린다.
    final missing = TextStyle(color: colorScheme.warning);
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colorScheme.surfaceContainerHighest),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 4, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$travelName 여행',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const TextSpan(text: ' · '),
                  TextSpan(
                    text: returnText,
                    style: returnDate == null ? missing : null,
                  ),
                  TextSpan(text: ' · $country 입국 기준 · '),
                  TextSpan(
                    text: birthYear == null ? '출생 연도 확인 필요' : '$birthYear년생',
                    style: birthYear == null ? missing : null,
                  ),
                ],
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('duty-free-basis-change'),
            onPressed: onChange,
            child: const Text('변경'),
          ),
        ],
      ),
    );
  }
}

/// 경고(환율 오래됨·판정 불가)·오류(계산 불가) 띠.
class DutyFreeNotice extends StatelessWidget {
  const DutyFreeNotice({
    super.key,
    required this.text,
    this.error = false,
    this.details,
    this.action,
    this.onAction,
  });

  final String text;
  final bool error;

  /// [text] 아래 한 줄씩 보일 보충 글자(예: 판정하지 못한 항목). 본문보다 한 단계 작게 보인다.
  final String? details;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bg = error
        ? colorScheme.errorContainer
        : colorScheme.warningContainer;
    final fg = error
        ? colorScheme.onErrorContainer
        : colorScheme.onWarningContainer;
    final action = this.action;
    final details = this.details;
    // 글자를 키워도 버튼이 글자를 밀어내지 않게, 버튼은 글자 아래 오른쪽에 둔다.
    return Semantics(
      liveRegion: true,
      child: Container(
        color: bg,
        padding: EdgeInsets.fromLTRB(20, 12, action == null ? 20 : 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.only(right: action == null ? 0 : 12),
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(color: fg),
              ),
            ),
            if (details != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  details,
                  style: theme.textTheme.bodySmall?.copyWith(color: fg),
                ),
              ),
            if (action != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: fg,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: onAction,
                  child: Text(action),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 산 물건 한 줄: 이름·분류(담배 종류)·확인 필요, 구매처·날짜·수량, 현지 금액과 달러 환산.
///
/// 판정에 필요한 정보가 없는 물건(종류·개당 양을 모르는 담배, 용량을 모르는 주류·향수)은
/// "확인 필요", 세율 품목을
/// 고르지 않은 일반 물건은 "세율 품목 없음"을 붙인다.
class DutyFreeItemRow extends StatelessWidget {
  const DutyFreeItemRow({
    super.key,
    required this.item,
    required this.rules,
    required this.rates,
    required this.onTap,
  });

  final DutyFreeItem item;

  /// 담배 단위 글자에 쓴다.
  final DutyFreeRules? rules;
  final DutyFreeRates? rates;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final sub = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final usd = rates?.toUsd(item.amount, item.currency);
    final tobaccoType = item.tobaccoType;
    // 판정에 필요한 양을 모름: 개당 양이 없는 주류·향수·담배, 종류가 없는 담배.
    // 규칙에 없는 담배 종류나 단위를 모르는 종류도 계산기가 판정하지 못한다(규칙을 받은 뒤만).
    final tobaccoLimit = tobaccoType == null
        ? null
        : rules?.tobaccoLimits[tobaccoType];
    final infoMissing =
        (item.category.hasVolume && item.volume <= 0) ||
        (item.category == DutyFreeCategory.tobacco && tobaccoType == null) ||
        (rules != null &&
            tobaccoType != null &&
            (tobaccoLimit == null || !tobaccoLimit.unitKnown));

    Widget tag(String text, {bool warn = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: warn
            ? colorScheme.warningContainer
            : colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: warn
              ? colorScheme.onWarningContainer
              : colorScheme.onSurfaceVariant,
        ),
      ),
    );

    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: colorScheme.surfaceContainerHighest),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 긴 상품명·꼬리표가 여러 개면 줄을 바꾼다. 바뀐 줄의 꼬리표도 왼쪽 끝에 맞춘다.
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(item.name, style: theme.textTheme.titleMedium),
                      tag(
                        tobaccoType == null
                            ? item.category.label
                            : DutyFreeCodes.tobaccoLabel(tobaccoType),
                      ),
                      if (item.needsCheck || infoMissing)
                        tag('확인 필요', warn: true),
                      if (item.category == DutyFreeCategory.general &&
                          item.taxCategory == null)
                        tag('세율 품목 없음'),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item.place.label} · ${DutyFreeFormat.day(item.purchasedAt)}${DutyFreeFormat.quantity(item, rules: rules)}',
                    style: sub,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // 큰 금액·큰 글자에서도 상품명 자리를 남기도록 금액 칸은 화면 폭의 45%까지만 쓰고 줄바꿈한다.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.45,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    DutyFreeFormat.money(item.amount, item.currency),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    usd == null ? '환산 불가' : '≈ ${DutyFreeFormat.usd(usd)}',
                    textAlign: TextAlign.end,
                    style: sub,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
