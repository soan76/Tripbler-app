import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/schedule/schedule_draft_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';

import '../helpers/memory_schedule_storage.dart';

// 귀국 일정(docs/mockups/schedule.md 2-3절): 타임라인 전체에서 하나만, 저장값에 남는다.

final _now = DateTime(2026, 11, 28, 14, 20);

ScheduleItem _item(String id, int day, {bool isReturn = false}) => scheduleItem(
  id,
  startsAt: DateTime(2026, 11, day, 10),
).withReturn(isReturn);

void main() {
  late MemoryScheduleStorage storage;

  Future<ProviderContainer> ready() async {
    final container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        scheduleStorageServiceProvider.overrideWithValue(storage),
        scheduleClockProvider.overrideWithValue(() => _now),
      ],
    );
    container.read(scheduleProvider);
    await pumpEventQueue();
    return container;
  }

  List<String> returnIds(ProviderContainer c) => [
    for (final i in c.read(scheduleProvider).items)
      if (i.isReturn) i.id,
  ];

  setUp(() => storage = MemoryScheduleStorage());

  test('귀국 표시는 JSON에 true일 때만 남고 다시 읽으면 같다', () {
    final item = _item('a', 30, isReturn: true);
    final json = item.toJson();
    expect(json['isReturn'], isTrue);
    expect(_item('b', 30).toJson().containsKey('isReturn'), isFalse);
    final read = ScheduleItem.tryParse(jsonDecode(jsonEncode(json)))!;
    expect(read.isReturn, isTrue);
    expect(read.matchesJson(json), isTrue);
    expect(
      _item(
        'b',
        30,
      ).matchesJson({..._item('b', 30).toJson(), 'isReturn': false}),
      isTrue,
    );
    expect(ScheduleItem.tryParse({...json, 'isReturn': 'yes'}), isNull);
  });

  test('저장값에 귀국 일정이 여럿이면 순서상 처음 것만 남기고 바뀌었다고 알린다', () {
    final raw = SchedulePayload.encode(
      ScheduleData(
        items: [_item('a', 29, isReturn: true), _item('b', 30, isReturn: true)],
      ),
    );
    final result = SchedulePayload.decode(raw);
    expect([for (final i in result.data.items) i.isReturn], [true, false]);
    expect(result.changed, isTrue);
  });

  test('새 귀국 일정을 넣거나 수정으로 켜면 다른 일정의 표시가 꺼진다', () async {
    storage = MemoryScheduleStorage([
      _item('a', 29, isReturn: true),
      _item('b', 30),
    ]);
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);

    await n.add(_item('c', 30, isReturn: true));
    expect(returnIds(c), ['c']);
    expect(storage.stored.where((i) => i.isReturn).map((i) => i.id), ['c']);

    await n.update(_item('b', 30, isReturn: true));
    expect(returnIds(c), ['b']);

    await n.update(_item('b', 30));
    expect(returnIds(c), isEmpty);
  });

  test('휴지통이나 백업에서 되살린 귀국 일정은 지금 귀국 일정에 양보한다', () async {
    storage = MemoryScheduleStorage(
      [_item('a', 29, isReturn: true)],
      [
        TrashedScheduleItem(
          item: _item('old', 27, isReturn: true),
          trashedAt: _now,
        ),
      ],
    );
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);

    await n.restoreFromTrash({'old'});
    expect(returnIds(c), ['a']);

    await n.addAll([_item('r', 26, isReturn: true)]);
    expect(returnIds(c), ['a']);
  });

  test('입력 카드에서 켜고 저장하면 귀국 일정이 되고, 수정에서 끌 수 있다', () async {
    storage = MemoryScheduleStorage([_item('a', 29)]);
    final c = await ready();
    final draft = c.read(scheduleDraftProvider.notifier);

    draft.start();
    draft.setTitle('공항 이동');
    expect(c.read(scheduleDraftProvider)!.isDirty, isTrue);
    draft.setReturn(true);
    final saved = await draft.save();
    expect(saved!.isReturn, isTrue);
    expect(returnIds(c), [saved.id]);

    draft.startEdit(saved);
    expect(c.read(scheduleDraftProvider)!.isReturn, isTrue);
    draft.setReturn(false);
    expect(c.read(scheduleDraftProvider)!.isDirty, isTrue);
    await draft.save();
    expect(returnIds(c), isEmpty);
  });
}
