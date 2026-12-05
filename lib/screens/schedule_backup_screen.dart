import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/schedule/schedule_provider.dart';
import '../providers/schedule/schedule_server_backup_provider.dart';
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

  /// 서버 저장의 선택 모드 화면이 보이는 중. 그동안 앱 바와 탭을 숨기고 선택 막대가 대신한다.
  bool _picking = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _picking
          ? null
          : AppBar(title: const Text(ScheduleBackupScreen.title)),
      body: Column(
        children: [
          if (!_picking)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Consumer(
                builder: (context, ref, _) {
                  final schedule = ref.watch(scheduleProvider);
                  final server = ref.watch(scheduleServerBackupProvider);
                  return _LocationTabs(
                    location: _location,
                    // 개수는 불러온 뒤에만 보인다(불러오는 중의 0개가 비었다고 읽히지 않게).
                    trashCount: schedule.isReady
                        ? schedule.trashed.length
                        : null,
                    serverCount: server.isReady ? server.entries.length : null,
                    onChanged: (next) => setState(() {
                      _location = next;
                      _picking = false;
                    }),
                  );
                },
              ),
            ),
          Expanded(
            child: switch (_location) {
              ScheduleBackupLocation.trash => const ScheduleTrashView(),
              ScheduleBackupLocation.server => ScheduleServerBackupView(
                onPickingChanged: (picking) {
                  if (mounted) setState(() => _picking = picking);
                },
              ),
            },
          ),
        ],
      ),
    );
  }
}

/// `휴지통 N | 서버 저장 N` 나누기 버튼(목업 seg). 개수는 이름과 따로 두어 이름이 길어지면
/// 이름만 줄인다.
class _LocationTabs extends StatelessWidget {
  const _LocationTabs({
    required this.location,
    required this.trashCount,
    required this.serverCount,
    required this.onChanged,
  });

  final ScheduleBackupLocation location;
  final int? trashCount;
  final int? serverCount;
  final ValueChanged<ScheduleBackupLocation> onChanged;

  static Widget _label(String name, int? count) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (count != null) ...[const SizedBox(width: 4), Text('$count')],
    ],
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<ScheduleBackupLocation>(
        key: const ValueKey('schedule-backup-location'),
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        ),
        segments: [
          ButtonSegment(
            value: ScheduleBackupLocation.trash,
            icon: const Icon(Icons.delete_outline),
            label: _label('휴지통', trashCount),
          ),
          ButtonSegment(
            value: ScheduleBackupLocation.server,
            icon: const Icon(Icons.cloud_outlined),
            label: _label('서버 저장', serverCount),
          ),
        ],
        selected: {location},
        onSelectionChanged: (selected) => onChanged(selected.single),
      ),
    );
  }
}
