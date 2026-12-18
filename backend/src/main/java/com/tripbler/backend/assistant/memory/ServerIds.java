package com.tripbler.backend.assistant.memory;

import java.security.SecureRandom;
import java.util.Base64;

/** 서버가 만드는 ID(대화, 대기 작업, 선택지, 실행 지시, 결과 목록). 추측할 수 없고 64자 이하다. */
public final class ServerIds {

    private static final SecureRandom RANDOM = new SecureRandom();

    private ServerIds() {
    }

    /** 접두사 + 128비트 난수(base64url 22자). */
    public static String newId(String prefix) {
        byte[] bytes = new byte[16];
        RANDOM.nextBytes(bytes);
        return prefix + Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }
}
