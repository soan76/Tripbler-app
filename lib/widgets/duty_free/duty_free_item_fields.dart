import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/duty_free/duty_free_codes.dart';
import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_rules.dart';
import '../schedule/schedule_sheet_parts.dart';
import 'duty_free_list_parts.dart';

/// 물건 카드의 하나 고르기 칸(분류·산 나라·구매처)과 아래 안내 글자.
class DutyFreeSegmentField<T extends Object> extends StatelessWidget {
  const DutyFreeSegmentField({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.hint,
  });

  final List<(T, String)> segments;

  /// 고른 값. 없으면 아무것도 고르지 않은 모양이다.
  final T? selected;
  final ValueChanged<T> onSelected;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = this.selected;
    final hint = this.hint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<T>(
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          style: dutyFreeSegmentStyle(context),
          segments: [
            for (final (value, label) in segments)
              ButtonSegment(
                value: value,
                label: Text(label, textAlign: TextAlign.center),
              ),
          ],
          selected: {?selected},
          onSelectionChanged: (s) {
            if (s.isNotEmpty) onSelected(s.first);
          },
        ),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(
            hint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// 분류에 따라 담배 종류(필수) 또는 세율 품목 줄. 주류·향수는 null.
///
/// 목록은 규칙에 있는 코드, 규칙이 없으면 앱이 아는 코드다.
Widget? dutyFreeCodeRow({
  required DutyFreeCategory category,
  required DutyFreeRules? rules,
  required String? tobaccoType,
  required bool tobaccoTypeError,
  required ValueChanged<String?> onTobaccoType,
  required String? taxCategory,
  required bool allowNoTaxCategory,
  required ValueChanged<String?> onTaxCategory,
}) {
  switch (category) {
    case DutyFreeCategory.tobacco:
      return ScheduleSheetRow(
        icon: Icons.smoking_rooms_outlined,
        label: '담배 종류',
        child: DutyFreeCodeField(
          key: const ValueKey('duty-free-tobacco-type'),
          label: '담배 종류, 필수',
          value: tobaccoType,
          options: rules?.tobaccoTypes ?? DutyFreeCodes.knownTobaccoTypes,
          labelOf: DutyFreeCodes.tobaccoLabel,
          errorText: tobaccoTypeError ? '담배 종류를 골라 주세요' : null,
          helperText: '종류마다 면세 기준과 단위가 달라요. 두 종류 이상이면 한 종류만 면세돼요.',
          onChanged: onTobaccoType,
        ),
      );
    case DutyFreeCategory.general:
      return ScheduleSheetRow(
        icon: Icons.percent,
        label: '세율 품목',
        child: DutyFreeCodeField(
          key: const ValueKey('duty-free-tax-category'),
          label: '세율 품목',
          value: taxCategory,
          options: rules?.taxCategories ?? DutyFreeCodes.knownTaxCategories,
          labelOf: DutyFreeCodes.taxLabel,
          noneLabel: allowNoTaxCategory ? '고르지 않음' : null,
          helperText: '예상 세금 계산에만 써요. 고르지 않으면 세금을 계산하지 않아요.',
          onChanged: onTaxCategory,
        ),
      );
    case DutyFreeCategory.liquor || DutyFreeCategory.perfume:
      return null;
  }
}

/// 물건 카드의 수량·개당 양 칸 글자(설계 11-4).
typedef DutyFreeQuantityWords = ({
  String count,
  String countUnit,
  String volume,
  String volumeUnit,
});

/// [category](담배면 [tobaccoType]과 그 단위 코드 [tobaccoUnit])에 맞는 칸 글자.
DutyFreeQuantityWords dutyFreeQuantityWords(
  DutyFreeCategory category, {
  String? tobaccoType,
  String? tobaccoUnit,
}) {
  switch (category) {
    case DutyFreeCategory.liquor:
      return (
        count: '병 수',
        countUnit: '병',
        volume: '병당 용량(L)',
        volumeUnit: 'L',
      );
    case DutyFreeCategory.perfume:
      return (
        count: '개수',
        countUnit: '개',
        volume: '개당 용량(mL)',
        volumeUnit: 'mL',
      );
    case DutyFreeCategory.general:
      return (count: '수량', countUnit: '개', volume: '', volumeUnit: '');
    case DutyFreeCategory.tobacco:
      if (tobaccoType == null) {
        return (
          count: '수량',
          countUnit: '개',
          volume: '종류를 먼저 고르세요',
          volumeUnit: '',
        );
      }
      final w = DutyFreeCodes.tobaccoWords(tobaccoType, tobaccoUnit);
      return (
        count: w.count,
        countUnit: w.countUnit,
        volume: w.perUnit,
        volumeUnit: DutyFreeCodes.unitLabel(tobaccoUnit) ?? '',
      );
  }
}

/// 서버 코드 하나를 고르는 칸(담배 종류·세율 품목). [value]가 [options]에 없으면(예전 기록의
/// 모르는 코드) 그 코드도 목록에 넣어 잃지 않게 한다. [allowNone]이면 "고르지 않음"을 둔다.
class DutyFreeCodeField extends StatelessWidget {
  const DutyFreeCodeField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
    this.noneLabel,
    this.errorText,
    this.helperText,
  });

