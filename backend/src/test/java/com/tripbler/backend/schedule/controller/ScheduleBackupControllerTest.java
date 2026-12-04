package com.tripbler.backend.schedule.controller;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.io.ByteArrayInputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

import jakarta.servlet.ServletContext;
import jakarta.servlet.ServletInputStream;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.SmartRequestBuilder;

import com.tripbler.backend.common.config.SecurityConfig;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.GlobalExceptionHandler;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.security.CustomAccessDeniedHandler;
import com.tripbler.backend.common.security.CustomAuthenticationEntryPoint;
import com.tripbler.backend.schedule.dto.ScheduleBackupConsentResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateRequest;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupDetailResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupListResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupSummary;
import com.tripbler.backend.schedule.service.ScheduleBackupCreateSlots;
import com.tripbler.backend.schedule.service.ScheduleBackupPolicy;
import com.tripbler.backend.schedule.service.ScheduleBackupService;

// 실제 SecurityConfig로 로그인 필요 여부를 함께 확인한다. 본문 읽기(ScheduleBackupRequestReader)도 실제 빈이다.
// 느린 본문 테스트가 빨리 끝나도록 본문 읽기 상한을 짧게 둔다(다른 테스트 본문은 메모리에서 바로 읽힌다).
@WebMvcTest(controllers = ScheduleBackupController.class,
    properties = "schedule-backup.create.body-read-timeout-ms=" + ScheduleBackupControllerTest.READ_TIMEOUT_MS)
@Import({
    ScheduleBackupRequestReader.class,
    ScheduleBackupCreateSlots.class,
    GlobalExceptionHandler.class,
    SecurityConfig.class,
    CustomAuthenticationEntryPoint.class,
    CustomAccessDeniedHandler.class
})
class ScheduleBackupControllerTest {

    static final long READ_TIMEOUT_MS = 300;
    private static final String PATH = "/api/v1/schedule-backups";
    private static final UUID BACKUP_ID = UUID.fromString("4f0c2a6e-3b8d-4c1a-9e57-1f2d3c4b5a69");
    private static final UUID REQUEST_ID = UUID.fromString("8d3e1b2c-4a5f-4e6d-8c7b-9a0f1e2d3c4b");
    private static final ScheduleBackupSummary SUMMARY = new ScheduleBackupSummary(
        BACKUP_ID, Instant.parse("2026-12-03T10:00:00Z"), 2, 12, 1, 8123, "Android", null);

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ScheduleBackupCreateSlots createSlots;

    @MockitoBean
    private ScheduleBackupService service;

    @MockitoBean
    private JwtDecoder jwtDecoder;

    private static String body(String payload, String deviceLabel) {
        String escaped = payload.replace("\\", "\\\\").replace("\"", "\\\"");
        return "{\"requestId\":\"" + REQUEST_ID + "\",\"schemaVersion\":2,\"payload\":\"" + escaped + "\""
            + (deviceLabel == null ? "" : ",\"deviceLabel\":\"" + deviceLabel + "\"") + "}";
    }

    // 본문을 주어진 스트림으로 읽는 만들기 요청(MockMvc의 바이트 배열 본문 대신 느린 소켓을 흉내 낸다).
    private static SmartRequestBuilder streamingCreate(String subject, long contentLength, InputStream input) {
        return new SmartRequestBuilder() {
            @Override
            public MockHttpServletRequest buildRequest(ServletContext servletContext) {
                MockHttpServletRequest request = new MockHttpServletRequest(servletContext, "POST", PATH) {
                    @Override
                    public ServletInputStream getInputStream() {
                        return TestBodyStreams.servletStream(input);
                    }

                    @Override
                    public long getContentLengthLong() {
                        return contentLength;
                    }
                };
                request.setContentType(MediaType.APPLICATION_JSON_VALUE);
                return request;
            }

            @Override
            public MockHttpServletRequest postProcessRequest(MockHttpServletRequest request) {
                return jwt().jwt(j -> j.subject(subject)).postProcessRequest(request);
            }
        };
    }

    // 읽을 때마다 delayMillis(실제 시간) 뒤 1바이트를 주고 count바이트 뒤 끝나는 본문.
    private static InputStream tricklingBody(int count, long delayMillis) {
        return TestBodyStreams.oneByteAtATime(new byte[count], () -> {
            try {
                Thread.sleep(delayMillis);
            } catch (InterruptedException exception) {
                Thread.currentThread().interrupt();
            }
        });
    }

