package com.tripbler.backend.schedule.controller;

import java.io.IOException;
import java.io.InputStream;

import jakarta.servlet.ReadListener;
import jakarta.servlet.ServletInputStream;

// 본문 읽기 테스트용 스트림. 느린 소켓을 흉내 낸다(N1 본문 읽기 시간 상한).
final class TestBodyStreams {

    private TestBodyStreams() {
    }

    // DelegatingServletInputStream은 read()만 넘겨 배열 읽기가 끝까지 막히므로, 실제 Tomcat처럼 배열 읽기도 넘긴다.
    static ServletInputStream servletStream(InputStream input) {
        return new ServletInputStream() {
            @Override
            public int read() throws IOException {
                return input.read();
            }

            @Override
            public int read(byte[] buffer, int offset, int length) throws IOException {
                return input.read(buffer, offset, length);
            }

            @Override
            public boolean isFinished() {
                return false;
            }

            @Override
            public boolean isReady() {
                return true;
            }

            @Override
            public void setReadListener(ReadListener listener) {
                throw new UnsupportedOperationException();
            }
        };
    }

    // 읽기 한 번마다 beforeEachByte를 부른 뒤 content를 1바이트씩 주는 본문.
    static InputStream oneByteAtATime(byte[] content, Runnable beforeEachByte) {
        return new InputStream() {
            private int position;

            @Override
            public int read() {
                if (position >= content.length) {
                    return -1;
                }
                beforeEachByte.run();
                return content[position++] & 0xff;
            }

            @Override
            public int read(byte[] buffer, int offset, int length) {
                if (length == 0) {
                    return 0;
                }
                int value = read();
                if (value < 0) {
                    return -1;
                }
                buffer[offset] = (byte) value;
                return 1;
            }
        };
    }
}
