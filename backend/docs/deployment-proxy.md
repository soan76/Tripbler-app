# 배포 메모: 리버스 프록시와 요청 본문

지금은 프록시 없이 Tomcat이 바로 요청을 받는 단일 서버다. 이 문서는 앞에 nginx 같은 리버스 프록시를 둘 때 지킬 설정을 적는다. **아직 적용하지 않았고, 실제 nginx로 검증하지 않았다.**

결정(2026-12-03, 사용자): Tomcat `max-swallow-size`는 기본값(2 MB)으로 두고, 느린 본문은 nginx 요청 버퍼링으로 막는다. 응답 뒤 남은 본문을 직접 버리는 코드는 넣지 않는다. 실제 배포는 이 문서 범위 밖이다.

## 왜 필요한가
- Tomcat은 본문을 다 읽지 않고 응답한 요청(로그인 전 401, 411·413·415·429, 일정 백업 408 등)의 남은 본문을 응답 뒤 같은 작업 스레드로 끝까지 읽어 버린다(`server.tomcat.max-swallow-size`, 기본 2 MB). 읽기 한 번마다 `server.tomcat.connection-timeout`(20초)이 다시 시작되므로, 바이트를 조금씩 계속 보내면 작업 스레드를 시간 제한 없이 붙잡을 수 있다. 모든 POST·PUT 엔드포인트에 해당한다.
- `max-swallow-size=0`은 이 막힘을 풀지만, 아직 본문을 보내는 정상 클라이언트가 응답 대신 연결 끊김을 받는다(앱의 `dart:io` HttpClient로 1 MB 이상 본문의 401·413·415가 모두 `SocketException`이 됨, 2026-12-03 로컬 실측). 그래서 Tomcat 설정은 기본값으로 두고 프록시에서 막는다. 실측 내용은 [schedule-backup-api.md](schedule-backup-api.md) 3절에 있다.
- 프록시가 본문을 다 받은 뒤 넘기면 Tomcat은 빠른 내부 연결에서 본문을 읽으므로 swallow가 금방 끝나고, 느린 클라이언트는 이벤트 방식인 프록시가 맡는다.

## nginx 권장 설정 (예시)
```nginx
client_max_body_size     7m;     # 사진 번역 multipart 상한 6MB(spring.servlet.multipart.max-request-size) + 여유
client_body_timeout      15s;    # 본문 읽기 두 번 사이의 대기 시간(전체 시간 아님)
client_body_buffer_size  7m;     # 본문을 임시 파일 대신 메모리에 둔다(사진 비저장, 아래 주의)
proxy_request_buffering  on;     # 기본값. 본문을 다 받은 뒤 Tomcat에 넘긴다
proxy_http_version       1.1;
```
- **`Content-Length` 유지**: 일정 백업 만들기는 길이를 알리지 않은 본문을 411로 거절한다. `proxy_request_buffering on`이면 nginx가 받은 본문 길이로 `Content-Length`를 붙여 넘긴다. `off`로 바꾸면 chunked로 넘어가 만들기가 모두 411이 될 수 있으니 바꾸지 않는다.
- **임시 저장 공간**: 버퍼보다 큰 본문이나 메모리 부족에 대비해 임시 파일 위치를 정해 둔다.
  ```nginx
  client_body_temp_path    /var/cache/nginx/client_temp 1 2;  # nginx 실행 계정만 읽기·쓰기(700)
  client_body_in_file_only off;    # 기본값. 요청이 끝나면 임시 파일을 지운다
  ```
  디스크에 남지 않게 하려면 이 경로를 tmpfs(메모리 파일 시스템)에 두고, 크기는 `client_max_body_size` × 예상 동시 업로드 수 이상으로 잡는다. 공간이 모자라면 nginx가 500을 돌려준다.
- **임시 파일 주의**: `client_body_buffer_size`보다 큰 본문은 nginx가 `client_body_temp`에 파일로 쓴다. 사진 번역의 비저장 범위([translation-photo-api.md](translation-photo-api.md))를 지키려면 버퍼를 본문 상한 이상으로 두고, 연결 수만큼 메모리를 쓰므로 `limit_conn`(IP별 동시 연결 수)과 함께 둔다.
- `client_body_timeout`은 읽기 사이 시간이라 1바이트씩 보내는 연결은 프록시에 남는다. 다만 Tomcat 작업 스레드는 쓰지 않는다.
- 접근 로그에 요청 본문이나 `Authorization` 헤더를 남기지 않는다.

## 함께 다시 정할 것
- IP별 호출 제한은 접속 주소(`getRemoteAddr`)만 쓴다. 프록시 뒤에서는 모든 요청이 프록시 IP 하나로 세지므로 [auth-rate-limit-api.md](auth-rate-limit-api.md), [translation-lines-api.md](translation-lines-api.md), [translation-text-api.md](translation-text-api.md)(글 번역 AI: AI는 IP당 1분 40회·하루 900회, Google은 IP당 1분 150회·하루 600회가 모든 사용자 합산이 됨)의 IP 기준을 다시 정한다(`X-Forwarded-For`를 믿을 프록시 범위 지정 등). 프록시가 없는 지금 이 헤더를 믿으면 누구나 IP를 꾸며 한도를 피할 수 있으므로, 프록시를 둘 때 함께 바꾼다.

## 미검증
- 2 MiB가 넘는 본문에서 앱이 401·413·429 대신 연결 끊김을 받는 문제(지금 Tomcat 직접 연결에서 실측, 5 MB 사진)가 프록시 버퍼링으로 풀린다는 것은 추정이다. 실제 nginx로 확인하지 않았다.

## 배포 시 확인할 것 (앱 → nginx → Spring)
1. 큰 요청의 오류 응답: 1 MB·5 MB 사진(만료 토큰 401, 한도 429)과 2 MB 넘는 일정 백업(413)을 앱이 연결 끊김이 아니라 상태 코드로 받는지.
2. 토큰 갱신 뒤 재전송: 만료 토큰으로 사진을 보내 401을 받은 뒤 앱이 토큰을 다시 받고 같은 사진을 다시 보내 성공하는지.
3. 느린 업로드: 1초마다 1바이트씩 보내는 연결 여러 개를 두는 동안 Spring 작업 스레드를 차지하지 않고(스레드 덤프) 다른 요청이 바로 처리되는지. 일정 백업 만들기가 411 없이 성공하는지(`Content-Length` 유지).