    @Test
    void 토큰이_없으면_401이고_처리하지_않는다() throws Exception {
        mockMvc.perform(get(PATH)).andExpect(status().isUnauthorized());
        mockMvc.perform(get(PATH + "/" + BACKUP_ID)).andExpect(status().isUnauthorized());
        mockMvc.perform(post(PATH).contentType(MediaType.APPLICATION_JSON).content(body("{}", null)))
            .andExpect(status().isUnauthorized());
        mockMvc.perform(put(PATH + "/consent").contentType(MediaType.APPLICATION_JSON).content("{\"consentVersion\":1}"))
            .andExpect(status().isUnauthorized());

        verifyNoInteractions(service);
    }

    @Test
    void 목록은_원문_없이_no_store로_답한다() throws Exception {
        when(service.list("7")).thenReturn(new ScheduleBackupListResponse(50, 524288, List.of(SUMMARY)));

        mockMvc.perform(get(PATH).with(jwt().jwt(j -> j.subject("7"))))
            .andExpect(status().isOk())
            .andExpect(header().string("Cache-Control", "no-store"))
            .andExpect(jsonPath("$.maxBackups").value(50))
            .andExpect(jsonPath("$.backups[0].backupId").value(BACKUP_ID.toString()))
            .andExpect(jsonPath("$.backups[0].itemCount").value(12))
            .andExpect(jsonPath("$.backups[0].payload").doesNotExist());
    }

