import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/schedule/schedule_return.dart';
import '../../models/duty_free/duty_free_travel.dart';
import '../../models/schedule/schedule_item.dart';
import '../../providers/duty_free/duty_free_provider.dart';
import '../../providers/schedule/schedule_provider.dart';
import '../../utils/duty_free/duty_free_format.dart';
import '../schedule/schedule_editor_fields.dart' show ScheduleFailureBanner;
import '../schedule/schedule_sheet_parts.dart';

/// 여행 정보 카드(docs/mockups/duty-free.md 2절): 여행 시작과 `변경`에서 함께 쓴다.
///
/// 여행 나라(기본 하나, "다른 나라도 들러요"를 켜면 여러 나라), 귀국일(일정에서 가져오기 또는
/// 직접 고르기), 입국 국가(한국 고정 안내), 출생 연도를 넣는다. 저장하면 화면에 보일 알림 글자를
/// 돌려주며 닫는다.
class DutyFreeTravelSheet extends ConsumerStatefulWidget {
  const DutyFreeTravelSheet({super.key});

  static Future<String?> open(BuildContext context) =>
      ScheduleSheetFrame.show<String>(
        context,
        (_) => const DutyFreeTravelSheet(),
      );

  @override
  ConsumerState<DutyFreeTravelSheet> createState() =>
      _DutyFreeTravelSheetState();
}

class _DutyFreeTravelSheetState extends ConsumerState<DutyFreeTravelSheet> {
  late final DutyFreeTravel? _initial = ref.read(dutyFreeProvider).travel;
  late List<String> _countries = [
    ...(_initial?.countries ?? [TravelCountry.all.first.code]),
  ];
  late bool _multi = _countries.length > 1;

  /// 일정에서 가져오기를 골랐는지. 일정에 귀국 일정이 없으면 직접 고르기로 저장한다.
  ///
  /// 새 여행은 일정의 귀국일이 오늘 이후일 때만 일정에서 가져오기가 기본이다. 이미 지난
  /// 귀국 일정(지난 여행에 쓴 것)을 따르면 새 여행이 곧바로 "여행을 마쳤나요?"가 되기
  /// 때문이다. 기존 여행의 `변경`은 저장된 선택을 그대로 쓴다.
  late bool _fromSchedule =
      _initial?.returnFromSchedule ??
      switch (_dayOf(ScheduleReturn.find(ref.read(scheduleProvider).items))) {
        final day? => !day.isBefore(_today()),
        null => false,
      };

  /// 직접 고르기의 날짜.
  late DateTime? _manualDate = _initial?.returnDate;
  late final TextEditingController _birthYear = TextEditingController(
    text: ref.read(dutyFreeProvider).birthYear?.toString() ?? '',
  );

  /// 예전 기록에 "만 19세 이상/미만" 답이 있고 출생 연도는 없는지(다시 묻는 안내).
  late final bool _legacyAge =
      ref.read(dutyFreeProvider).trip.legacyAdult != null &&
      ref.read(dutyFreeProvider).birthYear == null;
  bool _birthYearError = false;
  bool _saving = false;
  bool _failed = false;

  @override
  void dispose() {
    _birthYear.dispose();
    super.dispose();
  }

  /// 출생 연도 칸 값. 비었으면 null(나이 모름), 1900년부터 올해 사이가 아니면 오류.
  ({int? year, bool error}) _readBirthYear() {
    final text = _birthYear.text.trim();
    if (text.isEmpty) return (year: null, error: false);
    final year = int.tryParse(text);
    final ok = year != null && year >= 1900 && year <= _today().year;
    return (year: ok ? year : null, error: !ok);
  }

  bool get _isNew => _initial == null;

  /// 면세 화면 시계([dutyFreeClockProvider]) 기준 오늘.
  DateTime _today() {
    final now = ref.read(dutyFreeProvider.notifier).now();
    return DateTime(now.year, now.month, now.day);
  }

  static DateTime? _dayOf(ScheduleItem? item) {
    final s = item?.startsAt;
    return s == null ? null : DateTime(s.year, s.month, s.day);
  }

