import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_provider.dart';

import 'fake_auth_notifier.dart';
import 'fake_place_api.dart';
import 'fake_schedule_server_backup_api.dart';
import 'memory_schedule_storage.dart';

/// 일정 서버 백업 provider 테스트용 컨테이너. [items]를 저장해 둔 일정과 [server] 가짜 서버,
/// [auth] 가짜 로그인으로 띄우고, 일정과 서버 백업 상태를 구독해 둔다.
Future<ProviderContainer> scheduleServerBackupContainer({
  required FakeScheduleServerBackupApi server,
  required FakeAuthNotifier auth,
  required DateTime now,
  List<ScheduleItem> items = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      scheduleStorageServiceProvider.overrideWithValue(
        MemoryScheduleStorage(items),
      ),
      scheduleClockProvider.overrideWithValue(() => now),
      authProvider.overrideWith(() => auth),
      authorizedRequestRunnerProvider.overrideWithValue(passThroughRunner),
      scheduleServerBackupApiProvider.overrideWithValue(server),
    ],
  );
  container.listen(scheduleServerBackupProvider, (_, _) {});
  container.listen(scheduleProvider, (_, _) {});
  await pumpEventQueue();
  return container;
}
