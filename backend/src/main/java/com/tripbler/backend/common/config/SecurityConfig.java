package com.tripbler.backend.common.config;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationConverter;
import org.springframework.security.oauth2.server.resource.authentication.JwtGrantedAuthoritiesConverter;
import org.springframework.security.oauth2.server.resource.web.authentication.BearerTokenAuthenticationFilter;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;

import com.tripbler.backend.common.security.CustomAccessDeniedHandler;
import com.tripbler.backend.common.security.CustomAuthenticationEntryPoint;
import com.tripbler.backend.common.security.MultipartAllowlistFilter;

import tools.jackson.databind.ObjectMapper;

@Configuration
@EnableWebSecurity
public class SecurityConfig {

    private final CustomAuthenticationEntryPoint authenticationEntryPoint;
    private final CustomAccessDeniedHandler accessDeniedHandler;
    private final ObjectMapper objectMapper;

    public SecurityConfig(
        CustomAuthenticationEntryPoint authenticationEntryPoint,
        CustomAccessDeniedHandler accessDeniedHandler,
        ObjectMapper objectMapper
    ) {
        this.authenticationEntryPoint = authenticationEntryPoint;
        this.accessDeniedHandler = accessDeniedHandler;
        this.objectMapper = objectMapper;
    }

    @Bean
    public SecurityFilterChain securityFilterChain(
        HttpSecurity http
    ) throws Exception {

        http
            .csrf(csrf -> csrf.disable())

            // multipart는 파트를 받는 두 핸들러(사진 번역, 프로필 이미지)로만 통과시키고 나머지는 본문을 읽지 않고
            // 415로 거절한다. 방화벽(경로 정규화 검사) 뒤, 토큰 인증 앞이다. 빈으로 등록하지 않는다
            // (빈이면 서블릿 필터로도 한 번 더 등록된다).
            .addFilterBefore(
                new MultipartAllowlistFilter(objectMapper),
                BearerTokenAuthenticationFilter.class
            )

            .sessionManagement(session ->
                session.sessionCreationPolicy(
                    SessionCreationPolicy.STATELESS
                )
            )

            .authorizeHttpRequests(authorize ->
                authorize
                    // 회원가입
                    .requestMatchers(
                        HttpMethod.POST,
                        "/api/v1/users"
                    ).permitAll()

                    // 로그아웃은 Access Token 없이 본문의 Refresh Token으로 처리한다
                    // (만료된 Access Token에서도 서버 세션을 끝낼 수 있게). 아래 /auth/** 공개 규칙을 따른다.

                    // 로그인 / Refresh 등 인증 API
                    .requestMatchers(
                        "/api/v1/auth/**"
                    ).permitAll()

                    .requestMatchers(
                        "/api/v1/exchange/**"
                    ).permitAll()

                    // 암호화폐 현재가/History 조회는 기존 환율 조회처럼 공개한다.
                    .requestMatchers(
                        HttpMethod.GET,
                        "/api/v1/crypto/**"
                    ).permitAll()

                    // 면세 규칙은 서버 리소스의 공개 법령 기준이라 로그인 없이 조회한다(외부 호출·DB 없음).
                    .requestMatchers(
                        HttpMethod.GET,
                        "/api/v1/duty-free/rules"
                    ).permitAll()

                    // 주변 장소는 앱이 쓰지 않아 외부 접근을 막는다(코드는 남겨 둠).
                    // 다시 열 때는 로그인만이 아니라 사용자별 호출 제한도 함께 두고,
                    // 지운 컨트롤러 테스트는 git 기록에서 되살린다.
                    // 최근접 장소는 코드를 지웠다. 막지 않으면 /nearest가 장소 ID "nearest"의
                    // 상세 조회로 처리되어 Google을 호출하므로 지운 경로도 막는다.
                    // 두 규칙은 아래 /api/v1/places/** 인증 규칙보다 먼저 와야 한다
                    // (보안 설정은 허용 여부만 정하고 처리할 핸들러는 MVC가 정한다).
                    // 메서드를 지정하지 않아 GET·HEAD 등 모든 메서드에 적용된다.
                    .requestMatchers(
                        "/api/v1/places/nearby",
                        "/api/v1/places/nearest"
                    ).denyAll()

                    // 장소 검색과 상세는 로그인 사용자만 쓴다(유료 Google 호출 남용 방지).
                    // 사용자별 호출 제한은 PlaceService가 판정한다.
                    .requestMatchers(
                        "/api/v1/places/**"
                    ).authenticated()

                    // 찍기 모드 줄별 번역과 사진 번역은 유료 AI 호출이라 로그인 사용자만 쓴다.
                    // 아래 permitAll보다 먼저 와야 한다(먼저 맞는 규칙이 적용됨).
                    .requestMatchers(
                        "/api/v1/translation/lines",
                        "/api/v1/translation/photo"
                    ).authenticated()

                    .requestMatchers(
                        "/api/v1/translation/**"
                    ).permitAll()

                    // 프로필 이미지 정적 리소스는 인증 없이 조회할 수 있다.
                    .requestMatchers(
                        HttpMethod.GET,
                        "/uploads/**"
                    ).permitAll()

                    .requestMatchers(
                        "/api/v1/admin/**"
                    ).hasRole("ADMIN")

                    // 현재 사용자 관련 API는 JWT 인증 필요
                    .requestMatchers(
                        "/api/v1/users/me",
                        "/api/v1/users/me/**"
                    ).authenticated()

                    // AI 집사는 유료 LLM 호출이라 로그인 사용자만 쓴다(사용자는 JWT sub로만 정함).
                    // 아래 anyRequest().permitAll()보다 먼저 와야 한다. 빠뜨리면 로그인 없이 열린다.
                    .requestMatchers(
                        "/api/v1/assistant",
                        "/api/v1/assistant/**"
                    ).authenticated()

                    // 일정 서버 백업은 로그인 사용자 자신의 백업만 다룬다(사용자는 JWT sub로만 정함).
                    .requestMatchers(
                        "/api/v1/schedule-backups",
                        "/api/v1/schedule-backups/**"
                    ).authenticated()

                    .anyRequest().permitAll()
            )

            .exceptionHandling(exception ->
                exception
                    .authenticationEntryPoint(
                        authenticationEntryPoint
                    )
                    .accessDeniedHandler(
                        accessDeniedHandler
                    )
            )

            .oauth2ResourceServer(oauth2 ->
                oauth2
                    .jwt(jwt ->
                        jwt.jwtAuthenticationConverter(
                            jwtAuthenticationConverter()
                        )
                    )
                    .authenticationEntryPoint(
                        authenticationEntryPoint
                    )
                    .accessDeniedHandler(
                        accessDeniedHandler
                    )
            );

        return http.build();
    }

    @Bean
    public JwtAuthenticationConverter jwtAuthenticationConverter() {

        JwtGrantedAuthoritiesConverter authoritiesConverter =
            new JwtGrantedAuthoritiesConverter();

        authoritiesConverter.setAuthoritiesClaimName("roles");
        authoritiesConverter.setAuthorityPrefix("ROLE_");

        JwtAuthenticationConverter authenticationConverter =
            new JwtAuthenticationConverter();

        authenticationConverter.setJwtGrantedAuthoritiesConverter(
            authoritiesConverter
        );

        return authenticationConverter;
    }
}
