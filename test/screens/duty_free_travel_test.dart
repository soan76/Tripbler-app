import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_travel.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/screens/duty_free_screen.dart';
import 'package:tripbler/services/duty_free/duty_free_storage_service.dart';
import 'package:tripbler/widgets/duty_free/duty_free_travel_parts.dart';

import '../helpers/duty_free_screen_harness.dart';
import '../helpers/memory_schedule_storage.dart';

// 면세 여행(docs/mockups/duty-free.md 2절): 여행 없음, 여행 정보 카드, 귀국일과 일정 연결,
// 여행 마치기, 지난 여행.

Finder _key(String k) => find.byKey(ValueKey(k));

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(DutyFreeScreen)));

final _returnSchedule = scheduleItem(
  'r',
  startsAt: DateTime(2026, 11, 30, 9),
  title: '공항 이동',
).withReturn(true);

void main() {
  testWidgets('여행 없음에서 나라와 귀국일을 골라 시작하면 그 나라 통화로 환산·입력한다', (tester) async {
    final storage = await pumpDutyFree(tester, noTravel: true);
    expect(find.text(DutyFreeNoTripView.title), findsOneWidget);
    expect(_key('duty-free-add'), findsNothing);
    expect(find.text('0개'), findsOneWidget);

    await tester.tap(_key('duty-free-start-trip'));
    await tester.pumpAndSettle();
    expect(find.textContaining('일정에 귀국 일정이 없어요'), findsOneWidget);
    await tester.tap(_key('duty-free-country-TW'));
    await tester.pumpAndSettle();
    await tester.tap(_key('duty-free-return-date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(_key('duty-free-travel-save'));
    await tester.pumpAndSettle();

    final travel = storage.stored.travel!;
    expect(travel.countries, ['TW']);
    expect(travel.returnDate, DateTime(2026, 11, 3));
    expect(travel.returnFromSchedule, isFalse);
    expect(find.textContaining('대만 여행 · 11/3 귀국 ·'), findsOneWidget);
    expect(find.textContaining('현지 통화로 약 NT\$'), findsOneWidget);

    await tester.tap(_key('duty-free-add'));
    await tester.pumpAndSettle();
    expect(find.text('TWD'), findsOneWidget);
    expect(_key('duty-free-bought-in'), findsNothing);
  });

  testWidgets('귀국일은 일정의 귀국 일정을 따르고, 표시가 없어지면 그 날짜로 직접 고르기가 된다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      noTravel: true,
      schedules: [_returnSchedule],
    );
    await tester.tap(_key('duty-free-start-trip'));
    await tester.pumpAndSettle();
    expect(find.textContaining('공항 이동 · 11/30'), findsOneWidget);
    await tester.tap(_key('duty-free-travel-save'));
    await tester.pumpAndSettle();
    expect(storage.stored.travel!.returnFromSchedule, isTrue);
    expect(find.textContaining('11/30 귀국(일정)'), findsOneWidget);

    // 일정에서 귀국 일정 날짜를 바꾸면 따라 바뀐다.
    final schedules = _container(tester).read(scheduleProvider.notifier);
    await schedules.update(
      scheduleItem(
        'r',
        startsAt: DateTime(2026, 12, 1, 9),
        title: '공항 이동',
      ).withReturn(true),
    );
    await tester.pumpAndSettle();
    expect(storage.stored.travel!.returnDate, DateTime(2026, 12, 1));
    expect(find.textContaining('12/1 귀국(일정)'), findsOneWidget);

    // 귀국 표시를 끄면 마지막 날짜를 두고 직접 고르기로 바뀐다.
    await schedules.update(
      scheduleItem('r', startsAt: DateTime(2026, 12, 1, 9), title: '공항 이동'),
    );
    await tester.pumpAndSettle();
    expect(storage.stored.travel!.returnFromSchedule, isFalse);
    expect(storage.stored.travel!.returnDate, DateTime(2026, 12, 1));
    expect(find.textContaining('12/1 귀국 ·'), findsOneWidget);
  });

  group('일정의 귀국일이 이미 지났을 때', () {
    final pastReturn = scheduleItem(
      'r',
      startsAt: DateTime(2026, 11, 27, 9),
      title: '공항 이동',
    ).withReturn(true);

    bool fromScheduleSelected(WidgetTester tester) => tester
        .widget<RadioGroup<bool>>(find.byType(RadioGroup<bool>))
        .groupValue!;

    testWidgets('새 여행은 직접 고르기가 기본이고 안내를 보인다', (tester) async {
      final storage = await pumpDutyFree(
        tester,
        noTravel: true,
        schedules: [pastReturn],
      );
      await tester.tap(_key('duty-free-start-trip'));
      await tester.pumpAndSettle();
      expect(
        find.text('일정의 귀국일(11/27)이 이미 지났어요. 이번 여행의 귀국일을 골라 주세요.'),
        findsOneWidget,
      );
      expect(fromScheduleSelected(tester), isFalse);
      expect(_key('duty-free-return-date'), findsOneWidget);

      await tester.tap(_key('duty-free-travel-save'));
      await tester.pumpAndSettle();
      final travel = storage.stored.travel!;
      expect(travel.returnFromSchedule, isFalse);
      expect(travel.returnDate, isNull);
      expect(_key('duty-free-end-prompt'), findsNothing);
    });

    testWidgets('그래도 일정에서 가져오기를 고르면 따른다', (tester) async {
      final storage = await pumpDutyFree(
        tester,
        noTravel: true,
        schedules: [pastReturn],
      );
      await tester.tap(_key('duty-free-start-trip'));
      await tester.pumpAndSettle();
      await tester.tap(_key('duty-free-return-schedule'));
      await tester.pumpAndSettle();
      await tester.tap(_key('duty-free-travel-save'));
      await tester.pumpAndSettle();
      expect(storage.stored.travel!.returnFromSchedule, isTrue);
      expect(storage.stored.travel!.returnDate, DateTime(2026, 11, 27));
    });

    testWidgets('기존 여행의 변경은 저장된 선택을 그대로 쓰고 안내하지 않는다', (tester) async {
      await pumpDutyFree(
        tester,
        schedules: [pastReturn],
        travel: DutyFreeTravel(
          countries: const ['JP'],
          startedAt: DateTime(2026, 11, 22),
          returnDate: DateTime(2026, 11, 27),
          returnFromSchedule: true,
        ),
      );
      await tester.tap(_key('duty-free-basis-change'));
      await tester.pumpAndSettle();
      expect(fromScheduleSelected(tester), isTrue);
      expect(_key('duty-free-return-schedule-past'), findsNothing);
    });
  });

  testWidgets('화면을 연 채 자정을 넘기면 다시 그려 여행 마침 알림을 띄운다', (tester) async {
    var now = DateTime(2026, 11, 28, 23, 59);
    await pumpDutyFree(
      tester,
      clock: () => now,
      travel: DutyFreeTravel(
        countries: const ['JP'],
        startedAt: DateTime(2026, 11, 22),
        returnDate: DateTime(2026, 11, 28),
      ),
    );
    expect(_key('duty-free-end-prompt'), findsNothing);

    now = DateTime(2026, 11, 29, 0, 0, 2);
    await tester.pump(const Duration(minutes: 1, seconds: 2));
    expect(_key('duty-free-end-prompt'), findsOneWidget);

    // 오늘은 미루면 사라지고, 다음 자정도 다시 예약해 다음 날 다시 띄운다.
    await tester.tap(_key('duty-free-end-prompt-later'));
    await tester.pumpAndSettle();
    expect(_key('duty-free-end-prompt'), findsNothing);
    now = DateTime(2026, 11, 30, 0, 0, 2);
    await tester.pump(const Duration(days: 1));
    expect(_key('duty-free-end-prompt'), findsOneWidget);
  });

  testWidgets('여러 나라 여행이면 물건 카드에 산 나라가 생기고 고르면 그 나라 통화가 된다', (tester) async {
    await pumpDutyFree(
      tester,
      travel: DutyFreeTravel(
        countries: const ['JP', 'TW'],
        startedAt: DateTime(2026, 11, 22),
      ),
    );
    expect(find.textContaining('일본·대만 여행 · 귀국일 없음'), findsOneWidget);
    await tester.tap(_key('duty-free-add'));
    await tester.pumpAndSettle();
    expect(find.text('JPY'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: _key('duty-free-bought-in'),
        matching: find.text('대만'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('TWD'), findsOneWidget);
  });

  testWidgets('귀국일 다음 날 여행을 마쳤는지 묻고, 아직 여행 중이면 오늘은 묻지 않는다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      travel: DutyFreeTravel(
        countries: const ['JP'],
        startedAt: DateTime(2026, 11, 22),
        returnDate: DateTime(2026, 11, 27),
      ),
    );
    expect(_key('duty-free-end-prompt'), findsOneWidget);
    expect(find.textContaining('11/27 귀국 일정이 지났어요'), findsOneWidget);
    await tester.tap(_key('duty-free-end-prompt-later'));
    await tester.pumpAndSettle();
    expect(_key('duty-free-end-prompt'), findsNothing);
    expect(storage.stored.travel!.endAskedOn, DateTime(2026, 11, 28));
    expect(storage.stored.travel!.isEndDue(DateTime(2026, 11, 29)), isTrue);
  });

  testWidgets('여행 마치기: 요약을 남기면 지난 여행에 모이고, 지난 여행은 확인 뒤 삭제한다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      items: [dutyFreeItem('a', amount: 120, currency: 'USD')],
    );
    await tester.tap(_key('duty-free-end-trip'));
    await tester.pumpAndSettle();
    expect(
      // 귀국일(11/30) 전에 마치므로 끝난 날은 오늘(11/28).
      find.textContaining('일본 여행 · 11/22 (일) ~ 11/28 (토)'),
      findsOneWidget,
    );
    expect(find.text('산 물건 1개 · 일반 물품 \$120'), findsOneWidget);
    expect(find.text('요약 남기고 마치기'), findsOneWidget);
    await tester.tap(_key('duty-free-end-confirm'));
    await tester.pumpAndSettle();

    expect(storage.stored.travel, isNull);
    expect(storage.stored.items, isEmpty);
    expect(storage.stored.pastTrips.single.generalUsd, 120);
    expect(find.text(DutyFreeNoTripView.title), findsOneWidget);
    expect(find.text('1개'), findsOneWidget);

    await tester.tap(_key('duty-free-open-past'));
    await tester.pumpAndSettle();
    expect(find.text('일본'), findsOneWidget);
    final id = storage.stored.pastTrips.single.id;
    await tester.tap(_key('duty-free-past-delete-$id'));
    await tester.pumpAndSettle();
    expect(find.text('지금 여행과 면세 계산에는 영향이 없어요.'), findsOneWidget);
    await tester.tap(find.text('삭제').last);
    await tester.pumpAndSettle();
    expect(storage.stored.pastTrips, isEmpty);
    expect(find.text('지난 여행이 없어요'), findsOneWidget);
  });

  testWidgets('완전히 지우기를 고르면 요약도 남기지 않는다', (tester) async {
    final storage = await pumpDutyFree(tester, items: [dutyFreeItem('a')]);
    await tester.tap(_key('duty-free-end-trip'));
    await tester.pumpAndSettle();
    await tester.tap(_key('duty-free-end-wipe'));
    await tester.pumpAndSettle();
    expect(find.text('모두 지우고 마치기'), findsOneWidget);
    await tester.tap(_key('duty-free-end-confirm'));
    await tester.pumpAndSettle();
    expect(storage.stored.travel, isNull);
    expect(storage.stored.pastTrips, isEmpty);
  });

  test('예전 저장값의 산 물건으로 여행을 만들고, 여행 정보는 다시 읽어도 같다', () {
    final legacy = DutyFreeStorageService.decode(
      jsonEncode({
        'adult': true,
        'items': [dutyFreeItem('a', currency: 'EUR').toJson()],
      }),
    );
    expect(legacy.travel!.countries, ['FR']);

    final trip = DutyFreeTrip(
      travel: DutyFreeTravel(
        countries: const ['JP', 'TW'],
        startedAt: DateTime(2026, 11, 22),
        returnDate: DateTime(2026, 11, 30),
        returnFromSchedule: true,
        endAskedOn: DateTime(2026, 12, 1),
      ),
      pastTrips: [
        PastDutyFreeTrip(
          id: 'p',
          countries: const ['TH'],
          from: DateTime(2026, 9, 1),
          to: DateTime(2026, 9, 7),
          itemCount: 4,
          generalUsd: 310,
          liquorBottles: 1,
        ),
      ],
    );
    final read = DutyFreeStorageService.decode(
      DutyFreeStorageService.encode(trip),
    );
    expect(read.travel!.countries, ['JP', 'TW']);
    expect(read.travel!.returnFromSchedule, isTrue);
    expect(read.travel!.endAskedOn, DateTime(2026, 12, 1));
    expect(read.pastTrips.single.name, '태국');
    expect(read.pastTrips.single.liquorBottles, 1);
  });
}
