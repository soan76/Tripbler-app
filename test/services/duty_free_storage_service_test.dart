import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/models/duty_free/duty_free_codes.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_travel.dart';
import 'package:tripbler/services/duty_free/duty_free_storage_service.dart';

DutyFreeItem _item(String id) => DutyFreeItem(
  id: id,
  category: DutyFreeCategory.liquor,
  name: '위스키',
  quantity: 2,
  volume: 0.7,
  amount: 6800,
  currency: 'JPY',
  place: PurchasePlace.inflight,
  purchasedAt: DateTime(2026, 11, 27, 9),
  needsCheck: true,
);

void main() {
  test('저장한 여행을 그대로 다시 읽는다', () async {
    SharedPreferences.setMockInitialValues({});
    final service = DutyFreeStorageService();
    expect((await service.load()).items, isEmpty);

    await service.save(
      DutyFreeTrip(birthYear: 1998, items: [_item('a')], receiptKeys: {'k'}),
    );
    final trip = await service.load();
    expect(trip.birthYear, 1998);
    expect(trip.legacyAdult, isNull);
    expect(trip.receiptKeys, {'k'});
    final item = trip.items.single;
    expect(item.id, 'a');
    expect(item.category, DutyFreeCategory.liquor);
    expect(item.quantity, 2);
    expect(item.volume, 0.7);
    expect(item.place, PurchasePlace.inflight);
    expect(item.purchasedAt, DateTime(2026, 11, 27, 9));
    expect(item.needsCheck, isTrue);
  });

  test('형식이 틀린 항목과 같은 id는 버리고 나머지는 살린다', () async {
    final good = _item('a').toJson();
    SharedPreferences.setMockInitialValues({
      DutyFreeStorageService.storageKey: jsonEncode({
        'adult': true,
        'items': [
          good,
          {...good, 'id': 'b', 'currency': 'XXX'},
          {...good, 'id': 'c', 'quantity': 0},
          good,
          'oops',
        ],
        'receiptKeys': ['k', 3],
      }),
    });
    final trip = await DutyFreeStorageService().load();
    expect(trip.items.map((i) => i.id), ['a']);
    expect(trip.receiptKeys, {'k'});
  });

  test('읽을 수 없는 저장값은 빈 여행', () {
    expect(DutyFreeStorageService.decode('{').items, isEmpty);
    final empty = DutyFreeStorageService.decode('[]');
    expect(empty.birthYear, isNull);
    expect(empty.legacyAdult, isNull);
  });

  test('저장소를 열지 못하면 예외', () async {
    final service = DutyFreeStorageService(prefs: () => throw Exception());
    expect(service.load(), throwsA(isA<DutyFreeStorageException>()));
  });

  group('저장 형식 1 → 2', () {
    final legacyTobacco = {
      'id': 't',
      'category': 'tobacco',
      'name': '담배',
      'quantity': 2,
      'volume': 0,
      'amount': 50,
      'currency': 'USD',
      'place': 'local',
      'purchasedAt': '2026-11-27T09:00:00.000',
    };
    final legacyGeneral = {
      ...legacyTobacco,
      'id': 'g',
      'category': 'general',
      'name': '가방',
    };

    for (final adult in [true, false, null]) {
      test('예전 adult=$adult는 legacyAdult로만 남고 출생 연도는 비운다', () {
        final trip = DutyFreeStorageService.decode(
          jsonEncode({
            'adult': ?adult,
            'items': [legacyTobacco, legacyGeneral],
          }),
        );
        expect(trip.birthYear, isNull);
        expect(trip.legacyAdult, adult);
        final tobacco = trip.items.firstWhere((i) => i.id == 't');
        expect(tobacco.tobaccoType, isNull, reason: '종류를 짐작하지 않는다');
        expect(tobacco.volume, 0, reason: '갑당 개비를 짐작하지 않는다');
        expect(trip.items.firstWhere((i) => i.id == 'g').taxCategory, isNull);

        final again = jsonDecode(DutyFreeStorageService.encode(trip)) as Map;
        expect(again['schema'], DutyFreeStorageService.schema);
        expect(again['adult'], adult, reason: '예전 답은 지우지 않는다');
        expect(again.containsKey('birthYear'), isFalse);
      });
    }

    test('새 코드와 모르는 코드를 그대로 저장·읽기', () {
      final trip = DutyFreeTrip(
        birthYear: 2001,
        items: [
          DutyFreeItem.fromJson({
            ...legacyTobacco,
            'volume': 20,
            'tobaccoType': DutyFreeCodes.heatedTobacco,
          })!,
          DutyFreeItem.fromJson({
            ...legacyTobacco,
            'id': 'x',
            'volume': 5,
            'tobaccoType': 'FUTURE_KIND',
          })!,
          DutyFreeItem.fromJson({...legacyGeneral, 'taxCategory': 'NEW_TAX'})!,
        ],
      );
      final back = DutyFreeStorageService.decode(
        DutyFreeStorageService.encode(trip),
      );
      expect(back.birthYear, 2001);
      expect(back.items.map((i) => i.tobaccoType ?? i.taxCategory), [
        DutyFreeCodes.heatedTobacco,
        'FUTURE_KIND',
        'NEW_TAX',
      ]);
    });

    test('범위를 벗어난 출생 연도는 비운다', () {
      expect(
        DutyFreeStorageService.decode(
          jsonEncode({'birthYear': 1800}),
        ).birthYear,
        isNull,
      );
      expect(
        DutyFreeStorageService.decode(
          jsonEncode({'birthYear': '1990'}),
        ).birthYear,
        isNull,
      );
    });

    test('예전 지난 여행 요약은 새 칸 없이 읽고, 새 칸은 다시 읽어도 같다', () {
      final old = PastDutyFreeTrip.fromJson({
        'id': 'p',
        'countries': ['TH'],
        'from': '2026-09-01T00:00:00.000',
        'to': '2026-09-07T00:00:00.000',
        'itemCount': 4,
        'generalUsd': 310,
        'liquorBottles': 1,
      })!;
      expect(old.liquorLiters, isNull);
      expect(old.tobacco, isEmpty);
      expect(old.rulesVersion, isNull);

      final next = PastDutyFreeTrip(
        id: 'q',
        countries: const ['JP'],
        from: DateTime(2026, 11, 22),
        to: DateTime(2026, 11, 30),
        itemCount: 3,
        generalUsd: null,
        liquorBottles: 2,
        liquorLiters: 1.4,
        tobacco: const {DutyFreeCodes.cigarette: 40},
        tobaccoUnknownItems: 1,
        rulesVersion: 'KR-2026-12-04',
      );
      final back = PastDutyFreeTrip.fromJson(
        jsonDecode(jsonEncode(next.toJson())) as Map<String, dynamic>,
      )!;
      expect(back.generalUsd, isNull);
      expect(back.liquorLiters, 1.4);
      expect(back.tobacco, {DutyFreeCodes.cigarette: 40.0});
      expect(back.tobaccoUnknownItems, 1);
      expect(back.rulesVersion, 'KR-2026-12-04');
    });
  });
}