    @Test
    void 새로_만들면_201이고_원문을_그대로_넘긴다() throws Exception {
        String payload = "{\"version\":2,\"items\":[{\"title\":\"a\\\"b\"}]}";
        when(service.create(eq("7"), any())).thenReturn(new ScheduleBackupService.CreateResult(
            new ScheduleBackupCreateResponse(SUMMARY, null), true));

        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body(payload, "Android")))
            .andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control", "no-store"))
            .andExpect(jsonPath("$.backup.backupId").value(BACKUP_ID.toString()))
            .andExpect(jsonPath("$.replacedBackupId").isEmpty())
            .andExpect(jsonPath("$.created").doesNotExist());

        verify(service).acquireCreateLimit("7");
        verify(service).create("7", new ScheduleBackupCreateRequest(REQUEST_ID, 2, payload, "Android", null));
    }

    @Test
    void 같은_requestId로_이미_만들었으면_200() throws Exception {
        when(service.create(eq("7"), any())).thenReturn(new ScheduleBackupService.CreateResult(
            new ScheduleBackupCreateResponse(SUMMARY, null), false));

        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body("{}", null)))
            .andExpect(status().isOk());
    }

    @Test
    void 한도를_넘으면_본문을_해석하지_않고_429() throws Exception {
        doThrow(new TooManyRequestsException(42)).when(service).acquireCreateLimit("7");

        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content("not json"))
            .andExpect(status().isTooManyRequests())
            .andExpect(header().string("Retry-After", "42"));

        verify(service, never()).create(any(), any());
    }

    // 서버 전체 동시 만들기 상한: 자리가 없으면 사용자 한도를 쓰지 않고 본문도 읽지 않는다.
    @Test
    void 동시_만들기_자리가_없으면_본문을_읽지_않고_429() throws Exception {
        List<ScheduleBackupCreateSlots.Permit> held = new ArrayList<>();
        try {
            // 다른 사용자들이 전체 자리를 모두 쓰는 중.
            for (int i = 0; i < createSlots.capacity(); i++) {
                held.add(createSlots.acquire("other-" + i));
            }

            mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                    .contentType(MediaType.APPLICATION_JSON).content("not json"))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().string("Retry-After", "1"))
                .andExpect(jsonPath("$.code").value("TOO_MANY_REQUESTS"));
        } finally {
            held.forEach(ScheduleBackupCreateSlots.Permit::close);
        }

        verify(service, never()).acquireCreateLimit(any());
        verify(service, never()).create(any(), any());
    }

    @Test
    void 만들기가_끝나면_성공_실패_모두_자리를_돌려준다() throws Exception {
        when(service.create(eq("7"), any())).thenReturn(new ScheduleBackupService.CreateResult(
            new ScheduleBackupCreateResponse(SUMMARY, null), true));
        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body("{}", null)))
            .andExpect(status().isCreated());
        assertThat(createSlots.available()).isEqualTo(createSlots.capacity());

        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content("not json"))
            .andExpect(status().isBadRequest());
        assertThat(createSlots.available()).isEqualTo(createSlots.capacity());

        doThrow(new TooManyRequestsException(42)).when(service).acquireCreateLimit("7");
        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body("{}", null)))
            .andExpect(status().isTooManyRequests());
        assertThat(createSlots.available()).isEqualTo(createSlots.capacity());
    }

    // N1: 1바이트씩 느리게 보내는 본문이 자리를 오래 쥐지 못하게, 읽기 전체 시간 상한에서 408로 끊는다.
    @Test
    void 본문을_상한_시간_안에_다_보내지_않으면_408이고_자리를_돌려준다() throws Exception {
        long started = System.nanoTime();

        mockMvc.perform(streamingCreate("7", 1024, tricklingBody(30, 100)))
            .andExpect(status().isRequestTimeout())
            .andExpect(jsonPath("$.code").value("SCHEDULE_BACKUP_UPLOAD_TIMEOUT"));

        // 본문 전체(30바이트 × 100ms = 3초)를 기다리지 않고 상한 근처에서 끊는다.
        assertThat(TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started)).isLessThan(2000);
        assertThat(createSlots.available()).isEqualTo(createSlots.capacity());
        verify(service, never()).create(any(), any());
    }

    // 보안 재점검 중간 1: 길이를 알리지 않은(chunked) 본문은 자리·한도를 쓰지 않고 본문도 읽지 않은 채 411.
    // 전체 자리가 차 있어도 429가 아니라 411이다(자리 확인보다 먼저 거절).
    @Test
    void 본문_길이가_없으면_자리와_한도를_쓰지_않고_411() throws Exception {
        int[] reads = {0};
        InputStream body = TestBodyStreams.oneByteAtATime(new byte[30], () -> reads[0]++);
        List<ScheduleBackupCreateSlots.Permit> held = new ArrayList<>();
        try {
            for (int i = 0; i < createSlots.capacity(); i++) {
                held.add(createSlots.acquire("other-" + i));
            }
            mockMvc.perform(streamingCreate("7", -1, body))
                .andExpect(status().isLengthRequired())
                .andExpect(jsonPath("$.code").value("SCHEDULE_BACKUP_LENGTH_REQUIRED"));
        } finally {
            held.forEach(ScheduleBackupCreateSlots.Permit::close);
        }

        assertThat(reads[0]).isZero();
        assertThat(createSlots.available()).isEqualTo(createSlots.capacity());
        verify(service, never()).acquireCreateLimit(any());
        verify(service, never()).create(any(), any());
    }

    // N1: 계정 하나가 서버 전체 자리를 모두 차지하지 못하게 사용자별 동시 만들기는 1개다.
    @Test
    void 같은_사용자의_동시_만들기는_429이고_다른_사용자는_만들_수_있다() throws Exception {
        when(service.create(eq("8"), any())).thenReturn(new ScheduleBackupService.CreateResult(
            new ScheduleBackupCreateResponse(SUMMARY, null), true));
        CountDownLatch release = new CountDownLatch(1);
        InputStream stalled = new InputStream() {
            @Override
            public int read() {
                try {
                    release.await(10, TimeUnit.SECONDS);
                } catch (InterruptedException exception) {
                    Thread.currentThread().interrupt();
                }
                return -1;
            }
        };
        AtomicReference<Throwable> backgroundError = new AtomicReference<>();
        Thread first = new Thread(() -> {
            try {
                mockMvc.perform(streamingCreate("7", 1024, stalled));
            } catch (Throwable error) {
                backgroundError.set(error);
            }
        });
        first.start();
        try {
            long waitUntil = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
            while (createSlots.available() == createSlots.capacity() && System.nanoTime() < waitUntil) {
                Thread.sleep(10);
            }
            assertThat(createSlots.available()).isEqualTo(createSlots.capacity() - 1);

            mockMvc.perform(streamingCreate("7", 2, new ByteArrayInputStream(
                    "{}".getBytes(StandardCharsets.UTF_8))))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().string("Retry-After", "1"))
                .andExpect(jsonPath("$.code").value("TOO_MANY_REQUESTS"));

            mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("8")))
                    .contentType(MediaType.APPLICATION_JSON).content(body("{}", null)))
                .andExpect(status().isCreated());
        } finally {
            release.countDown();
            first.join(10_000);
        }

        assertThat(backgroundError.get()).isNull();
        assertThat(createSlots.available()).isEqualTo(createSlots.capacity());
        verify(service, never()).create(eq("7"), any());
    }

    @Test
    void 본문이_1MiB를_넘으면_413이고_만들지_않는다() throws Exception {
        String big = "x".repeat(ScheduleBackupPolicy.MAX_REQUEST_BODY_BYTES);

        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body(big, null)))
            .andExpect(status().isContentTooLarge())
            .andExpect(jsonPath("$.code").value("SCHEDULE_BACKUP_TOO_LARGE"));

        verify(service, never()).create(any(), any());
    }

    @Test
    void 본문이_틀리면_400_INVALID_SCHEDULE_BACKUP() throws Exception {
        String[] bodies = {
            "not json",
            "",
            "{\"schemaVersion\":2,\"payload\":\"{}\"}",
            "{\"requestId\":\"not-uuid\",\"schemaVersion\":2,\"payload\":\"{}\"}",
            "{\"requestId\":\"" + REQUEST_ID + "\",\"payload\":\"{}\"}",
            body("{}", "Galaxy S99 of Kim"),
        };
        for (String content : bodies) {
            mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                    .contentType(MediaType.APPLICATION_JSON).content(content))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("INVALID_SCHEDULE_BACKUP"));
        }
        verify(service, never()).create(any(), any());
    }

    @Test
    void 서비스_오류는_계약된_코드로_답한다() throws Exception {
        when(service.create(eq("7"), any()))
            .thenThrow(new BusinessException(ErrorCode.SCHEDULE_BACKUP_CONSENT_REQUIRED));

        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body("{}", null)))
            .andExpect(status().isForbidden())
            .andExpect(jsonPath("$.code").value("SCHEDULE_BACKUP_CONSENT_REQUIRED"));
    }

    @Test
    void 내려받기는_원문을_no_store로_답한다() throws Exception {
        when(service.get("7", BACKUP_ID.toString()))
            .thenReturn(new ScheduleBackupDetailResponse(SUMMARY, "{\"version\":2}"));

        mockMvc.perform(get(PATH + "/" + BACKUP_ID).with(jwt().jwt(j -> j.subject("7"))))
            .andExpect(status().isOk())
            .andExpect(header().string("Cache-Control", "no-store"))
            .andExpect(jsonPath("$.payload").value("{\"version\":2}"));
    }

    @Test
    void 없는_백업은_404() throws Exception {
        when(service.get("7", "nope")).thenThrow(new BusinessException(ErrorCode.SCHEDULE_BACKUP_NOT_FOUND));

        mockMvc.perform(get(PATH + "/nope").with(jwt().jwt(j -> j.subject("7"))))
            .andExpect(status().isNotFound())
            .andExpect(jsonPath("$.code").value("SCHEDULE_BACKUP_NOT_FOUND"));
    }

    @Test
    void 삭제는_204() throws Exception {
        mockMvc.perform(delete(PATH + "/" + BACKUP_ID).with(jwt().jwt(j -> j.subject("7"))))
            .andExpect(status().isNoContent());

        verify(service).delete("7", BACKUP_ID.toString());
    }

    @Test
    void 동의_기록_확인_철회() throws Exception {
        Instant at = Instant.parse("2026-12-03T10:00:00Z");
        when(service.giveConsent("7", 1)).thenReturn(new ScheduleBackupConsentResponse(true, 1, at));
        when(service.getConsent("7")).thenReturn(ScheduleBackupConsentResponse.none());

        mockMvc.perform(put(PATH + "/consent").with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content("{\"consentVersion\":1}"))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.consented").value(true))
            .andExpect(jsonPath("$.consentVersion").value(1));

        mockMvc.perform(get(PATH + "/consent").with(jwt().jwt(j -> j.subject("7"))))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.consented").value(false));

        mockMvc.perform(delete(PATH + "/consent").with(jwt().jwt(j -> j.subject("7"))))
            .andExpect(status().isNoContent());
        verify(service).withdrawConsent("7");
    }

    @Test
    void 동의_버전이_빠지면_400() throws Exception {
        mockMvc.perform(put(PATH + "/consent").with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content("{}"))
            .andExpect(status().isBadRequest());

        verify(service, never()).giveConsent(any(), org.mockito.ArgumentMatchers.anyInt());
    }
}
