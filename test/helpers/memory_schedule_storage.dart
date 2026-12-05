import 'dart:async';

import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/services/schedule/schedule_storage_service.dart';

/// 메모리에 두는 일정 저장소 대역. 실패와 지연을 테스트가 정한다.
class MemoryScheduleStorage extends ScheduleStorageService {
  MemoryScheduleStorage([
    List<ScheduleItem> items = const [],
    List<TrashedScheduleItem> trashed = const [],
  ]) : stored = [...items],
       trashed = [...trashed];

  /// 타임라인 순서 그대로의 일정.
  List<ScheduleItem> stored;

  /// 휴지통.
  List<TrashedScheduleItem> trashed;
  bool failLoad = false;
  bool failSave = false;
  int saveCount = 0;

  /// 정하면 저장이 이 Completer가 끝날 때까지 기다린다.
  Completer<void>? holdSave;

  @override
  Future<ScheduleData> load() async {
    if (failLoad) throw const ScheduleStorageException('load');
    return ScheduleData(items: [...stored], trashed: [...trashed]);
  }

  @override
  Future<void> save(ScheduleData data) async {
    saveCount++;
    final hold = holdSave;
    if (hold != null) await hold.future;
    if (failSave) throw const ScheduleStorageException('save');
    stored = [...data.items];
    trashed = [...data.trashed];
  }
}

ScheduleItem scheduleItem(
  String id, {
  required DateTime startsAt,
  String? title,
  ScheduledPlace? place,
  ScheduleAlarm alarm = ScheduleAlarm.none,
  String memo = '',
  DateTime? createdAt,
}) {
  return ScheduleItem(
    id: id,
    title: title ?? '일정 $id',
    startsAt: startsAt,
    place: place,
    alarm: alarm,
    memo: memo,
    createdAt: createdAt ?? DateTime(2026, 11, 1),
  );
}

/// 테스트용: 일정 하나를 확인창 없이 휴지통으로 옮긴다(`prepareDelete` + `deleteItems`).
extension ScheduleTrashTestOps on ScheduleNotifier {
  Future<void> trash(String id) async => deleteItems(await prepareDelete({id}));
}
