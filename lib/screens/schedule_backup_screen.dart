import 'package:flutter/material.dart';

import '../widgets/schedule/schedule_server_backup_view.dart';
import '../widgets/schedule/schedule_trash_view.dart';

/// 보관함의 탭.
enum ScheduleBackupLocation { trash, server }

/// 일정 보관함: `휴지통 | 서버 저장` 탭(설계 5-3, docs/mockups/schedule.md 4-2,
/// 목업 schedule-backup.html). 탭을 바꾸면 그 탭의 화면 상태(서버 저장의 선택 모드 등)는 끝난다.
class ScheduleBackupScreen extends StatefulWidget {
  const ScheduleBackupScreen({
    super.key,
    this.initial = ScheduleBackupLocation.trash,
  });

  final ScheduleBackupLocation initial;

  static const String title = '보관함';

  static Future<void> open(
    BuildContext context, {
    ScheduleBackupLocation initial = ScheduleBackupLocation.trash,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ScheduleBackupScreen(initial: initial),
    ),
  );

  @override
  State<ScheduleBackupScreen> createState() => _ScheduleBackupScreenState();
}

class _ScheduleBackupScreenState extends State<ScheduleBackupScreen> {
  late ScheduleBackupLocation _location = widget.initial;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(ScheduleBackupScreen.title)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ScheduleBackupLocation>(
                key: const ValueKey('schedule-backup-location'),
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                segments: const [
                  ButtonSegment(
                    value: ScheduleBackupLocation.trash,
                    icon: Icon(Icons.delete_outline),
                    label: Text('휴지통'),
                  ),
                  ButtonSegment(
                    value: ScheduleBackupLocation.server,
                    icon: Icon(Icons.cloud_outlined),
                    label: Text('서버 저장'),
                  ),
                ],
                selected: {_location},
                onSelectionChanged: (selected) =>
                    setState(() => _location = selected.single),
              ),
            ),
          ),
          Expanded(
            child: switch (_location) {
              ScheduleBackupLocation.trash => const ScheduleTrashView(),
              ScheduleBackupLocation.server => const ScheduleServerBackupView(),
            },
          ),
        ],
      ),
    );
  }
}
