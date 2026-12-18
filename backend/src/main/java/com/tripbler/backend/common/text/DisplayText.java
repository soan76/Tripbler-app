package com.tripbler.backend.common.text;

import java.util.Set;

/**
 * 화면에 그대로 보일 문자열(집사 템플릿 값·LLM 답변, 장소 이름·주소 등 외부 서비스 문자열)을 정리한다. 글자 순서를 뒤집거나 내용을 숨기는 문자를 지운다
 * (계약: docs/assistant-api/results.md 6절).
 *
 * <ul>
 *   <li>줄바꿈: CRLF·CR·줄 구분자(U+2028)·문단 구분자(U+2029)는 {@code \n}으로 바꾸고 남긴다.</li>
 *   <li>다른 제어 문자(Cc, 탭 포함)는 공백으로 바꾼다.</li>
 *   <li>서식 문자(Cf: 양방향 제어, 폭 없는 공백, BOM, 단어 결합자, 태그 문자 등)와 짝 없는 서로게이트는 지운다.</li>
 *   <li>예외로 남기는 Cf: 이모지 조합에 쓰는 ZWJ(U+200D), 페르시아어 등 표기에 쓰는 ZWNJ(U+200C),
 *       RGI 지역 깃발 3종(잉글랜드 gbeng·스코틀랜드 gbsct·웨일스 gbwls: 깃발 U+1F3F4 바로 뒤의 태그 글자와
 *       종결 U+E007F). 그 밖의 태그 문자는 형식이 맞아도 모두 지운다(숨은 글 차단, 깃발은 남김).</li>
 *   <li>{@link #cleanKeepingDirectionMarks}는 번역문용으로 LRM(U+200E)·RLM(U+200F)·ALM(U+061C)도 남긴다.
 *       내장·재정의·격리 제어(U+202A–U+202E, U+2066–U+2069)는 그대로 지운다.</li>
 *   <li>앞뒤 공백을 지운다.</li>
 * </ul>
 */
public final class DisplayText {

    private static final int ZWNJ = 0x200C;
    private static final int ZWJ = 0x200D;
    private static final int LRM = 0x200E;
    private static final int RLM = 0x200F;
    private static final int ALM = 0x061C;
    private static final int BLACK_FLAG = 0x1F3F4;
    private static final int TAG_DIGIT_FIRST = 0xE0030;
    private static final int TAG_DIGIT_LAST = 0xE0039;
    private static final int TAG_LOWER_FIRST = 0xE0061;
    private static final int TAG_LOWER_LAST = 0xE007A;
    private static final int TAG_CANCEL = 0xE007F;
    private static final int TAG_SPEC_MAX = 6;
    private static final int TAG_BASE = 0xE0000;

    // 표시할 수 있는(RGI) 태그 시퀀스 깃발. 형식만 맞는 다른 시퀀스는 숨은 글 통로가 되므로 받지 않는다.
    private static final Set<String> RGI_TAG_FLAGS = Set.of("gbeng", "gbsct", "gbwls");

    private DisplayText() {
    }

    /** 정리한 문자열. {@code null}은 {@code null}로 돌려준다. 결과가 빈 문자열일 수 있다. */
    public static String clean(String value) {
        return clean(value, false);
    }

    /** {@link #clean}과 같되 LRM·RLM·ALM을 남긴다(아랍어·히브리어 번역문의 숫자·문장부호 배치 유지). */
    public static String cleanKeepingDirectionMarks(String value) {
        return clean(value, true);
    }

    private static String clean(String value, boolean keepDirectionMarks) {
        if (value == null) {
            return null;
        }
        StringBuilder out = new StringBuilder(value.length());
        int index = 0;
        while (index < value.length()) {
            int codePoint = value.codePointAt(index);
            index += Character.charCount(codePoint);
            if (codePoint == '\r') {
                if (index < value.length() && value.charAt(index) == '\n') {
                    index++;
                }
                codePoint = '\n';
            }
            if (codePoint == BLACK_FLAG) {
                out.appendCodePoint(codePoint);
                int end = tagSequenceEnd(value, index);
                out.append(value, index, end);
                index = end;
                continue;
            }
            int kept = keep(codePoint, keepDirectionMarks);
            if (kept >= 0) {
                out.appendCodePoint(kept);
            }
        }
        return out.toString().strip();
    }

    /**
     * {@code start}(깃발 바로 뒤)부터 RGI 태그 시퀀스({@link #RGI_TAG_FLAGS} + 종결)가 있으면 그 끝 위치,
     * 없으면 {@code start}. 맞지 않는 태그 문자는 돌려준 위치 이후에 일반 정리 규칙으로 지워진다.
     */
    private static int tagSequenceEnd(String value, int start) {
        int index = start;
        StringBuilder spec = new StringBuilder(TAG_SPEC_MAX);
        while (index < value.length()) {
            int codePoint = value.codePointAt(index);
            index += Character.charCount(codePoint);
            if (codePoint == TAG_CANCEL) {
                return RGI_TAG_FLAGS.contains(spec.toString()) ? index : start;
            }
            if (!isTagSpec(codePoint) || spec.length() >= TAG_SPEC_MAX) {
                return start;
            }
            spec.append((char) (codePoint - TAG_BASE));
        }
        return start;
    }

    private static boolean isTagSpec(int codePoint) {
        return (codePoint >= TAG_DIGIT_FIRST && codePoint <= TAG_DIGIT_LAST)
            || (codePoint >= TAG_LOWER_FIRST && codePoint <= TAG_LOWER_LAST);
    }

    /** 남길 코드 포인트(바꾼 값 포함). 지우면 -1. */
    private static int keep(int codePoint, boolean keepDirectionMarks) {
        if (codePoint == '\n') {
            return codePoint;
        }
        switch (Character.getType(codePoint)) {
            case Character.CONTROL:
                return ' ';
            case Character.LINE_SEPARATOR:
            case Character.PARAGRAPH_SEPARATOR:
                return '\n';
            case Character.SURROGATE:
                return -1;
            case Character.FORMAT:
                return keptFormat(codePoint, keepDirectionMarks) ? codePoint : -1;
            default:
                return codePoint;
        }
    }

    private static boolean keptFormat(int codePoint, boolean keepDirectionMarks) {
        if (codePoint == ZWJ || codePoint == ZWNJ) {
            return true;
        }
        return keepDirectionMarks && (codePoint == LRM || codePoint == RLM || codePoint == ALM);
    }
}
