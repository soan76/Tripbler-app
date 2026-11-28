import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/duty_free/duty_free_calculator.dart';
import '../../domain/schedule/schedule_return.dart';
import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_rules.dart';
import '../../models/duty_free/duty_free_travel.dart';
import '../../services/duty_free/duty_free_rules_service.dart';
import '../../services/duty_free/duty_free_storage_service.dart';
import '../../services/duty_free/receipt_scan_service.dart';
import '../ocr_provider.dart';
import '../schedule/schedule_provider.dart';

/// 면세 규칙 Service. 지금은 앱 안의 예시 값을 준다. 테스트에서 바꾼다.
final dutyFreeRulesServiceProvider = Provider<DutyFreeRulesService>(
  (_) => const DutyFreeRulesService(),
);

/// 산 물건 저장소. 테스트에서 바꾼다.
final dutyFreeStorageServiceProvider = Provider<DutyFreeStorageService>(
  (_) => DutyFreeStorageService(),
);

/// 면세 화면이 쓰는 현재 시각. 테스트에서 바꾼다.
final dutyFreeClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

/// 면세 규칙. 받지 못하면 오류이고, 다시 시도는 `ref.invalidate`로 한다.
final dutyFreeRulesProvider = FutureProvider<DutyFreeRules>(
  (ref) => ref.watch(dutyFreeRulesServiceProvider).fetch(),
);

enum DutyFreeLoadStatus { loading, ready, failed }

class DutyFreeState {
  const DutyFreeState({
    this.status = DutyFreeLoadStatus.loading,
    this.trip = DutyFreeTrip.empty,
  });

  final DutyFreeLoadStatus status;
  final DutyFreeTrip trip;

  bool get isReady => status == DutyFreeLoadStatus.ready;
  bool get adult => trip.adult;
  List<DutyFreeItem> get items => trip.items;

  /// 지금 여행. null이면 여행 없음.
  DutyFreeTravel? get travel => trip.travel;
}

/// 여행·산 물건 목록·나이·추가한 영수증·지난 여행을 불러오고 바꿀 때마다 저장한다.
///
/// 바꾸는 일은 하나씩 차례로 저장한다. 저장에 실패하면 예외를 던지고 상태는 그대로 둔다.
/// 불러오기 전이나 실패한 상태에서는 [StateError](저장된 기록을 덮어쓰지 않게).
class DutyFreeNotifier extends Notifier<DutyFreeState> {
  late DutyFreeStorageService _storage;
  late DateTime Function() _now;
  int _loadId = 0;
  int _idSeq = 0;
  Future<void> _queue = Future.value();

  @override
  DutyFreeState build() {
    _storage = ref.read(dutyFreeStorageServiceProvider);
    _now = ref.read(dutyFreeClockProvider);
    // 귀국일을 일정에서 가져오는 여행은 일정의 귀국 일정이 바뀔 때 따라간다.
    ref.listen(scheduleProvider, (_, _) => _syncReturn());
    _load();
    return const DutyFreeState();
  }

  Future<void> retry() {
    if (state.status != DutyFreeLoadStatus.failed) return Future.value();
    state = const DutyFreeState();
    return _load();
  }

  Future<void> _load() async {
    final loadId = ++_loadId;
    try {
      final trip = await _storage.load();
      if (!ref.mounted || loadId != _loadId) return;
      state = DutyFreeState(status: DutyFreeLoadStatus.ready, trip: trip);
      _syncReturn();
    } catch (_) {
      if (!ref.mounted || loadId != _loadId) return;
      state = const DutyFreeState(status: DutyFreeLoadStatus.failed);
    }
  }

  /// 새 물건 id.
  String newId() => 'df-${_now().microsecondsSinceEpoch}-${_idSeq++}';

  DateTime now() => _now();

  Future<void> setAdult(bool adult) => _change((t) => t.copyWith(adult: adult));

  /// 물건을 넣는다. 여행이 없으면 [StateError].
  Future<void> add(DutyFreeItem item) => _change((t) {
    _requireTravel(t);
    return t.copyWith(items: [...t.items, item]);
  });

  /// 같은 id의 물건을 바꾼다. 여행이나 물건이 없으면 [StateError].
  Future<void> update(DutyFreeItem item) => _change((t) {
    _requireTravel(t);
    final index = t.items.indexWhere((i) => i.id == item.id);
    if (index < 0) throw StateError('수정할 물건이 없습니다.');
    return t.copyWith(items: [...t.items]..[index] = item);
  });

  /// [id] 물건을 지운다. 없으면 [StateError].
  Future<void> remove(String id) => _change((t) {
    final items = t.items.where((i) => i.id != id).toList();
    if (items.length == t.items.length) throw StateError('삭제할 물건이 없습니다.');
    return t.copyWith(items: items);
  });

