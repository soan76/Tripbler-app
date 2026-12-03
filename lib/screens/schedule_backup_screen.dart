import 'package:flutter/material.dart';

import '../widgets/schedule/schedule_device_backup_view.dart';
import '../widgets/schedule/schedule_server_backup_view.dart';

/// 백업 위치.
enum ScheduleBackupLocation { device, server }

/// 일정 백업 화면: `기기 | 서버` 위치를 나눠 보인다(docs/mockups/schedule.md 4절·4-1,
/// 목업 schedule-backup.html). 두 위치는 따로 관리하고 같은 되살리기 화면을 쓴다.
class ScheduleBackupScreen extends StatefulWidget {
  const ScheduleBackupScreen({
    super.key,
    this.initial = ScheduleBackupLocation.device,
  });

  final ScheduleBackupLocation initial;

  static const String title = '일정 백업';

  static Future<void> open(
    BuildContext context, {
    ScheduleBackupLocation initial = ScheduleBackupLocation.device,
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
                    value: ScheduleBackupLocation.device,
                    icon: Icon(Icons.smartphone),
                    label: Text('기기 백업'),
                  ),
                  ButtonSegment(
                    value: ScheduleBackupLocation.server,
                    icon: Icon(Icons.cloud_outlined),
                    label: Text('서버 백업'),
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
              ScheduleBackupLocation.device => const ScheduleDeviceBackupView(),
              ScheduleBackupLocation.server => const ScheduleServerBackupView(),
            },
          ),
        ],
      ),
    );
  }
}
