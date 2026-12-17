package com.tripbler.backend.place.client;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.TimeZone;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;

import com.tripbler.backend.place.dto.GoogleNearbySearchResponse.OpeningHours;
import com.tripbler.backend.place.dto.GoogleNearbySearchResponse.OpeningHours.Date;
import com.tripbler.backend.place.dto.GoogleNearbySearchResponse.OpeningHours.Period;
import com.tripbler.backend.place.dto.GoogleNearbySearchResponse.OpeningHours.Point;
import com.tripbler.backend.place.dto.OpeningHoursResponse;
import com.tripbler.backend.place.dto.OpeningHoursResponse.LocalTimePoint;
import com.tripbler.backend.place.dto.OpeningHoursResponse.Status;

// 시각은 모두 장소 현지 시간으로 적는다. 2026-12-16은 수요일이다.
class OpeningHoursCalculatorTest {

    private static final String TOKYO = "Asia/Tokyo";

    // ----- 일반 영업 -----

    @Test
    void 영업_중이면_종료_시각과_유효_시간을_준다() {
        var result = calculate(
            TOKYO, "2026-12-16T21:00", true, "2026-12-16T22:00", null,
            period("2026-12-16T11:00", "2026-12-16T22:00"),
            period("2026-12-17T11:00", "2026-12-17T22:00")
        );

        assertResult(
            result, Status.OPEN,
            at("2026-12-16", "22:00", 0), null, at("2026-12-16", "22:00", 0), 3600L
        );
        assertEquals(TOKYO, result.timeZoneId());
    }

