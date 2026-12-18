import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/assistant/assistant_response.dart';
import 'package:tripbler/presentation/assistant/assistant_phrases.dart';
import 'package:tripbler/models/map/place_opening_hours.dart';

// 템플릿 → 존댓말 문구(backend/docs/assistant-api/results.md 6·7절).
void main() {
  Map<String, Object?> time(String t, int offset) => {
    'date': offset == 0 ? '2026-12-17' : '2026-12-18',
    'time': t,
    'dayOffset': offset,
  };

  String hours(Map<String, Object?> openingHours) => AssistantPhrases.message(
    AssistantTemplate('place.hours', {
      'name': '라멘집',
      'openingHours': openingHours,
    }),
  );

  group('영업시간 답', () {
    test('영업 중', () {
      expect(
        hours({'status': 'open', 'nextCloseAt': time('22:00', 0)}),
        '라멘집은 오늘 22:00까지 해요.',
      );
    });

    test('자정 이후까지 영업', () {
      expect(
        hours({'status': 'open', 'nextCloseAt': time('02:00', 1)}),
        '라멘집은 내일 02:00까지 해요.',
      );
    });

    test('영업 중, 브레이크 타임 있음', () {
      expect(
        hours({
          'status': 'open',
          'nextCloseAt': time('15:00', 0),
          'nextOpenAt': time('17:00', 0),
          'lastCloseAt': time('22:00', 0),
        }),
        '라멘집은 15:00부터 브레이크 타임이고, 17:00에 다시 열어 22:00까지 해요.',
      );
    });

    test('브레이크 타임', () {
      expect(
        hours({
          'status': 'on_break',
          'nextOpenAt': time('17:00', 0),
          'lastCloseAt': time('22:00', 0),
        }),
        '지금은 브레이크 타임이에요. 17:00에 다시 열어 22:00까지 해요.',
      );
    });

    test('24시간·종료·모르는 값', () {
      expect(hours({'status': 'open_24_hours'}), '라멘집은 24시간 영업해요.');
      expect(
        hours({'status': 'closed', 'nextOpenAt': time('11:00', 1)}),
        '지금은 영업이 끝났어요. 내일 11:00에 열어요.',
      );
      expect(hours({'status': 'open'}), '지금 영업 중이지만 몇 시까지 하는지는 확인할 수 없어요.');
      expect(hours({'status': 'closed'}), '지금은 영업이 끝났고, 언제 다시 여는지는 확인할 수 없어요.');
      expect(hours({'status': 'unknown'}), '라멘집의 영업시간을 확인할 수 없어요.');
      expect(
        AssistantPhrases.message(
          const AssistantTemplate('place.hours', {
            'name': '카페',
            'openingHours': null,
          }),
        ),
        '카페의 영업시간을 확인할 수 없어요.',
      );
    });
  });

  test('받침에 맞춰 은/는을 붙인다', () {
    expect(AssistantPhrases.placeHours('카페', null), '카페의 영업시간을 확인할 수 없어요.');
    expect(
      AssistantPhrases.message(
        const AssistantTemplate('place.hours', {
          'name': '카페',
          'openingHours': {'status': 'open_24_hours'},
        }),
      ),
      '카페는 24시간 영업해요.',
    );
  });

  test('환산 결과는 통화 형식과 기준일·오래된 값을 알린다', () {
    expect(
      AssistantPhrases.exchangeConverted(
        amount: 30000,
        fromCurrency: 'JPY',
        converted: 273600,
        toCurrency: 'KRW',
        rateDate: '2026-12-16',
      ),
      '30,000 JPY는 약 273,600 KRW예요. 2026-12-16 기준 환율이에요.',
    );
    expect(
      AssistantPhrases.exchangeConverted(
        amount: 50,
        fromCurrency: 'USD',
        converted: 70.456,
        toCurrency: 'EUR',
        stale: true,
      ),
      contains('최신 환율을 받지 못해'),
    );
  });

  group('조사는 앞말의 받침을 따른다', () {
    String converted(String from, String to) =>
        AssistantPhrases.exchangeConverted(
          amount: 1,
          fromCurrency: from,
          converted: 1,
          toCurrency: to,
        );

    test('통화 코드는 글자 이름으로 읽는다(EUR 이유알, KRW 케이알더블유)', () {
      expect(converted('EUR', 'KRW'), '1 EUR은 약 1 KRW예요.');
      expect(converted('JPY', 'MYR'), '1 JPY는 약 1 MYR이에요.');
      expect(converted('PLN', 'BRL'), '1 PLN은 약 1 BRL이에요.');
      expect(
        AssistantPhrases.message(
          const AssistantTemplate('exchange.rate', {
            'base': 'EUR',
            'target': 'INR',
            'rate': 90,
          }),
        ),
        startsWith('1 EUR은 '),
      );
      expect(
        AssistantPhrases.message(
          const AssistantTemplate('exchange.rate', {
            'base': 'USD',
            'target': 'INR',
            'rate': 90,
          }),
        ),
        allOf(startsWith('1 USD는 '), contains('INR이에요.')),
      );
    });

    test('장소 종류는 을/를을 고른다', () {
      String found(String label) => AssistantPhrases.message(
        AssistantTemplate('place.found', {'label': label}),
      );
      expect(found('카페'), '‘카페’를 지도에 표시했어요.');
      expect(found('라멘집'), '‘라멘집’을 지도에 표시했어요.');
      expect(found('Hotel'), '‘Hotel’을 지도에 표시했어요.');
    });

    test('장소 이름은 은/는을 고르고, 알 수 없으면 둘 다 적는다', () {
      String hours(String name) => AssistantPhrases.placeHours(
        name,
        PlaceOpeningHours.tryParse({'status': 'open_24_hours'}),
      );
      expect(hours('라멘집'), '라멘집은 24시간 영업해요.');
      expect(hours('카페'), '카페는 24시간 영업해요.');
      expect(hours('Cafe'), 'Cafe는 24시간 영업해요.');
      expect(hours('Ichiran'), 'Ichiran은 24시간 영업해요.');
      expect(hours('라멘집(본점)'), '라멘집(본점)은 24시간 영업해요.');
      expect(hours('7-Eleven'), '7-Eleven은 24시간 영업해요.');
      expect(hours('ラーメン'), 'ラーメン은 24시간 영업해요.');
      expect(hours('一蘭'), '一蘭은(는) 24시간 영업해요.');
    });
  });

  test('도보 시간으로 찾으면 어림값임을 알린다', () {
    final text = AssistantPhrases.message(
      const AssistantTemplate('place.found', {
        'count': 3,
        'label': '카페',
        'walkingMinutes': 10,
        'radiusMeters': 800,
      }),
    );
    expect(text, contains('걸어서 약 10분'));
    expect(text, contains('3곳'));
    expect(text, contains('어림값'));
  });

  test('오류 템플릿과 모르는 템플릿은 상태에 맞는 문구다', () {
    expect(
      AssistantPhrases.message(
        const AssistantTemplate('error.ASSISTANT_TIMEOUT'),
        status: AssistantResponse.failed,
      ),
      '처리가 늦어져 멈췄어요. 다시 시도해 주세요.',
    );
    expect(
      AssistantPhrases.message(
        const AssistantTemplate('error.SOMETHING_NEW'),
        status: AssistantResponse.failed,
      ),
      '요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.',
    );
    expect(
      AssistantPhrases.message(
        const AssistantTemplate('ask.somethingNew'),
        status: AssistantResponse.needsInput,
      ),
      '조금 더 자세히 말씀해 주세요.',
    );
    expect(
      AssistantPhrases.message(
        const AssistantTemplate('brand.new'),
        status: AssistantResponse.completed,
      ),
      '요청을 처리했어요.',
    );
  });

  test('LLM 답변은 그대로 보여 주고 비었으면 대신 안내한다', () {
    expect(
      AssistantPhrases.message(
        const AssistantTemplate('answer.text', {'text': '3~4박이 많아요.'}),
      ),
      '3~4박이 많아요.',
    );
    expect(
      AssistantPhrases.message(
        const AssistantTemplate('answer.text', {'text': ' '}),
      ),
      '답변을 만들지 못했어요.',
    );
  });

  test('다시 시도 시간은 초나 분으로 알린다', () {
    expect(
      AssistantPhrases.tooManyRequests(const Duration(seconds: 30)),
      '요청이 많아요. 30초 뒤에 다시 시도해 주세요.',
    );
    expect(
      AssistantPhrases.tooManyRequests(const Duration(seconds: 90)),
      '요청이 많아요. 2분 뒤에 다시 시도해 주세요.',
    );
  });
}
