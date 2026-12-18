package com.tripbler.backend.assistant.intent;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

// 답변을 800자(코드 포인트)로 자른 자리가 깃발 태그 시퀀스 중간이어도 남은 태그를 지운다.
class AnswerWriterCleanTest {

    private static final String FLAG = new String(Character.toChars(0x1F3F4));
    private static final String CANCEL = new String(Character.toChars(0xE007F));

    private static String tags(String ascii) {
        StringBuilder out = new StringBuilder();
        ascii.chars().forEach(c -> out.appendCodePoint(0xE0000 + c));
        return out.toString();
    }

    @Test
    void 자른_자리가_태그_시퀀스_중간이면_태그를_지운다() {
        // 799자 + 깃발 = 800코드 포인트. 뒤의 태그는 자르기 전엔 정상 시퀀스였다.
        String answer = "가".repeat(799) + FLAG + tags("gbeng") + CANCEL;

        assertThat(AnswerWriter.clean(answer)).isEqualTo("가".repeat(799) + FLAG);
    }

    @Test
    void 자른_자리가_시퀀스_중간이_아니면_그대로_자른다() {
        assertThat(AnswerWriter.clean("가".repeat(900))).isEqualTo("가".repeat(800));
    }
}