  /// 영수증에서 고른 물건을 넣고 영수증 키를 기억한다(중복 경고용). 여행이 없으면
  /// [StateError].
  Future<void> addReceipt(List<DutyFreeItem> items, String receiptKey) {
    if (items.isEmpty) return Future.value();
    return _change((t) {
      _requireTravel(t);
      return t.copyWith(
        items: [...t.items, ...items],
        receiptKeys: {...t.receiptKeys, receiptKey},
      );
    });
  }

  /// 물건은 여행 안에서만 넣고 바꾼다(여행 나라가 입력 기본 통화·지난 여행 요약의 기준).
  static void _requireTravel(DutyFreeTrip t) {
    if (t.travel == null) throw StateError('여행을 시작하기 전에는 물건을 넣을 수 없습니다.');
  }

  /// 여행 정보 카드의 값을 저장한다. 여행이 없으면 오늘 시작하는 새 여행을 만든다.
  ///
  /// [returnFromSchedule]이면 [returnDate]는 일정의 귀국 일정 날짜이고, 그 뒤로는 일정을
  /// 따라 바뀐다. 귀국일이 바뀌면 "아직 여행 중"으로 미룬 날을 지운다.
  Future<void> saveTravel({
    required List<String> countries,
    required DateTime? returnDate,
    required bool returnFromSchedule,
    required bool adult,
  }) {
    if (countries.isEmpty) throw ArgumentError('여행 나라가 없습니다.');
    return _change((t) {
      final current = t.travel;
      final day = returnDate == null
          ? null
          : DateTime(returnDate.year, returnDate.month, returnDate.day);
      final now = _now();
      final travel = current == null
          ? DutyFreeTravel(
              countries: countries,
              startedAt: DateTime(now.year, now.month, now.day),
              returnDate: day,
              returnFromSchedule: returnFromSchedule,
            )
          : current.copyWith(
              countries: countries,
              returnDate: day,
              clearReturnDate: day == null,
              returnFromSchedule: returnFromSchedule,
              clearEndAskedOn: day != current.returnDate,
            );
      return t.copyWith(adult: adult, travel: travel);
    });
  }

  /// "아직 여행 중": 오늘은 더 묻지 않고 다음 날 다시 묻는다.
  Future<void> snoozeEndPrompt() => _change(
    (t) => t.copyWith(travel: t.travel?.copyWith(endAskedOn: _now())),
  );

  /// 여행을 마친다. 산 물건·추가한 영수증·여행 정보를 지우고, [keepSummary]면 나라·기간·
  /// 합계만 지난 여행 맨 앞에 남긴다. 나이와 다른 지난 여행은 그대로 둔다. 여행이 없으면
  /// [StateError].
  Future<void> endTravel({required bool keepSummary}) => _change((t) {
    final travel = t.travel;
    if (travel == null) throw StateError('마칠 여행이 없습니다.');
    final past = keepSummary
        ? [
            _summaryOf(
              t,
              travel,
              'trip-${_now().microsecondsSinceEpoch}-${_idSeq++}',
            ),
            ...t.pastTrips,
          ]
        : null;
    return DutyFreeTrip(adult: t.adult, pastTrips: past ?? t.pastTrips);
  });

  /// 마치기 카드에 보일 이번 여행 요약(지난 여행에 남길 값과 같다). 여행이 없으면 null.
  PastDutyFreeTrip? endSummary() {
    final travel = state.travel;
    return travel == null ? null : _summaryOf(state.trip, travel, '');
  }

  PastDutyFreeTrip _summaryOf(
    DutyFreeTrip t,
    DutyFreeTravel travel,
    String id,
  ) {
    final rules = ref.read(dutyFreeRulesProvider).value;
    final summary = rules == null
        ? null
        : const DutyFreeCalculator().summarize(
            items: t.items,
            rules: rules,
            adult: t.adult,
          );
    int count(DutyFreeCategory c) => t.items
        .where((i) => i.category == c)
        .fold(0, (sum, i) => sum + i.quantity);
    // 끝난 날: 귀국일과 오늘 중 이른 날(귀국일 전에 마치면 오늘). 시작일보다 이르지 않게 한다.
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    final returnDate = travel.returnDate;
    var to = returnDate != null && returnDate.isBefore(today)
        ? returnDate
        : today;
    if (to.isBefore(travel.startedAt)) to = travel.startedAt;
    return PastDutyFreeTrip(
      id: id,
      countries: travel.countries,
      from: travel.startedAt,
      to: to,
      itemCount: t.items.length,
      generalUsd: summary?.general.spentUsd,
      liquorBottles: count(DutyFreeCategory.liquor),
      tobaccoPacks: count(DutyFreeCategory.tobacco),
      perfumeMl: t.items
          .where((i) => i.category == DutyFreeCategory.perfume)
          .fold(0.0, (sum, i) => sum + i.totalVolume),
    );
  }

