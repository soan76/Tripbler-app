# Tripbler

**여행에 필요한 도구를 한 앱에**

환율 계산부터 길 위의 번역, 귀국길 면세 한도까지 챙겨 드려요.

하단 메뉴에서 원하는 화면으로 바로 이동할 수 있어요.

<p align="center">
  <img src="docs/images/readme/bottom-menu.png" width="360" alt="환율·지도·번역·일정·면세와 AI 버튼이 부채꼴로 펼쳐진 하단 메뉴">
</p>

<table align="center">
  <tr>
    <td><img src="docs/images/readme/exchange.jpg" width="240" alt="환율 화면"></td>
    <td><img src="docs/images/readme/map-search.png" width="240" alt="지도 화면"></td>
    <td><img src="docs/images/readme/translation-photo.png" width="240" alt="사진 번역 화면"></td>
  </tr>
</table>

## 기술 스택

| 구분 | 사용 기술 |
| --- | --- |
| 앱 | Flutter, Dart |
| 상태 관리 | Riverpod |
| 서버 | Java 17, Spring Boot 4.1 |
| 데이터베이스 | PostgreSQL, Spring Data JPA |
| 인증 | Spring Security, JWT, Google 계정 연동 |
| 기기 내 글자 인식·번역 | Google ML Kit |
| 차트 | fl_chart (변경 예정) |

## 환율

**지금 이 금액, 우리 돈으로 얼마일까?**

여러 나라 통화와 암호화폐를 한 번에 환산하고 시세 흐름도 확인하세요.

<table>
  <tr>
    <td><img src="docs/images/readme/exchange.jpg" width="240" alt="금액을 환산한 환율 목록"></td>
    <td><img src="docs/images/readme/exchange-chart.jpg" width="240" alt="기간별 시세 차트"></td>
    <td><img src="docs/images/readme/exchange-chart-add.jpg" width="240" alt="다른 통화 차트 추가"></td>
  </tr>
</table>

사용한 API: Frankfurter(변경 예정), CoinGecko

## 지도

**가고 싶은 곳을 바로 찾아요**

보고 있는 지도 주변에서 장소를 검색하고 정보를 확인하세요.

<p>
  <img src="docs/images/readme/map-search.png" width="240" alt="장소 검색 결과를 지도와 목록으로 보여 주는 화면">
</p>

사용한 API: Google Maps, Google Places

## 번역

**메뉴판도 안내판도 찍으면 끝**

글과 사진, 말을 번역하고, 인터넷이 끊기면 내려받은 언어로 기기에서 번역해요.

<table>
  <tr>
    <td><img src="docs/images/readme/translation-text.png" width="240" alt="한국어 글을 영어로 번역한 결과"></td>
    <td><img src="docs/images/readme/translation-photo.png" width="240" alt="영어 메뉴판 사진을 한국어로 번역한 결과"></td>
    <td><img src="docs/images/readme/translation-voice.png" width="240" alt="한국어와 영어로 주고받은 말을 번역한 음성 번역 목업"></td>
  </tr>
</table>

*음성 번역 화면은 목업이며 실제와 다를 수 있습니다.*

사용한 API: Google Translation, Gemini, GPT

## 일정

**여행 하루를 한눈에**

일정을 끌어서 순서를 바꾸고, 알림과 백업까지 한 번에 관리하세요.

<table>
  <tr>
    <td><img src="docs/images/readme/schedule-empty.jpg" width="240" alt="첫 일정 추가 안내"></td>
    <td><img src="docs/images/readme/schedule-add.jpg" width="240" alt="일정 입력"></td>
    <td><img src="docs/images/readme/schedule.jpg" width="240" alt="일정 목록"></td>
  </tr>
</table>

사용한 API: Google Maps, Google Places (장소 선택)

## 면세

**면세 한도, 얼마나 남았을까?**

영수증을 찍으면 산 물건을 정리하고 남은 한도를 계산해요.

<table>
  <tr>
    <td><img src="docs/images/readme/duty-free-start.jpg" width="240" alt="여행 정보 입력"></td>
    <td><img src="docs/images/readme/duty-free.jpg" width="240" alt="남은 면세 한도"></td>
  </tr>
  <tr>
    <td><img src="docs/images/readme/duty-free-receipt.png" width="240" alt="찍은 영수증 확인"></td>
    <td><img src="docs/images/readme/duty-free-added.png" width="240" alt="영수증을 추가한 뒤 남은 면세 한도"></td>
  </tr>
</table>

사용한 API: Frankfurter (환율 계산)

## 향후 구현: AI 여행 집사

**"무엇을 도와드릴까요?"**

도트 캐릭터에게 글이나 음성으로 부탁하면 흩어진 여행 도구를 대신 연결해 줍니다.

| 부탁을 들어요 | 대신 찾아 줘요 | 여행을 함께 고민해요 |
| :---: | :---: | :---: |
| <img src="docs/images/readme/ai-1.png" width="240" alt="인사하는 AI 여행 집사 목업"> | <img src="docs/images/readme/ai-2.png" width="240" alt="지도에서 검색 결과를 안내하는 AI 여행 집사 목업"> | <img src="docs/images/readme/ai-3.png" width="240" alt="여행 질문에 답하는 AI 여행 집사 목업"> |
| 글이나 음성으로 편하게 말해 주세요. 정보가 부족하면 집사가 다시 물어봐요. | 필요한 화면을 열고 결과를 바로 보여 줘요. | 궁금한 점에 손짓을 곁들여 답해 줘요. |

**이렇게 부탁할 수 있어요**

- "근처 카페를 찾아줘." → 지도를 열어 주변 카페를 표시해요.
- "카페를 찾아줘." → 어느 지역에서 찾을지 먼저 물어봐요.
- "오사카 여행은 몇 박이 좋아?" → 집사가 바로 답해 드려요.

*개발 예정인 기능입니다. 화면은 목업이며 실제와 다를 수 있습니다.*

---

실행 방법과 코드 구조는 [개발 안내](docs/development.md)에 있습니다.
