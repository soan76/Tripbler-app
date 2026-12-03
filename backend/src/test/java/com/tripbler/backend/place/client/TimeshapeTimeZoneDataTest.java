package com.tripbler.backend.place.client;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.ZoneId;
import java.util.List;

import org.junit.jupiter.api.Test;

// 실제 경계 데이터(Timeshape 내장)로 대표 좌표를 확인한다. 외부 호출은 없다.
// 불러오기에 약 2초·힙 약 220MB를 쓰므로 한 테스트 안에서 한 번만 불러오고, 끝나면 참조를 놓는다.
// 데이터 버전을 올리면 이 테스트로 결과가 그대로인지 확인한다(docs/places-timezone-api.md).
class TimeshapeTimeZoneDataTest {

    @Test
    void 대표_좌표의_시간대와_바다_극지방() {
        TimeshapeTimeZoneClient client = new TimeshapeTimeZoneClient();

        assertEquals(List.of("Europe/Paris"), client.findTimeZoneIds(48.8606, 2.3376));
        assertEquals(List.of("Asia/Seoul"), client.findTimeZoneIds(37.5665, 126.978));
        assertEquals(List.of("America/New_York"), client.findTimeZoneIds(40.7128, -74.006));
        assertEquals(List.of("Australia/Sydney"), client.findTimeZoneIds(-33.8688, 151.2093));
        assertEquals(List.of("Asia/Kolkata"), client.findTimeZoneIds(28.6139, 77.209));

        // 바다·북극점은 해상 시간대만 나온다(서비스가 404로 바꾼다).
        assertEquals(List.of("Etc/GMT+9"), client.findTimeZoneIds(0, -140));
        assertEquals(List.of("Etc/GMT"), client.findTimeZoneIds(90, 0));
        // 날짜변경선 양쪽 끝도 오류 없이 조회된다.
        assertEquals(List.of("Etc/GMT-12"), client.findTimeZoneIds(0, 180));
        assertEquals(List.of("Etc/GMT+12"), client.findTimeZoneIds(0, -180));
        // 남극점은 남극 기지 시간대가 나온다.
        assertEquals(List.of("Antarctica/McMurdo"), client.findTimeZoneIds(-90, 0));

        // 결과 ID는 서버 JVM의 시간대 데이터베이스로 해석할 수 있어야 한다.
        for (String id : client.findTimeZoneIds(48.8606, 2.3376)) {
            assertTrue(ZoneId.getAvailableZoneIds().contains(id));
        }
    }
}
