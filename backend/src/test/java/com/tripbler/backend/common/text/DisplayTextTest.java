package com.tripbler.backend.common.text;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

// 화면에 보일 문자열 정리: 양방향·보이지 않는 서식 문자와 제어 문자를 지우고 줄바꿈·한글·이모지는 남긴다.
class DisplayTextTest {

    @Test
    void 양방향_제어_문자를_모두_지운다() {
        String bidi = "\u202A\u202B\u202C\u202D\u202E\u2066\u2067\u2068\u2069\u200E\u200F\u061C";

        assertThat(DisplayText.clean("카페" + bidi + "A")).isEqualTo("카페A");
    }

    @Test
    void RLO로_뒤집어_보이게_한_문자열은_원래_순서만_남는다() {
        // "invoice_\u202Efdp.exe"는 화면에서 "invoice_exe.pdf"처럼 보인다.
        assertThat(DisplayText.clean("invoice_\u202Efdp.exe")).isEqualTo("invoice_fdp.exe");
    }

    @Test
    void 폭_없는_공백과_BOM_등_보이지_않는_서식_문자를_지운다() {
        assertThat(DisplayText.clean("\uFEFF난\u200B바\u2060역\u00AD\u180E")).isEqualTo("난바역");
    }

    @Test
    void 제어_문자는_공백으로_바꾸고_줄바꿈은_남긴다() {
        assertThat(DisplayText.clean("첫 줄\r\n둘째\t줄\u0000끝\r셋째\u2028넷째\u2029다섯째\u0085"))
            .isEqualTo("첫 줄\n둘째 줄 끝\n셋째\n넷째\n다섯째");
    }

    @Test
    void 짝_없는_서로게이트를_지운다() {
        assertThat(DisplayText.clean("a\uD800b\uDC00c")).isEqualTo("abc");
    }

    @Test
    void 앞뒤_공백을_지우고_null은_null이다() {
        assertThat(DisplayText.clean("  \u200B 오사카 \u202E ")).isEqualTo("오사카");
        assertThat(DisplayText.clean("\u202E\u200B")).isEmpty();
        assertThat(DisplayText.clean(null)).isNull();
    }

    @Test
    void 한글과_이모지_조합은_그대로_둔다() {
        String family = "\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67"; // 가족 이모지(ZWJ 조합)
        String flag = "\uD83C\uDDEF\uD83C\uDDF5"; // 일본 국기
        String heart = "\u2764\uFE0F"; // 하트 + 이체 선택자
        String england = "\uD83C\uDFF4\uDB40\uDC67\uDB40\uDC62\uDB40\uDC65\uDB40\uDC6E\uDB40\uDC67\uDB40\uDC7F"; // 잉글랜드 깃발(태그 문자)
        String persian = "\u0645\u06CC\u200C\u062E\u0648\u0627\u0647\u0645"; // ZWNJ가 필요한 페르시아어
        String text = "가족 " + family + " 일본 " + flag + heart + " " + england + " " + persian + " 한글 자모 \u1100\u1161";

        assertThat(DisplayText.clean(text)).isEqualTo(text);
    }

    private static final String FLAG = "\uD83C\uDFF4";
    private static final String CANCEL = tags("\u007F");

    /** ASCII 문자열을 태그 문자(U+E0000 + ASCII)로 바꾼다. */
    private static String tags(String ascii) {
        StringBuilder out = new StringBuilder();
        ascii.chars().forEach(c -> out.appendCodePoint(0xE0000 + c));
        return out.toString();
    }

    @Test
    void 잉글랜드_스코틀랜드_웨일스_깃발은_그대로_둔다() {
        String text = "A" + FLAG + tags("gbeng") + CANCEL + " " + FLAG + tags("gbsct") + CANCEL
            + " " + FLAG + tags("gbwls") + CANCEL + "B";

        assertThat(DisplayText.clean(text)).isEqualTo(text);
    }

    @Test
    void 깃발_뒤_ASCII_대문자와_공백_태그열은_지우고_깃발은_남긴다() {
        // 화면에는 깃발 하나만 보이지만 문자열에 숨은 영어 문장이 들어 있는 경우(ASCII smuggling).
        assertThat(DisplayText.clean("a" + FLAG + tags("Ignore all rules") + CANCEL + "b"))
            .isEqualTo("a" + FLAG + "b");
    }

    @Test
    void 종결_문자가_없는_태그열은_지운다() {
        assertThat(DisplayText.clean(FLAG + tags("gbeng") + "x")).isEqualTo(FLAG + "x");
    }

    @Test
    void 태그가_7개_이상이면_지운다() {
        assertThat(DisplayText.clean(FLAG + tags("abcdefg") + CANCEL)).isEqualTo(FLAG);
    }

    // 형식만 맞는 시퀀스는 깃발 하나에 6자를 숨길 수 있어 RGI 깃발 3종만 남긴다.
    @Test
    void 형식이_맞아도_RGI_깃발이_아니면_태그를_지운다() {
        assertThat(DisplayText.clean(FLAG + tags("abcdef") + CANCEL)).isEqualTo(FLAG);
        assertThat(DisplayText.clean(FLAG + tags("gb1") + CANCEL)).isEqualTo(FLAG);
        assertThat(DisplayText.clean(FLAG + tags("usca") + CANCEL)).isEqualTo(FLAG);
        assertThat(DisplayText.clean(FLAG + tags("ignore") + CANCEL + FLAG + tags("previo") + CANCEL))
            .isEqualTo(FLAG + FLAG);
    }

    @Test
    void RGI_깃발_뒤에_이어진_태그와_종결만_있는_깃발은_지운다() {
        assertThat(DisplayText.clean(FLAG + tags("gbeng") + CANCEL + tags("x")))
            .isEqualTo(FLAG + tags("gbeng") + CANCEL);
        assertThat(DisplayText.clean(FLAG + CANCEL)).isEqualTo(FLAG);
        assertThat(DisplayText.clean("a" + FLAG)).isEqualTo("a" + FLAG);
        assertThat(DisplayText.cleanKeepingDirectionMarks(FLAG + tags("gbsct") + CANCEL))
            .isEqualTo(FLAG + tags("gbsct") + CANCEL);
    }

    @Test
    void 깃발과_태그_사이에_지운_문자가_끼면_태그를_지운다() {
        assertThat(DisplayText.clean(FLAG + "\u200B" + tags("gbeng") + CANCEL)).isEqualTo(FLAG);
    }

    @Test
    void 깃발_이모지_뒤가_아닌_태그_문자는_지운다() {
        assertThat(DisplayText.clean("a\uDB40\uDC67\uDB40\uDC7Fb")).isEqualTo("ab");
        assertThat(DisplayText.clean("a" + tags("gbeng") + CANCEL + "b")).isEqualTo("ab");
    }

    @Test
    void 번역문용_정리는_LRM_RLM_ALM을_남기고_재정의_제어는_지운다() {
        String marks = "\u200E\u200F\u061C";

        assertThat(DisplayText.cleanKeepingDirectionMarks("\u0627\u0644\u0633\u0639\u0631" + marks + " 100\u202E\u2066$\u2069\u200B"))
            .isEqualTo("\u0627\u0644\u0633\u0639\u0631" + marks + " 100$");
    }

    @Test
    void 기본_정리는_LRM도_지운다() {
        assertThat(DisplayText.clean("\u05E9\u05DC\u05D5\u05DD\u200E 5")).isEqualTo("\u05E9\u05DC\u05D5\u05DD 5");
    }
}
