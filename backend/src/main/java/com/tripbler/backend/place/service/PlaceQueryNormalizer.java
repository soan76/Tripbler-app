package com.tripbler.backend.place.service;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;

/**
 * 장소 검색어 검증. 검색 API(PlaceController)와 AI 집사의 장소 도구가 함께 쓴다.
 * 앞뒤 공백류를 지운 뒤 1~100자(코드 포인트)인지 확인하고, 아니면 400 INVALID_REQUEST다.
 */
public final class PlaceQueryNormalizer {

    public static final int QUERY_MAX_LENGTH = 100;

    static final String QUERY_MESSAGE =
        "검색어는 공백을 제외하고 1~100자여야 합니다.";

    // 유니코드 태그 문자 범위(지역 깃발 이모지에 쓰임). 검색어 앞뒤 정리에서 지우지 않는다.
    private static final int TAG_CHARACTER_FIRST = 0xE0020;
    private static final int TAG_CHARACTER_LAST = 0xE007F;

    private PlaceQueryNormalizer() {
    }

    // 앞뒤 공백류(isQueryEdgeBlank)를 제거한 뒤 1~100자인지 확인한다.
    // 길이는 문자(코드 포인트) 수로 센다.
    public static String normalize(String query) {
        String normalized = trimQueryEdgeBlanks(query == null ? "" : query);
        int length = normalized.codePointCount(0, normalized.length());

        if (length < 1 || length > QUERY_MAX_LENGTH) {
            throw new BusinessException(
                ErrorCode.INVALID_REQUEST,
                QUERY_MESSAGE
            );
        }

        return normalized;
    }

    // 앞뒤에서 공백류만 지운다. 가운데 문자(이모지 ZWJ 시퀀스 등)는 건드리지 않는다.
    // 정규식 대신 앞뒤에서 한 번씩 훑어 입력 길이에 비례하는 시간으로 처리한다.
    private static String trimQueryEdgeBlanks(String query) {
        int start = 0;
        int end = query.length();

        while (start < end) {
            int codePoint = query.codePointAt(start);
            if (!isQueryEdgeBlank(codePoint)) {
                break;
            }
            start += Character.charCount(codePoint);
        }

        while (end > start) {
            int codePoint = query.codePointBefore(end);
            if (!isQueryEdgeBlank(codePoint)) {
                break;
            }
            end -= Character.charCount(codePoint);
        }

        return query.substring(start, end);
    }

    // Java 공백(Character.isWhitespace), 유니코드 구분자(Z*: NBSP U+00A0, U+3000 등),
    // 서식 문자(Cf: U+200B, U+FEFF 등).
    // 단, 태그 문자(U+E0020~U+E007F)는 지역 깃발 이모지(🏴 + 태그 + 태그 끝)의 일부라
    // 서식 문자여도 지우지 않는다.
    private static boolean isQueryEdgeBlank(int codePoint) {
        if (Character.isWhitespace(codePoint) || Character.isSpaceChar(codePoint)) {
            return true;
        }
        if (codePoint >= TAG_CHARACTER_FIRST && codePoint <= TAG_CHARACTER_LAST) {
            return false;
        }
        return Character.getType(codePoint) == Character.FORMAT;
    }
}
