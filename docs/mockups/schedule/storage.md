# 기기 저장 형식

[← 일정 화면과 일정 추가·저장](../schedule.md)

## 4. 데이터

```text
ScheduleItem
  id            String   (생성 시각 기반 고유값)
  title         String   (1~50자)
  startsAt      DateTime (날짜 + 시·분, 1분 단위, 시계 시각. 오프셋 없이 저장)
  timeZoneId    String?  (시간대 ID, 예: Europe/Paris. 없으면 기기 시간대를 따름. 설계, 미구현)
  place         ScheduledPlace?   name, address?, latitude?, longitude?, placeId?
  alarm         ScheduleAlarm     none | atStart | before(minutes: 5|10|30|60)
  alarmMode     sound | vibration (생략하면 sound, 앱 저장 구현 완료)
  alarmStatus   scheduled | off | denied | failed | passed   (denied = 권한이 없어 미예약, 3-3. 구현은 저장하지 않고 메모리에만 둠)
  memo          String   (0~500자)
  isReturn      bool     (귀국 일정, 전체에서 하나만)
  createdAt     DateTime
```

- 순서: 사용자가 끌어 바꾼 순서는 JSON 목록의 순서로 저장한다(날짜·시간과 따로). 처음 저장·새 일정 넣기 규칙은 [2-2](screens.md) "순서 바꾸기"를 따른다. 지금 앱 구현은 읽을 때 시간순으로 정렬하므로, 순서 바꾸기를 넣을 때 이 정렬을 함께 바꿔야 한다(목업만, 앱 미구현).
- 저장: `shared_preferences`의 한 키 `schedule.items.v1`에 JSON 목록. 버전 번호를 두어 나중에 형식을 바꿀 수 있게 한다. 읽을 때 형식이 틀린 항목은 버리고 나머지는 살린다(지금 `LocalStorageService`처럼 안전하게 파싱).
- 다음 저장이 덮어쓰면 잃을 저장값은 원래 문자열을 백업한다. 대상은 해석하지 못한 값(JSON 깨짐, 다른 버전, 목록 아님), 일부 항목을 버린 값, 살린 항목의 값이 바뀐 값(제목·메모 잘림, 제목 앞뒤 공백 제거, 모르는 필드, 읽지 못한 장소 필드)이다. 키 순서, 정수/실수 좌표, null 필드, 생략한 메모·알림 기본값, 같은 시각의 다른 날짜 표기는 바뀐 것으로 보지 않는다.
- 백업은 `schedule.items.v1.backups` 한 키에 `[{"savedAt": ISO 시각, "raw": 원래 문자열}]`(오래된 것부터)로 최근 3개까지 둔다. 같은 문자열은 다시 넣지 않고, 넘치면 가장 오래된 것부터 지운다. 백업을 쓰지 못하면 불러오기 실패로 두어 추가를 막는다(다시 시도 가능). 개발 중에 쓰던 단일 키 `schedule.items.v1.backup`은 읽지도 지우지도 않는다. 이 원본 보존은 내부 안전장치이며 새 여행 그룹 UI에서는 별도 백업 메뉴를 제공하지 않는다.
- **백업 목록 자체가 깨졌을 때**: 읽지 못한 부분이 있으면 다음 쓰기 전에 원래 문자열을 `schedule.items.v1.backups.damaged`(같은 값은 한 번만)에 남기고, 남기지 못하면 목록을 쓰지 않는다(앱 구현 2026-11-28).
- 제목·메모 길이는 입력칸과 같이 글자(grapheme) 단위로 센다. 읽을 때 한도를 넘은 값은 버리지 않고 글자 기준으로 잘라 살린다(원본은 위 백업에 남는다).
- 시각은 시계 시각(오프셋 없는 `startsAt`)과 시간대 ID(`timeZoneId`)로 저장한다([3-4](time-zone.md)). `timeZoneId`가 없는 예전 데이터는 지금처럼 기기 시간대를 따르므로 그대로 읽힌다. 기본값(없음)은 저장하지 않아, 백업의 "바뀐 값" 판단에서도 없는 것과 같게 본다. 앱이 모르는 시간대 ID를 읽으면 일정은 버리지 않고 기기 시간대로 다루되 원본은 백업 규칙대로 남긴다.
- 개인정보: 일정 제목·메모를 로그에 남기지 않는다.
