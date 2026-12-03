# 인증 화면 목업

작성: 2026-12-02 · [HTML 목업 열기](auth.html)

상태: 현재 Flutter 화면과 기능 코드를 바탕으로 만든 MD·HTML. 앱 구현 변경 없음. 서버 호출·이메일 발송·계정 생성·토큰 저장은 하지 않는다.

## 1. 포함 화면과 이동

| 화면 | 입력과 동작 | 성공 후 |
| --- | --- | --- |
| 로그인 | 아이디·비밀번호, 비밀번호 표시 전환 | 앱은 로그인 화면 닫기. 목업은 성공 안내 |
| 회원가입 | 아이디 중복확인, 비밀번호·확인, 선택 닉네임 | 로그인으로 복귀, 자동 로그인 아님 |
| 아이디 찾기 | 연동 이메일 → 인증코드 전송·재전송 → 확인 | 아이디 결과 |
| 아이디 결과 | 찾은 아이디 표시 | 로그인하러 가기 |
| 비밀번호 찾기 | 아이디·연동 이메일 → 인증코드 전송·재전송 → 확인 | 재설정 권한을 받아 비밀번호 재설정 |
| 비밀번호 재설정 | 새 비밀번호·확인 | 앱은 재설정과 찾기 화면을 닫음. 목업에서는 로그인으로 복귀 |

별도 화면 선택 버튼으로 결과·재설정 화면에도 바로 진입할 수 있다. 이는 목업 검토용이며 실제 앱의 인증 우회를 의미하지 않는다.

## 2. 입력 규칙

- 로그인: 아이디 앞뒤 공백 제거, 아이디·비밀번호 필수. 비밀번호 자체는 공백을 제거하지 않는다. 예시 자격 증명이 틀리면 두 입력칸을 오류로 표시한다.
- 회원가입: 아이디 4~30자, 현재 입력 아이디에 대한 중복확인 성공 필수. 아이디 수정 시 확인 결과 초기화. 비밀번호 8~72자, 확인값 일치. 닉네임은 선택이고 공백 제거 후 최대 20자.
- 아이디 찾기: 현재 코드의 이메일 정규식과 6자리 숫자 검증을 따른다. 전송 성공 후 인증 입력을 표시하고 재전송 성공 시 코드를 비운다.
- 비밀번호 찾기: 아이디 필수·이메일 형식 검사. 코드는 숫자만 입력되며 최대 6자리다. 아이디나 이메일 수정 시 인증 단계·코드 초기화.
- 재설정: 비밀번호 8~100자, 확인값 일치. 회원가입과 최대 길이가 다른 현재 상태를 유지한다.

## 3. 예시 데이터와 체험

| 구분 | 예시 |
| --- | --- |
| 로그인 아이디 | `tripbler_demo` |
| 로그인 비밀번호 | `travel1234` |
| 복구 이메일 | `demo@example.com` |
| 인증코드 | `123456` |
| 중복 아이디 | `tripbler_demo`, `taken` |

가입·재설정 성공 후에도 예시 로그인 자격 증명은 바뀌지 않는다. 이메일은 형식만 검사하며 실제 가입 여부는 확인하지 않는다. 아이디 찾기 결과는 항상 `tripbler_demo`다. 실제 개인정보나 비밀번호를 입력할 필요가 없다.

외부 조작부의 요청 결과를 선택한 뒤 요청한다.

- 정상 예시: 검증을 통과한 요청을 예시 성공으로 처리한다.
- 서버 요청 실패: 입력 검증 통과 후 요청이 실패하며 재시도할 수 있다.
- 인증코드·재설정 권한 만료: 코드 확인과 최종 재설정 요청에서 각각 만료 안내를 표시한다. 재전송 후 정상 예시로 바꾸면 진행할 수 있다. 이는 서버 응답을 흉내 낸 검토용 상태다.

모든 요청의 0.6초 대기는 목업 연출이며 앱의 실제 최소 대기 시간이 아니다. 처리 중 폼 입력·버튼을 비활성화한다. 화면 전환 시 대기 중 작업을 취소하고 이전 결과가 새 화면에 반영되지 않도록 한다. 새로고침하면 입력값이 초기화되며 외부 통신과 브라우저 저장소를 사용하지 않는다.