  final String label;
  final String? value;
  final List<String> options;
  final String Function(String code) labelOf;
  final ValueChanged<String?> onChanged;

  /// null을 고를 수 있게 할 때의 글자. null이면 고르지 않음을 두지 않는다.
  final String? noneLabel;
  final String? errorText;
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    final codes = [
      ...options,
      if (value != null && !options.contains(value)) value,
    ];
    return ScheduleFieldLabel(
      label: label,
      child: DropdownButtonFormField<String?>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          errorText: errorText,
          helperText: helperText,
          helperMaxLines: 3,
          errorMaxLines: 2,
        ),
        hint: Text(noneLabel ?? '골라 주세요'),
        items: [
          if (noneLabel != null)
            DropdownMenuItem<String?>(value: null, child: Text(noneLabel!)),
          for (final c in codes)
            DropdownMenuItem<String?>(
              value: c,
              child: Text(labelOf(c), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

/// 물건 카드의 수량 칸과, 일반 물품이 아니면 개당 양 칸. 값과 오류는 카드가 가진다.
class DutyFreeQuantityFields extends StatelessWidget {
  const DutyFreeQuantityFields({
    super.key,
    required this.category,
    required this.words,
    required this.quantity,
    required this.volume,
    required this.quantityError,
    required this.volumeError,
    required this.onQuantityChanged,
    required this.onVolumeChanged,
  });

  final DutyFreeCategory category;
  final DutyFreeQuantityWords words;
  final TextEditingController quantity;
  final TextEditingController volume;
  final bool quantityError;
  final bool volumeError;
  final VoidCallback onQuantityChanged;
  final VoidCallback onVolumeChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ScheduleFieldLabel(
            label: words.count,
            child: TextField(
              key: const ValueKey('duty-free-quantity'),
              controller: quantity,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                suffixText: words.countUnit,
                errorText: quantityError ? '수량을 1 이상의 정수로 입력해 주세요' : null,
                errorMaxLines: 2,
              ),
              onChanged: (_) => onQuantityChanged(),
            ),
          ),
        ),
        if (category.hasVolume) ...[
          const SizedBox(width: 12),
          Expanded(
            child: ScheduleFieldLabel(
              label: words.volume,
              child: TextField(
                key: const ValueKey('duty-free-volume'),
                controller: volume,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  // 단위를 아직 모르면(담배 종류를 고르기 전 등) 칸 안에 무엇을 할지 보인다.
                  hintText: words.volumeUnit.isEmpty ? words.volume : null,
                  hintMaxLines: 2,
                  suffixText: words.volumeUnit.isEmpty
                      ? null
                      : '${words.volumeUnit} / ${words.countUnit}',
                  errorText: volumeError ? '0보다 큰 숫자로 입력해 주세요' : null,
                  errorMaxLines: 2,
                ),
                onChanged: (_) => onVolumeChanged(),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 물건 카드의 금액 칸, 통화 고르기, 달러 환산 안내.
class DutyFreeAmountField extends StatelessWidget {
  const DutyFreeAmountField({
    super.key,
    required this.amount,
    required this.amountError,
    required this.currency,
    required this.usdHint,
    required this.onAmountChanged,
    required this.onCurrencyChanged,
  });

  final TextEditingController amount;
  final bool amountError;
  final String currency;

  /// 금액 아래 보일 달러 환산 글자.
  final String usdHint;
  final VoidCallback onAmountChanged;
  final ValueChanged<String> onCurrencyChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ScheduleFieldLabel(
                label: '금액(합계)',
                child: TextField(
                  key: const ValueKey('duty-free-amount'),
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    hintText: '0',
                    errorText: amountError ? '금액을 0보다 큰 숫자로 입력해 주세요' : null,
                    errorMaxLines: 2,
                  ),
                  onChanged: (_) => onAmountChanged(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            DropdownButton<String>(
              key: const ValueKey('duty-free-currency'),
              value: currency,
              items: [
                for (final c in DutyFreeItem.currencies)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (c) {
                if (c != null) onCurrencyChanged(c);
              },
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          usdHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
