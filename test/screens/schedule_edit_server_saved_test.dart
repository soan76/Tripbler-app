import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/widgets/schedule/schedule_editor_sheet.dart';
import 'package:tripbler/widgets/schedule/schedule_trash_confirm_dialog.dart';

import '../helpers/fake_schedule_server_backup_api.dart';
import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_screen_harness.dart';

// 수정 카드에서 서버에 저장하고 지울 때 서버 저장 뒤 기기 저장이 실패한 경우(설계 5-4).

final _sheet = find.byType(ScheduleEditorSheet);
final _delete = find.widgetWithText(OutlinedButton, '삭제');
final _saveServer = find.byKey(const ValueKey('schedule-trash-save-server'));

void main() {
  testWidgets('서버에는 저장됐다고 알리고 카드를 닫지 않으며, 다시 지우면 같은 기록을 쓴다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    final h = await pumpScheduleScreen(
      tester,
      items: [
        scheduleItem('a', title: '공항 이동', startsAt: DateTime(2026, 11, 29, 9)),
      ],
      serverBackups: server,
    );
    h.storage.failSave = true;
    Future<void> saveAndDelete() async {
      await tester.tap(_delete);
      await tester.pumpAndSettle();
      await tester.tap(_saveServer);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '서버에 저장하고 지우기'));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('공항 이동'));
    await tester.pumpAndSettle();
    await saveAndDelete();

    expect(_sheet, findsOneWidget);
    expect(
      find.text(ScheduleTrashConfirm.serverSavedLocalFailedText),
      findsOneWidget,
    );
    expect(find.text(ScheduleEditorSheet.deleteFailedMessage), findsNothing);
    expect(server.backups, hasLength(1));
    expect(h.storage.stored, hasLength(1));

    h.storage.failSave = false;
    await saveAndDelete();

    expect(_sheet, findsNothing);
    expect(server.requestIds.toSet(), hasLength(1));
    expect(server.backups, hasLength(1));
    expect(h.storage.stored, isEmpty);
    expect(h.storage.trashed, isEmpty);
  });
}
