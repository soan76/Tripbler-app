package com.tripbler.backend.place.client;

import java.util.List;

public interface TimeZoneClient {

    // 좌표가 속한 시간대 ID를 모두 이름순으로 돌려준다(경계가 겹치는 지역은 여러 개). 없으면 빈 목록.
    // 바다는 해상 시간대(Etc/GMT±N)가 나온다. 어느 것을 쓸지는 서비스가 정한다.
    // 데이터를 쓸 수 없으면 BusinessException(TIME_ZONE_UNAVAILABLE)을 던진다.
    List<String> findTimeZoneIds(double latitude, double longitude);
}
