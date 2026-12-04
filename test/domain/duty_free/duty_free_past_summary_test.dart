import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/duty_free/duty_free_past_summary.dart';
import 'package:tripbler/models/duty_free/duty_free_codes.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_travel.dart';
import 'package:tripbler/utils/duty_free/duty_free_format.dart';

import '../../helpers/duty_free_rules_fixture.dart';
import '../../helpers/memory_duty_free_storage.dart';

final _travel = DutyFreeTravel(
  countries: const ['JP'],
  startedAt: DateTime(2026, 11, 22),
);

final _items = [
  dutyFreeItem('g', amount: 100),
  dutyFreeItem(
    'l',
    category: DutyFreeCategory.liquor,
    quantity: 2,
    volume: 0.7,
  ),
  dutyFreeItem(
    't',
    category: DutyFreeCategory.tobacco,
    quantity: 2,
    volume: 20,
    tobaccoType: DutyFreeCodes.cigarette,
  ),
  dutyFreeItem(
    'n',
    category: DutyFreeCategory.tobacco,
    volume: 10,
    tobaccoType: 'NEW_TOBACCO',
  ),
  dutyFreeItem('old', category: DutyFreeCategory.tobacco),
  dutyFreeItem(
    'p',
    category: DutyFreeCategory.perfume,
    quantity: 2,
    volume: 30,
  ),
];

PastDutyFreeTrip _summarize({String? rulesVersion, bool rates = true}) =>
    summarizePastTrip(
      id: 'x',
      trip: DutyFreeTrip(travel: _travel, items: _items),
      travel: _travel,
      rulesVersion: rulesVersion,
      rates: rates ? sampleRates() : null,
      now: DateTime(2026, 11, 28, 14),
    );

void main() {
  test('규칙 없이도 담배 종류별 양·모르는 담배 수·주류·향수를 직접 모은다', () {
    final past = _summarize();
    expect(past.itemCount, 6);
    expect(past.liquorBottles, 2);
    expect(past.liquorLiters, closeTo(1.4, 1e-9));
    expect(past.tobacco, {DutyFreeCodes.cigarette: 40, 'NEW_TOBACCO': 10});
    expect(past.tobaccoUnknownItems, 1);
    expect(past.perfumeMl, 60);
    expect(past.generalUsd, 100);
    expect(past.rulesVersion, isNull);
    expect(past.summaryVersion, PastDutyFreeTrip.currentSummaryVersion);
    expect(past.legacy, isFalse);
    expect(past.to, DateTime(2026, 11, 28));
  });

  test('환율이 없으면 일반 물품 합계를 남기지 않고 "합계 미계산"으로 보인다', () {
    final past = _summarize(rates: false);
    expect(past.generalUsd, isNull);
    final text = DutyFreeFormat.pastTrip(past);
    expect(text, contains('일반 물품 합계 미계산'));
    expect(text, contains('궐련 40개비'));
    expect(text, contains('종류 모르는 담배 1개'));
    expect(text, isNot(contains('예전 예시 환율')));
  });

  test('새 요약은 판을 저장·읽기하고, 판이 없는 예전 요약만 예전 예시 환율로 보인다', () {
    final past = _summarize(rulesVersion: 'KR-2026-12-04');
    final read = PastDutyFreeTrip.fromJson(past.toJson())!;
    expect(read.summaryVersion, PastDutyFreeTrip.currentSummaryVersion);
    expect(read.rulesVersion, 'KR-2026-12-04');
    expect(read.tobacco, past.tobacco);
    expect(DutyFreeFormat.pastTrip(read), isNot(contains('예전 예시 환율')));

    // 규칙 없이 마친 새 요약도 예전 요약으로 보지 않는다.
    final noRules = PastDutyFreeTrip.fromJson(_summarize().toJson())!;
    expect(noRules.rulesVersion, isNull);
    expect(noRules.legacy, isFalse);

    final legacyJson = {
      'id': 'old',
      'countries': ['JP'],
      'from': '2026-10-01T00:00:00.000',
      'to': '2026-10-05T00:00:00.000',
      'itemCount': 3,
      'generalUsd': 310,
      'tobaccoPacks': 2,
    };
    final legacy = PastDutyFreeTrip.fromJson(legacyJson)!;
    expect(legacy.summaryVersion, isNull);
    expect(legacy.legacy, isTrue);
    expect(legacy.toJson().containsKey('summaryVersion'), isFalse);
    expect(DutyFreeFormat.pastTrip(legacy), contains('\$310(예전 예시 환율)'));

    final legacyNoUsd = PastDutyFreeTrip.fromJson(
      {...legacyJson}..remove('generalUsd'),
    )!;
    expect(DutyFreeFormat.pastTrip(legacyNoUsd), isNot(contains('미계산')));

    // 잘못된 판 값은 없는 것으로 읽는다.
    expect(
      PastDutyFreeTrip.fromJson({
        ...legacyJson,
        'summaryVersion': 'x',
      })!.summaryVersion,
      isNull,
    );
  });

  test('용량 모르는 주류·향수 수를 남기고, 용량 0 향수만 있어도 향수 칸이 남는다', () {
    final items = [
      dutyFreeItem('l1', category: DutyFreeCategory.liquor, volume: 0.7),
      dutyFreeItem('l0', category: DutyFreeCategory.liquor),
      dutyFreeItem('p0', category: DutyFreeCategory.perfume, quantity: 2),
    ];
    final past = summarizePastTrip(
      id: 'x',
      trip: DutyFreeTrip(travel: _travel, items: items),
      travel: _travel,
      rulesVersion: null,
      rates: sampleRates(),
      now: DateTime(2026, 11, 28, 14),
    );
    expect(past.liquorLiters, closeTo(0.7, 1e-9));
    expect(past.liquorUnknownVolumeItems, 1);
    expect(past.perfumeMl, 0);
    expect(past.perfumeUnknownVolumeItems, 1);

    final text = DutyFreeFormat.pastTrip(past);
    expect(text, contains('용량 모르는 주류 1개'));
    expect(text, contains('용량 모르는 향수 1개'));

    final read = PastDutyFreeTrip.fromJson(past.toJson())!;
    expect(read.liquorUnknownVolumeItems, 1);
    expect(read.perfumeUnknownVolumeItems, 1);
  });

  test('용량 미확인 수가 없는 예전 요약은 0으로 읽고 JSON에 새 키를 더하지 않는다', () {
    final json = {
      'id': 'old',
      'countries': ['JP'],
      'from': '2026-11-01T00:00:00.000',
      'to': '2026-11-03T00:00:00.000',
      'itemCount': 2,
      'liquorBottles': 1,
      'perfumeMl': 50,
    };
    final read = PastDutyFreeTrip.fromJson(json)!;
    expect(read.liquorUnknownVolumeItems, 0);
    expect(read.perfumeUnknownVolumeItems, 0);
    expect(read.toJson().containsKey('liquorUnknownVolumeItems'), isFalse);
    expect(read.toJson().containsKey('perfumeUnknownVolumeItems'), isFalse);
  });
}