  void _pickCountry(String code) {
    setState(() {
      if (!_multi) {
        _countries = [code];
      } else if (!_countries.contains(code)) {
        _countries = [..._countries, code];
      } else if (_countries.length > 1) {
        _countries = _countries.where((c) => c != code).toList();
      }
    });
  }

  void _setMulti(bool multi) {
    setState(() {
      _multi = multi;
      if (!multi) _countries = [_countries.first];
    });
  }

  Future<void> _pickDate() async {
    final today = _today();
    final initial = _manualDate ?? today;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 2, 12, 31),
      helpText: '귀국일',
    );
    if (picked != null && mounted) {
      setState(() {
        _manualDate = picked;
        _fromSchedule = false;
      });
    }
  }

  Future<void> _save(DateTime? scheduleDay) async {
    if (_saving) return;
    final birth = _readBirthYear();
    if (birth.error) {
      setState(() => _birthYearError = true);
      return;
    }
    final fromSchedule = _fromSchedule && scheduleDay != null;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await ref
          .read(dutyFreeProvider.notifier)
          .saveTravel(
            countries: _countries,
            returnDate: fromSchedule ? scheduleDay : _manualDate,
            returnFromSchedule: fromSchedule,
            birthYear: birth.year,
          );
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(
      _isNew ? '${TravelCountry.names(_countries)} 여행을 시작했어요' : '여행 정보를 바꿨어요',
    );
  }

  /// 나라 칩. 모서리 4, 고른 칩은 강조 테두리·배경으로 구분하고, 여러 나라일 때 처음 고른
  /// 나라에 작은 "기본"을 붙인다.
  Widget _countryChip(BuildContext context, TravelCountry c) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final selected = _countries.contains(c.code);
    final primary = _multi && _countries.first == c.code;
    return FilterChip(
      key: ValueKey('duty-free-country-${c.code}'),
      label: Text.rich(
        TextSpan(
          text: c.name,
          children: [
            if (primary)
              TextSpan(
                text: ' 기본',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.primary,
                ),
              ),
          ],
        ),
        semanticsLabel: primary ? '${c.name}, 기본 나라' : c.name,
      ),
      selected: selected,
      showCheckmark: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppTheme.cornerRadius)),
      ),
      side: BorderSide(
        color: selected ? colorScheme.primary : colorScheme.outline,
      ),
      selectedColor: colorScheme.primaryContainer,
      labelStyle: theme.textTheme.labelLarge?.copyWith(
        color: selected
            ? colorScheme.onPrimaryContainer
            : colorScheme.onSurface,
      ),
      onSelected: _saving ? null : (_) => _pickCountry(c.code),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hint = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final scheduleReturn = ScheduleReturn.find(
      ref.watch(scheduleProvider.select((s) => s.items)),
    );
    final scheduleDay = _dayOf(scheduleReturn);
    // 새 여행인데 일정의 귀국일이 이미 지났으면 이번 여행의 귀국일을 고르게 안내한다.
    final schedulePast =
        _isNew && scheduleDay != null && scheduleDay.isBefore(_today());
    // 국가 코드(KR)가 아니라 이름을 보인다(면세 화면 기준 줄과 같은 값).
    final country = ref.watch(dutyFreeRulesProvider).value?.countryName ?? '한국';
    final fromSchedule = _fromSchedule && scheduleDay != null;
    final manual = _manualDate;

    final manualButton = OutlinedButton.icon(
      key: const ValueKey('duty-free-return-date'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
      onPressed: _saving ? null : _pickDate,
      icon: const Icon(Icons.calendar_today_outlined, size: 18),
      label: Text(manual == null ? '날짜 고르기' : DutyFreeFormat.day(manual)),
    );

    return ScheduleSheetFrame(
      title: _isNew ? '여행 시작하기' : '여행 정보',
      banner: _failed
          ? const ScheduleFailureBanner(message: '저장하지 못했어요. 다시 시도해 주세요.')
          : null,
      rows: [
        ScheduleSheetRow(
          icon: Icons.flight_takeoff,
          label: '여행 나라',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in TravelCountry.all) _countryChip(context, c),
                ],
              ),
              CheckboxListTile(
                key: const ValueKey('duty-free-multi-country'),
                value: _multi,
                onChanged: _saving ? null : (v) => _setMulti(v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text('다른 나라도 들러요(선택)'),
              ),
              Text(
                _multi
                    ? '여러 나라를 고를 수 있어요. 처음 고른 나라의 통화가 기본이에요.'
                    : '현지 통화 환산과 입력 기본 통화에 써요.',
                style: hint,
              ),
            ],
          ),
        ),
        ScheduleSheetRow(
          icon: Icons.event_available,
          label: '귀국일',
          child: scheduleReturn == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '일정에 귀국 일정이 없어요. 일정 화면에서 귀국 일정을 추가하면 여기와 이어져요.',
                      style: hint,
                    ),
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerLeft, child: manualButton),
                  ],
                )
              : RadioGroup<bool>(
                  groupValue: fromSchedule,
                  onChanged: (v) {
                    if (_saving || v == null) return;
                    setState(() => _fromSchedule = v);
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (schedulePast)
                        Text(
                          '일정의 귀국일(${DutyFreeFormat.monthDay(scheduleDay)})이 '
                          '이미 지났어요. 이번 여행의 귀국일을 골라 주세요.',
                          key: const ValueKey('duty-free-return-schedule-past'),
                          style: hint,
                        ),
                      RadioListTile<bool>(
                        key: const ValueKey('duty-free-return-schedule'),
                        value: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('일정에서 가져오기'),
                        subtitle: Text(
                          '${scheduleReturn.title} · ${DutyFreeFormat.day(scheduleDay!)}. '
                          '일정을 바꾸면 여기도 따라 바뀌어요.',
                        ),
                      ),
                      RadioListTile<bool>(
                        key: const ValueKey('duty-free-return-manual'),
                        value: false,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('직접 고르기'),
                      ),
                      if (!fromSchedule)
                        Padding(
                          // RadioListTile 제목(라디오 40 + 간격 16)과 줄을 맞춘다.
                          padding: const EdgeInsets.only(left: 56),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: manualButton,
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        ScheduleSheetRow(
          icon: Icons.flight_land,
          label: '입국 국가',
          child: Text('$country (지금은 한국 입국 기준만)'),
        ),
        ScheduleSheetRow(
          icon: Icons.person_outline,
          label: '출생 연도',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScheduleFieldLabel(
                label: '출생 연도(선택)',
                child: TextField(
                  key: const ValueKey('duty-free-birth-year'),
                  controller: _birthYear,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  decoration: InputDecoration(
                    hintText: '예: 2001',
                    suffixText: '년',
                    errorText: _birthYearError
                        ? '1900년부터 올해 사이의 연도를 넣어 주세요'
                        : null,
                    errorMaxLines: 2,
                  ),
                  onChanged: (_) {
                    if (_birthYearError) {
                      setState(() => _birthYearError = false);
                    }
                  },
                ),
              ),
              const SizedBox(height: 4),
              // 예전 답을 다시 물어야 하는 안내는 일반 설명과 구분해 주의색으로 먼저 보인다.
              if (_legacyAge) ...[
                Text(
                  '나이 기준이 "입국한 해 − 출생 연도"로 바뀌어 예전에 고른 나이는 쓰지 않아요. '
                  '출생 연도를 넣어 주세요.',
                  key: const ValueKey('duty-free-birth-year-legacy'),
                  style: hint?.copyWith(color: colorScheme.warning),
                ),
                const SizedBox(height: 4),
              ],
              Text(
                '주류·담배 나이 기준(입국한 해 − 출생 연도가 19 이상)에만 써요. '
                '비워 두면 주류·담배는 판정하지 않아요. 이 기기에만 저장해요.',
                style: hint,
              ),
            ],
          ),
        ),
      ],
      footer: [
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          key: const ValueKey('duty-free-travel-save'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: _saving ? null : () => _save(scheduleDay),
          child: Text(_isNew ? '여행 시작' : '저장'),
        ),
      ],
    );
  }
}
