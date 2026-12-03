import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../models/schedule/schedule_item.dart';

/// 일정 알림에 필요한 권한 상태(docs/mockups/schedule.md 3-3절).
enum ScheduleAlarmPermission {
  /// 알림과 (Android 12 이상) 정확한 알람이 모두 허용됨.
  granted,

  /// 알림 권한이 없다.
  notificationsDenied,

  /// 알림은 허용됐지만 Android 정확한 알람 권한이 없다. 시스템 창으로 묻지 못하고
  /// 설정 화면("알람 및 리마인더")에서만 켤 수 있다.
  exactAlarmDenied,
}

/// 기기에 예약할 일정 알림 하나.
@immutable
class ScheduleAlarmRequest {
  const ScheduleAlarmRequest({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.mode,
  });

  /// 일정 하나에 하나인 기기 알림 번호([notificationIdFor]).
  final int id;

  /// 알림이 울릴 실제 순간.
  final DateTime at;
  final String title;
  final String body;
  final ScheduleAlarmMode mode;

  /// 일정 id로 만든 기기 알림 번호. 앱을 다시 켜도 같은 값이어야 하므로 문자열 해시
  /// (`String.hashCode`는 실행마다 달라질 수 있다) 대신 FNV-1a 32비트를 쓴다.
  static int notificationIdFor(String scheduleId) {
    var hash = 0x811c9dc5;
    for (final unit in scheduleId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash & 0x7fffffff;
  }
}

/// 기기 알림 권한 확인·요청과 예약·취소. 알림 패키지 의존은 이 파일에만 둔다.
///
/// 시간대는 아직 일정에 없으므로(3-4절은 다음 단계) 알림 순간을 UTC로 바꿔 예약한다.
/// 일정 시각은 기기 현지 시각이라 [DateTime]이 순간 계산을 맡는다.
class ScheduleNotificationService {
  ScheduleNotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _ready;

  static const _soundChannel = AndroidNotificationChannel(
    'schedule_alarm_sound',
    '일정 알림 (소리)',
    description: '일정 시작 전에 소리로 알려요',
    importance: Importance.high,
  );

  static const _vibrationChannel = AndroidNotificationChannel(
    'schedule_alarm_vibration',
    '일정 알림 (진동)',
    description: '일정 시작 전에 소리 없이 진동으로 알려요',
    importance: Importance.high,
    playSound: false,
  );

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  /// 플러그인을 한 번만 준비한다. 앱을 켤 때 권한을 묻지 않게 iOS 자동 요청을 끈다.
  /// 준비가 실패하면 기억을 지워 다음 호출에서 다시 준비한다.
  Future<void> _ensureReady() => _ready ??= _prepare().catchError((Object e) {
    _ready = null;
    throw e;
  });

  Future<void> _prepare() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    final android = _android;
    if (android != null) {
      await android.createNotificationChannel(_soundChannel);
      await android.createNotificationChannel(_vibrationChannel);
    }
  }

  /// 한 번에 예약해 둘 수 있는 알림 수. 없으면 null.
  ///
  /// iOS는 앱마다 64개까지만 예약을 유지하므로 여유를 두고 60개로 한다.
  int? get scheduleLimit =>
      defaultTargetPlatform == TargetPlatform.iOS ? 60 : null;

  /// 지금 권한 상태. 묻지 않는다.
  Future<ScheduleAlarmPermission> check() async {
    await _ensureReady();
    final android = _android;
    if (android != null) {
      if (await android.areNotificationsEnabled() != true) {
        return ScheduleAlarmPermission.notificationsDenied;
      }
      return await android.canScheduleExactNotifications() == false
          ? ScheduleAlarmPermission.exactAlarmDenied
          : ScheduleAlarmPermission.granted;
    }
    final ios = _ios;
    if (ios != null) {
      final options = await ios.checkPermissions();
      return options?.isEnabled == true
          ? ScheduleAlarmPermission.granted
          : ScheduleAlarmPermission.notificationsDenied;
    }
    return ScheduleAlarmPermission.granted;
  }

  /// 알림 권한을 시스템 창으로 묻는다. 이미 거부해 다시 묻지 못하면 시스템이 창을 띄우지
  /// 않는다. 정확한 알람 권한은 시스템 창이 없으므로 묻지 않는다([openSettings]).
  Future<ScheduleAlarmPermission> request() async {
    await _ensureReady();
    final current = await check();
    if (current != ScheduleAlarmPermission.notificationsDenied) return current;
    await _android?.requestNotificationsPermission();
    await _ios?.requestPermissions(alert: true, sound: true);
    return check();
  }

  /// [permission]을 켤 수 있는 설정 화면을 연다.
  Future<void> openSettings(ScheduleAlarmPermission permission) async {
    await _ensureReady();
    if (permission == ScheduleAlarmPermission.exactAlarmDenied) {
      await _android?.requestExactAlarmsPermission();
    } else {
      await _plugin.openAppNotificationSettings();
    }
  }

  /// [request]를 예약한다. 같은 번호의 예약은 새 값으로 바뀐다.
  Future<void> schedule(ScheduleAlarmRequest request) async {
    await _ensureReady();
    final vibrationOnly = request.mode == ScheduleAlarmMode.vibration;
    final channel = vibrationOnly ? _vibrationChannel : _soundChannel;
    await _plugin.zonedSchedule(
      id: request.id,
      scheduledDate: tz.TZDateTime.from(request.at, tz.UTC),
      title: request.title,
      body: request.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
          playSound: !vibrationOnly,
        ),
        // iOS는 진동만 지정할 수 없다. 진동은 소리 없는 알림이고, 실제 진동은 기기 설정을 따른다.
        iOS: DarwinNotificationDetails(presentSound: !vibrationOnly),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  Future<void> cancel(int id) async {
    await _ensureReady();
    await _plugin.cancel(id: id);
  }

  /// 기기에 예약돼 있는 알림 번호.
  Future<Set<int>> pendingIds() async {
    await _ensureReady();
    final pending = await _plugin.pendingNotificationRequests();
    return {for (final p in pending) p.id};
  }
}