  /// 지난 여행 요약 하나를 지운다. 없으면 [StateError].
  Future<void> deletePastTrip(String id) => _change((t) {
    final past = t.pastTrips.where((p) => p.id != id).toList();
    if (past.length == t.pastTrips.length) {
      throw StateError('삭제할 지난 여행이 없습니다.');
    }
    return t.copyWith(pastTrips: past);
  });

  /// 귀국일을 일정에서 가져오는 여행이면 일정의 귀국 일정을 따른다. 귀국 일정이 없어지면
  /// (지우거나 표시를 끔) 마지막 귀국일을 그대로 두고 직접 고르기로 바꾼다.
  ///
  /// 일정이나 면세 기록을 불러오기 전에는 하지 않는다. 저장에 실패하면 다음 변화 때 다시 한다.
  void _syncReturn() {
    final schedule = ref.read(scheduleProvider);
    final travel = state.trip.travel;
    if (!schedule.isReady || !state.isReady) return;
    if (travel == null || !travel.returnFromSchedule) return;
    final day = _returnDayOf(schedule);
    if (day != null && day == travel.returnDate) return;
    _change((t) {
      final current = t.travel;
      if (current == null || !current.returnFromSchedule) return t;
      final latest = _returnDayOf(ref.read(scheduleProvider));
      if (latest == null) {
        return t.copyWith(travel: current.copyWith(returnFromSchedule: false));
      }
      if (latest == current.returnDate) return t;
      return t.copyWith(
        travel: current.copyWith(returnDate: latest, clearEndAskedOn: true),
      );
    }).catchError((_) {});
  }

  static DateTime? _returnDayOf(ScheduleState schedule) {
    final item = ScheduleReturn.find(schedule.items);
    if (item == null) return null;
    final s = item.startsAt;
    return DateTime(s.year, s.month, s.day);
  }

  Future<void> _change(DutyFreeTrip Function(DutyFreeTrip trip) change) {
    final run = _queue.then((_) async {
      if (!ref.mounted) return;
      if (!state.isReady) {
        throw StateError('면세 기록을 불러오기 전에는 바꿀 수 없습니다.');
      }
      final next = change(state.trip);
      await _storage.save(next);
      if (!ref.mounted) return;
      state = DutyFreeState(
        status: DutyFreeLoadStatus.ready,
        trip: next.copyWith(
          items: List.unmodifiable(next.items),
          receiptKeys: Set.unmodifiable(next.receiptKeys),
          pastTrips: List.unmodifiable(next.pastTrips),
        ),
      );
    });
    _queue = run.catchError((_) {});
    return run;
  }
}

final dutyFreeProvider = NotifierProvider<DutyFreeNotifier, DutyFreeState>(
  DutyFreeNotifier.new,
);

/// 산 물건과 규칙으로 계산한 요약. 규칙이 없거나 기록을 불러오기 전이면 null.
final dutyFreeSummaryProvider = Provider<DutyFreeSummary?>((ref) {
  final rules = ref.watch(dutyFreeRulesProvider).value;
  final state = ref.watch(dutyFreeProvider);
  if (rules == null || !state.isReady) return null;
  return const DutyFreeCalculator().summarize(
    items: state.items,
    rules: rules,
    adult: state.adult,
  );
});

/// 영수증 글자 읽기. 테스트에서 바꾼다.
final receiptScanServiceProvider = Provider<ReceiptScanService>(
  (ref) => ReceiptScanService(ref.watch(ocrServiceProvider)),
);

/// 영수증 사진을 찍어 파일 경로를 준다. 취소하면 null. 테스트에서 바꾼다.
final receiptPhotoPickerProvider = Provider<Future<String?> Function()>((_) {
  return () async {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.camera,
      imageQuality: 90,
    );
    return photo?.path;
  };
});

/// 읽기를 마친 영수증 사진 임시 파일을 지운다. 지우지 못해도 무시한다. 테스트에서 바꾼다.
final receiptPhotoDeleterProvider = Provider<Future<void> Function(String)>((
  _,
) {
  return (path) async {
    try {
      await File(path).delete();
    } catch (_) {}
  };
});

/// 관세청 여행자 휴대품 안내를 연다. 테스트에서 바꾼다.
final customsGuideLauncherProvider = Provider<Future<bool> Function()>((_) {
  return () => launchUrl(
    Uri.https('www.customs.go.kr', '/'),
    mode: LaunchMode.externalApplication,
  );
});