    @Test
    void 자정_종료는_다음_날_0시다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T23:00", true, "2026-12-17T00:00", null,
                period("2026-12-16T11:00", "2026-12-17T00:00")
            ),
            Status.OPEN,
            at("2026-12-17", "00:00", 1), null, at("2026-12-17", "00:00", 1), 3600L
        );
    }

    @Test
    void 시작_전과_영업_종료_뒤에는_다음_시작_시각만_준다() {
        Period today = period("2026-12-16T11:00", "2026-12-16T22:00");
        Period tomorrow = period("2026-12-17T11:00", "2026-12-17T22:00");

        assertResult(
            calculate(
                TOKYO, "2026-12-16T10:00", false, null, "2026-12-16T11:00", today, tomorrow
            ),
            Status.CLOSED, null, at("2026-12-16", "11:00", 0), null, 3600L
        );
        // 현지 자정에 "내일"이 "오늘"로 바뀌므로 자정까지만 쓴다.
        assertResult(
            calculate(
                TOKYO, "2026-12-16T22:00", false, null, "2026-12-17T11:00", today, tomorrow
            ),
            Status.CLOSED, null, at("2026-12-17", "11:00", 1), null, 7200L
        );
    }

    @Test
    void 휴무일에는_며칠_뒤의_시작_시각을_준다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T12:00", false, null, "2026-12-19T11:00",
                period("2026-12-19T11:00", "2026-12-19T22:00")
            ),
            Status.CLOSED, null, at("2026-12-19", "11:00", 3), null, 12 * 3600L
        );
    }

    // ----- 브레이크 타임 -----

    private static final Period LUNCH = period("2026-12-16T11:00", "2026-12-16T15:00");
    private static final Period DINNER = period("2026-12-16T17:00", "2026-12-17T02:00");

    @Test
    void 브레이크_전에는_다시_여는_시각과_마지막_종료를_함께_준다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T13:30", true, "2026-12-16T15:00", null, LUNCH, DINNER
            ),
            Status.OPEN,
            at("2026-12-16", "15:00", 0),
            at("2026-12-16", "17:00", 0),
            at("2026-12-17", "02:00", 1),
            5400L
        );
    }

    @Test
    void 브레이크_중에는_다시_여는_시각과_마지막_종료를_준다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T16:00", false, null, "2026-12-16T17:00", LUNCH, DINNER
            ),
            Status.ON_BREAK, null,
            at("2026-12-16", "17:00", 0), at("2026-12-17", "02:00", 1), 3600L
        );
    }

    @Test
    void 브레이크가_끝난_뒤에는_마지막_종료만_남는다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T18:00", true, "2026-12-17T02:00", null, LUNCH, DINNER
            ),
            Status.OPEN,
            at("2026-12-17", "02:00", 1), null, at("2026-12-17", "02:00", 1), 6 * 3600L
        );
    }

    @Test
    void 하루에_브레이크가_두_번이면_바로_다음_시작과_하루의_마지막_종료를_준다() {
        Period morning = period("2026-12-16T08:00", "2026-12-16T10:00");
        Period lunch = period("2026-12-16T11:00", "2026-12-16T15:00");
        Period dinner = period("2026-12-16T17:00", "2026-12-16T22:00");

        assertResult(
            calculate(
                TOKYO, "2026-12-16T09:00", true, "2026-12-16T10:00", null,
                // 순서가 섞여 와도 시각 순으로 본다.
                dinner, morning, lunch
            ),
            Status.OPEN,
            at("2026-12-16", "10:00", 0),
            at("2026-12-16", "11:00", 0),
            at("2026-12-16", "22:00", 0),
            3600L
        );
        assertResult(
            calculate(
                TOKYO, "2026-12-16T16:00", false, null, "2026-12-16T17:00",
                morning, lunch, dinner
            ),
            Status.ON_BREAK, null,
            at("2026-12-16", "17:00", 0), at("2026-12-16", "22:00", 0), 3600L
        );
    }

    // ----- 자정 이후 영업 -----

    @Test
    void 새벽에는_어제_시작한_영업의_종료_시각을_오늘로_준다() {
        // Google은 오늘 0시부터 주므로 어제 시작한 구간은 앞이 잘려서 온다.
        assertResult(
            calculate(
                TOKYO, "2026-12-16T01:00", true, "2026-12-16T02:00", null,
                truncatedStart("2026-12-16T00:00", "2026-12-16T02:00"), DINNER
            ),
            Status.OPEN,
            at("2026-12-16", "02:00", 0), null, at("2026-12-16", "02:00", 0), 3600L
        );
    }

    @Test
    void 새벽에_닫고_저녁에_여는_사이는_브레이크가_아니라_영업_종료다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T03:00", false, null, "2026-12-16T17:00",
                truncatedStart("2026-12-16T00:00", "2026-12-16T02:00"), DINNER
            ),
            Status.CLOSED, null, at("2026-12-16", "17:00", 0), null, 14 * 3600L
        );
    }

    @Test
    void 자정에서_나뉜_구간은_이어진_영업으로_합친다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T23:00", true, "2026-12-17T00:00", null,
                period("2026-12-16T17:00", "2026-12-17T00:00"),
                period("2026-12-17T00:00", "2026-12-17T02:00")
            ),
            Status.OPEN,
            at("2026-12-17", "02:00", 1), null, at("2026-12-17", "02:00", 1), 3600L
        );
    }

    // ----- 24시간 영업 -----

    @Test
    void 종료가_없는_구간_하나면_24시간_영업이다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T21:00", true, null, null,
                new Period(new Point(null, 0, 0, null), null)
            ),
            Status.OPEN_24_HOURS, null, null, null, 3 * 3600L
        );
    }

    @Test
    void 날짜와_종료가_없는_구간은_0시_시작이_아니면_24시간_영업으로_보지_않는다() {
        for (Point open : List.of(
            new Point(null, 17, 0, null),
            new Point(null, 0, 30, null),
            new Point(null, null, null, null)
        )) {
            assertResult(
                calculate(
                    TOKYO, "2026-12-16T21:00", true, null, null, new Period(open, null)
                ),
                Status.OPEN, null, null, null, null
            );
        }
    }

    @Test
    void 잘린_구간_하나가_7일을_덮으면_24시간_영업이다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T21:00", true, null, null,
                new Period(
                    point("2026-12-16T00:00", true), point("2026-12-22T23:59", true)
                )
            ),
            Status.OPEN_24_HOURS, null, null, null, 3 * 3600L
        );
    }

    @Test
    void 매일_0시부터_24시까지면_다음_종료가_자정으로_와도_24시간_영업이다() {
        assertResult(
            calculate(TOKYO, "2026-12-16T21:00", true, "2026-12-17T00:00", null, fullDays(7)),
            Status.OPEN_24_HOURS, null, null, null, 3 * 3600L
        );
    }

    @Test
    void 일주일을_다_덮지_않으면_24시간_영업이_아니다() {
        assertResult(
            calculate(TOKYO, "2026-12-16T21:00", true, "2026-12-17T00:00", null, fullDays(6)),
            Status.OPEN,
            at("2026-12-22", "00:00", 6), null, at("2026-12-22", "00:00", 6), 3 * 3600L
        );
    }

    @Test
    void 종료_시각이_없다는_이유만으로_24시간_영업으로_보지_않는다() {
        assertResult(
            calculate(TOKYO, "2026-12-16T21:00", true, null, null),
            Status.OPEN, null, null, null, null
        );
    }

    @Test
    void 잘린_종료는_실제_종료_시각으로_쓰지_않는다() {
        Period current = new Period(
            point("2026-12-16T11:00", false), point("2026-12-22T23:59", true)
        );

        assertResult(
            calculate(TOKYO, "2026-12-16T21:00", true, "2026-12-22T23:59", null, current),
            Status.OPEN, null, null, null, null
        );
    }

    // ----- 시간대 -----

    @Test
    void 서버_시간대와_상관없이_장소_현지_시간으로_계산한다() {
        TimeZone original = TimeZone.getDefault();

        try {
            for (String serverZone : List.of("UTC", "Asia/Seoul", "Pacific/Honolulu")) {
                TimeZone.setDefault(TimeZone.getTimeZone(serverZone));

                assertResult(
                    calculate(
                        "America/New_York", "2026-12-16T21:00", true,
                        "2026-12-16T22:00", null,
                        period("2026-12-16T11:00", "2026-12-16T22:00")
                    ),
                    Status.OPEN,
                    at("2026-12-16", "22:00", 0), null, at("2026-12-16", "22:00", 0), 3600L
                );
            }
        } finally {
            TimeZone.setDefault(original);
        }
    }

    @Test
    void 서머타임이_시작하는_날은_실제로_흐르는_시간으로_유효_시간을_센다() {
        // 2026-03-08 02:00에 03:00으로 건너뛴다. 01:00부터 04:00까지는 2시간이다.
        assertResult(
            calculate(
                "America/New_York", "2026-03-08T01:00", true, "2026-03-08T04:00", null,
                truncatedStart("2026-03-08T00:00", "2026-03-08T04:00")
            ),
            Status.OPEN,
            at("2026-03-08", "04:00", 0), null, at("2026-03-08", "04:00", 0), 2 * 3600L
        );
    }

    @Test
    void 서머타임이_끝나는_날은_현지_자정까지_한_시간_더_센다() {
        // 2026-11-01 02:00에 01:00으로 되돌아간다. 00:00부터 자정까지 25시간이다.
        assertResult(
            calculate(
                "America/New_York", "2026-11-01T00:00", false, null, "2026-11-02T09:00",
                period("2026-11-02T09:00", "2026-11-02T18:00")
            ),
            Status.CLOSED, null, at("2026-11-02", "09:00", 1), null, 25 * 3600L
        );
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"", "Asia/Nowhere", "+09:00"})
    void 시간대가_없거나_잘못되면_영업_여부만_준다(String timeZoneId) {
        var open = calculator("2026-12-16T13:30", TOKYO).calculate(
            hours(TOKYO, true, "2026-12-16T15:00", null, LUNCH, DINNER), timeZoneId
        );
        var closed = calculator("2026-12-16T16:00", TOKYO).calculate(
            hours(TOKYO, false, null, "2026-12-16T17:00", LUNCH, DINNER), timeZoneId
        );

        assertResult(open, Status.OPEN, null, null, null, null);
        assertResult(closed, Status.CLOSED, null, null, null, null);
        assertNull(open.timeZoneId());
    }

    // ----- 정보 부족 -----

    @Test
    void 영업_여부를_모르면_구간이_있어도_unknown이다() {
        assertResult(
            calculator("2026-12-16T13:30", TOKYO).calculate(null, TOKYO),
            Status.UNKNOWN, null, null, null, null
        );
        assertResult(
            calculate(TOKYO, "2026-12-16T13:30", null, "2026-12-16T15:00", null, LUNCH),
            Status.UNKNOWN, null, null, null, null
        );
    }

    @Test
    void 영업_중인데_다음_종료가_없으면_구간으로_채우지_않는다() {
        assertResult(
            calculate(TOKYO, "2026-12-16T13:30", true, null, null, LUNCH, DINNER),
            Status.OPEN, null, null, null, null
        );
    }

    @Test
    void 영업_종료인데_다음_시작이_없으면_구간으로_채우지_않는다() {
        assertResult(
            calculate(TOKYO, "2026-12-16T16:00", false, null, null, LUNCH, DINNER),
            Status.CLOSED, null, null, null, null
        );
    }

    @Test
    void 구간이_없으면_다음_시각만_쓰고_마지막_종료는_모른다() {
        assertResult(
            calculate(TOKYO, "2026-12-16T13:30", true, "2026-12-16T15:00", null),
            Status.OPEN, at("2026-12-16", "15:00", 0), null, null, 5400L
        );
        assertResult(
            calculate(TOKYO, "2026-12-16T16:00", false, null, "2026-12-16T17:00"),
            Status.CLOSED, null, at("2026-12-16", "17:00", 0), null, 3600L
        );
    }

    @Test
    void 이미_지났거나_읽을_수_없는_시각은_쓰지_않는다() {
        assertResult(
            calculate(TOKYO, "2026-12-16T13:30", true, "2026-12-16T13:30", null),
            Status.OPEN, null, null, null, null
        );
        assertResult(
            calculator("2026-12-16T13:30", TOKYO).calculate(
                new OpeningHours(true, "내일", null, null), TOKYO
            ),
            Status.OPEN, null, null, null, null
        );
    }

    @Test
    void 구간을_하나라도_읽을_수_없으면_구간_전체를_쓰지_않는다() {
        List<Period> broken = new ArrayList<>(Arrays.asList(
            null,
            new Period(null, point("2026-12-16T22:00", false)),
            new Period(point("2026-12-16T17:00", false), null),
            // 분이 없다고 0분으로 보지 않는다.
            new Period(
                new Point(new Date(2026, 12, 16), 17, null, null),
                point("2026-12-16T22:00", false)
            ),
            new Period(
                new Point(new Date(2026, 2, 30), 17, 0, null),
                point("2026-12-16T22:00", false)
            ),
            // 종료가 시작보다 이르다.
            period("2026-12-16T22:00", "2026-12-16T17:00"),
            // 점심 구간과 겹친다.
            period("2026-12-16T14:00", "2026-12-16T22:00")
        ));

        for (Period period : broken) {
            assertResult(
                calculate(
                    TOKYO, "2026-12-16T13:30", true, "2026-12-16T15:00", null, LUNCH, period
                ),
                Status.OPEN, at("2026-12-16", "15:00", 0), null, null, 5400L
            );
        }
    }

    // ----- 모순 -----

    @Test
    void 영업_중인데_지금을_덮는_구간이_없으면_구간을_버린다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T16:00", true, "2026-12-16T16:30", null, LUNCH, DINNER
            ),
            Status.OPEN, at("2026-12-16", "16:30", 0), null, null, 1800L
        );
    }

    @Test
    void 다음_종료가_구간과_다르면_구간을_버린다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T13:30", true, "2026-12-16T14:30", null, LUNCH, DINNER
            ),
            Status.OPEN, at("2026-12-16", "14:30", 0), null, null, 3600L
        );
    }

    @Test
    void 영업_중에_온_다음_시작이_구간과_다르면_구간을_버린다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T13:30", true,
                "2026-12-16T15:00", "2026-12-16T18:00", LUNCH, DINNER
            ),
            Status.OPEN, at("2026-12-16", "15:00", 0), null, null, 5400L
        );
    }

    @Test
    void 영업_종료인데_구간과_맞지_않으면_브레이크로_보지_않는다() {
        // 구간상으로는 영업 중인 시각
        assertResult(
            calculate(
                TOKYO, "2026-12-16T13:30", false, null, "2026-12-16T17:00", LUNCH, DINNER
            ),
            Status.CLOSED, null, at("2026-12-16", "17:00", 0), null, 12600L
        );
        // 다음 시작이 구간과 다름
        assertResult(
            calculate(
                TOKYO, "2026-12-16T16:00", false, null, "2026-12-16T18:00", LUNCH, DINNER
            ),
            Status.CLOSED, null, at("2026-12-16", "18:00", 0), null, 7200L
        );
    }

    @Test
    void 종료가_없는_구간과_다음_종료가_함께_오면_다음_종료를_쓴다() {
        assertResult(
            calculate(
                TOKYO, "2026-12-16T21:00", true, "2026-12-16T22:00", null,
                new Period(new Point(null, 0, 0, null), null)
            ),
            Status.OPEN, at("2026-12-16", "22:00", 0), null, null, 3600L
        );
    }

    // ----- 도우미 -----

    private static OpeningHoursResponse calculate(
        String zone, String now, Boolean openNow,
        String nextClose, String nextOpen, Period... periods
    ) {
        return calculator(now, zone).calculate(
            hours(zone, openNow, nextClose, nextOpen, periods), zone
        );
    }

    private static OpeningHoursCalculator calculator(String now, String zone) {
        return new OpeningHoursCalculator(Clock.fixed(instant(now, zone), ZoneOffset.UTC));
    }

    private static OpeningHours hours(
        String zone, Boolean openNow, String nextClose, String nextOpen, Period... periods
    ) {
        return new OpeningHours(
            openNow,
            nextClose == null ? null : instant(nextClose, zone).toString(),
            nextOpen == null ? null : instant(nextOpen, zone).toString(),
            periods.length == 0 ? null : Arrays.asList(periods)
        );
    }

    private static Instant instant(String local, String zone) {
        return LocalDateTime.parse(local).atZone(ZoneId.of(zone)).toInstant();
    }

    private static Period period(String open, String close) {
        return new Period(point(open, false), point(close, false));
    }

    private static Period truncatedStart(String open, String close) {
        return new Period(point(open, true), point(close, false));
    }

    private static Period[] fullDays(int days) {
        Period[] periods = new Period[days];
        LocalDateTime start = LocalDateTime.parse("2026-12-16T00:00");

        for (int i = 0; i < days; i++) {
            periods[i] = period(
                start.plusDays(i).toString(), start.plusDays(i + 1).toString()
            );
        }

        return periods;
    }

    private static Point point(String local, boolean truncated) {
        LocalDateTime time = LocalDateTime.parse(local);

        return new Point(
            new Date(time.getYear(), time.getMonthValue(), time.getDayOfMonth()),
            time.getHour(),
            time.getMinute(),
            truncated ? true : null
        );
    }

    private static LocalTimePoint at(String date, String time, int dayOffset) {
        return new LocalTimePoint(date, time, dayOffset);
    }

    private static void assertResult(
        OpeningHoursResponse actual, Status status, LocalTimePoint nextCloseAt,
        LocalTimePoint nextOpenAt, LocalTimePoint lastCloseAt, Long validForSeconds
    ) {
        assertEquals(
            new OpeningHoursResponse(
                status, actual.timeZoneId(), nextCloseAt, nextOpenAt, lastCloseAt,
                validForSeconds
            ),
            actual
        );
    }
}
