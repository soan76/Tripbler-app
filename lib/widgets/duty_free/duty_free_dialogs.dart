import 'package:flutter/material.dart';

import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_rates.dart';
import '../../utils/duty_free/duty_free_format.dart';
import '../schedule/schedule_impact_dialog.dart';

/// 물건 삭제 확인: 어느 금액이 어떤 계산에서 빠지는지와 되돌릴 수 없음을 알린다.
Future<bool> confirmDutyFreeDelete(
  BuildContext context,
  DutyFreeItem item,
  DutyFreeRates? rates,
) {
  final usd = rates?.toUsd(item.amount, item.currency);
  final money =
      DutyFreeFormat.money(item.amount, item.currency) +
      (usd == null ? '' : ' (≈ ${DutyFreeFormat.usd(usd)})');
  final target = item.category == DutyFreeCategory.general
      ? '일반 물품 한도'
      : '${item.category.label} 기준';
  return confirmScheduleImpact(
    context,
    title: '"${item.name}"을(를) 삭제할까요?',
    lines: [
      ScheduleImpactLine('$money이(가) $target 계산에서 빠져요.'),
      const ScheduleImpactLine('되돌릴 수 없어요.', warning: true),
    ],
    confirmLabel: '삭제',
  );
}