## 4. UI 기준과 실제 앱과의 차이

- 기존 파란색 기반 테마, 일반 버튼·입력창 4px 모서리, 화면별 상단 제목과 뒤로가기를 참고한다. 아이디 결과 카드는 기존 코드의 12px 모서리를 따른다.
- 390px 미리보기와 반응형 세로 배치를 제공한다. 다크 모드는 검토용 외부 조작부로 전환한다.
- 화면 구성과 흐름을 중심으로 재현했으며 폼 간격·중복확인 버튼 배치·안내 문구는 HTML에 맞춰 일부 단순화했다. Flutter 렌더링의 픽셀 단위 복제는 아니다.
- 실제 앱의 SnackBar 대신 폼 아래 지속되는 안내 영역을 사용한다. 로그인 성공 후 메인 화면은 포함하지 않는다.
- 앱의 아이디 찾기는 이메일 변경 시 인증 상태 초기화가 없으며 목업도 이를 유지한다. 비밀번호 찾기는 초기화한다.
- 아이디 찾기 화면은 앱에서 Provider가 중복 요청을 막지만 화면 입력을 일괄 비활성화하지 않는다. HTML은 모든 요청 중 폼을 잠그도록 단순화했다.
- 뒤로가기는 대응하는 상위 화면으로 이동하면서 폼을 초기화한다. 실제 Navigator 스택의 기존 입력값 보존까지 재현하지 않는다.
- 만료 카운트다운·재전송 대기시간은 추가하지 않는다. 앱 화면에 해당 UI가 없으며 서버의 실제 만료·횟수 정책은 이 문서에서 확정하지 않는다.
- 재설정 권한은 실제 앱에서 서버 응답 `resetToken`으로 전달된다. 목업은 토큰을 생성하거나 저장하지 않는다.

## 5. 코드 근거

- 화면: [login_screen.dart](../../lib/screens/auth/login_screen.dart), [signup_screen.dart](../../lib/screens/auth/signup_screen.dart), [find_id_screen.dart](../../lib/screens/auth/find_id_screen.dart), [find_id_result_screen.dart](../../lib/screens/auth/find_id_result_screen.dart), [find_password_screen.dart](../../lib/screens/auth/find_password_screen.dart), [reset_password_screen.dart](../../lib/screens/auth/reset_password_screen.dart)
- 상태: [auth_provider.dart](../../lib/providers/auth/auth_provider.dart), [login_id_check_provider.dart](../../lib/providers/auth/login_id_check_provider.dart), [account_recovery_provider.dart](../../lib/providers/account_recovery_provider.dart)
- 검증: [signup_validator.dart](../../lib/utils/auth/signup_validator.dart), [reset_password_validator.dart](../../lib/utils/auth/reset_password_validator.dart)
- 통신: [auth_repository.dart](../../lib/repositories/auth/auth_repository.dart), [auth_api_service.dart](../../lib/services/auth/auth_api_service.dart), [api_config.dart](../../lib/core/config/api_config.dart)
- 관련 기존 테스트: [login_id_check_test.dart](../../test/providers/login_id_check_test.dart), [account_recovery_provider_test.dart](../../test/providers/account_recovery_provider_test.dart)

## 6. 확인 기준

- 필수값 누락, 아이디 길이, 중복확인 후 수정, 비밀번호 불일치, 회원가입 72자·재설정 100자 경계를 확인한다.
- 인증 전 확인 버튼 비활성화, 재전송 후 코드 초기화, 잘못된 코드·만료·요청 실패·재시도와 요청 중 화면 전환을 확인한다.
- 320px 화면, 긴 안내, 다크 모드, 키보드 접근과 비밀번호 표시 전환은 브라우저 시각·상호작용 검토 대상이다.
- JavaScript 문법·정적 DOM 참조·파일 링크·공백 검사를 수행한다. 실제 외부 API·이메일·Flutter 동작 검증과는 구분한다.
