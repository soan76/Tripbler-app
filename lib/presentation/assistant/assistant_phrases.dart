import 'package:intl/intl.dart';

import '../../models/assistant/assistant_response.dart';
import '../../models/map/place_opening_hours.dart';

/// 집사 말풍선 문구. 서버의 템플릿 ID와 값을 친절한 존댓말(해요체) 문장으로 바꾼다.
///
/// 캐릭터 말투·이모지는 쓰지 않는다. 숫자·이름·시각은 서버가 도구 결과로 채운 값만 쓰고,
/// 모르는 템플릿은 상태에 맞는 기본 문구로 대신한다(계약 6절).
abstract final class AssistantPhrases {
  static const String offline = '지금은 연결할 수 없어요. 저에게 부탁하시려면 인터넷 연결이 필요해요.';
  static const String offlineHint = '아래 기능은 인터넷 없이도 쓸 수 있어요.';
  static const String slow = '응답이 늦어요. 다시 시도할까요?';
  static const String serverError =
      '서버에 문제가 있어 요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const String sessionExpired = '로그인이 만료되었어요. 다시 로그인한 뒤 말씀해 주세요.';
  static const String unavailable = '지금은 AI 집사를 쓸 수 없어요. 잠시 후 다시 시도해 주세요.';
  static const String badRequest = '요청을 처리하지 못했어요. 표현을 바꿔 다시 말씀해 주세요.';
  static const String tooLong = '말씀이 너무 길어요. 조금 줄여서 다시 말씀해 주세요.';
  static const String conversationEnded = '이전 대화가 끝났어요. 다시 말씀해 주세요.';
  static const String cancelled = '요청을 취소했어요.';
  static const String expired = '요청이 오래되어 실행하지 않았어요.';
  static const String unsupportedAction = '이 버전에서는 할 수 없어요. 앱을 업데이트해 주세요.';
  static const String unknownResult = '결과를 확인하지 못했어요.';
  static const String sending = '확인하고 있어요';
  static const String locationFailed = '현재 위치를 확인하지 못했어요.';

  static String tooManyRequests(Duration? retryAfter) {
    final seconds = retryAfter?.inSeconds;
    if (seconds == null || seconds <= 0) {
      return '요청이 많아요. 잠시 후 다시 시도해 주세요.';
    }
    return '요청이 많아요. ${_wait(seconds)} 뒤에 다시 시도해 주세요.';
  }

  /// [template]이 없거나 모르는 ID면 [status]에 맞는 기본 문구를 쓴다.
  static String message(AssistantTemplate? template, {String? status}) {
    if (template == null) return _fallback(status);
    return _known(template) ?? _fallback(status, template.templateId);
  }

  static String? _known(AssistantTemplate template) {
    final v = template.values;
    final id = template.templateId;
    if (id.startsWith('error.')) return _error(id.substring(6), v);
    return switch (id) {
      'answer.text' => _str(v['text']) ?? '답변을 만들지 못했어요.',
      'greeting.default' => '안녕하세요. 장소 찾기, 환율 계산, 번역처럼 여행에 필요한 일을 말씀해 주세요.',
      'place.found' => _placeFound(v),
      'place.showFailed' => '지도에 장소를 보여 드리지 못했어요.',
      'place.empty' =>
        _str(v['label']) == null
            ? '조건에 맞는 장소를 찾지 못했어요.'
            : '${_quote(v['label'])} 조건에 맞는 장소를 찾지 못했어요.',
      'place.hours' => placeHours(
        _str(v['name']),
        PlaceOpeningHours.tryParse(v['openingHours']),
      ),
      'place.detail' => _placeDetail(v),
      'exchange.converted' => '환율로 계산했어요.',
      'exchange.calculateFailed' => '금액을 계산하지 못했어요.',
      'exchange.rate' => _exchangeRate(v),
      'crypto.price' => _cryptoPrice(v),
      'translation.result' => _str(v['translatedText']) ?? '번역문을 받지 못했어요.',
      'app.opened' => '${_target(v['target'])} 화면을 열었어요.',
      'app.openFailed' => '${_target(v['target'])} 화면을 열지 못했어요.',
      'ask.region' => '어느 지역에서 찾을까요?',
      'ask.placeType' => '어떤 곳을 찾을까요? 예를 들어 카페, 식당처럼 말씀해 주세요.',
      'ask.place' => '어느 장소를 말씀하시는 건가요?',
      'ask.amount' => '얼마를 계산할까요? 금액을 말씀해 주세요.',
      'ask.currency' => '어느 통화를 말씀하시는 건가요?',
      'ask.coin' => '어떤 코인의 시세를 알려 드릴까요?',
      'ask.translationText' => '어떤 문장을 번역할까요?',
      'ask.targetLanguage' => '어느 언어로 번역할까요?',
      'ask.target' => '어느 화면을 열까요?',
      'ask.location' => '현재 위치를 보내 주시면 근처에서 찾아 드릴게요.',
      'ask.reference' => '어느 장소를 말씀하시는지 알려 주세요. 지도에서 장소를 고르셔도 돼요.',
      'ask.rephrase' => '잘 이해하지 못했어요. 다른 표현으로 다시 말씀해 주세요.',
      'ask.continue' => '이어서 ${_intent(v['intent'])}도 할까요?',
      'ask.openScreen' => '${_target(v['target'])} 화면을 열어 드릴까요?',
      'ask.gaveUp' => '필요한 내용을 확인하지 못해 여기서 멈출게요. 처음부터 다시 말씀해 주세요.',
      'pending.declined' => '알겠어요. 다른 도움이 필요하면 말씀해 주세요.',
      'choice.currency' => _currencyLabel(_str(v['currency'])),
      'choice.place' => _str(v['name']) ?? '장소',
      'choice.accept' => '네',
      'choice.decline' => '아니요',
      'unsupported.outOfScope' => '그 일은 제가 도와드릴 수 없어요.',
      'unsupported.realtime' => '실시간 정보는 아직 확인할 수 없어요.',
      'unsupported.notYet' => '그 일은 아직 제가 할 수 없어요.',
      'unsupported.refused' => '그 요청은 도와드릴 수 없어요.',
      'unsupported.cryptoCurrency' => '코인 시세는 원화(KRW)로만 알려 드릴 수 있어요.',
      'unsupported.coin' => '그 코인은 시세를 알려 드릴 수 없어요.',
      'unsupported.language' => '그 언어로는 번역할 수 없어요.',
      _ => null,
    };
  }

  static String _fallback(String? status, [String? templateId]) {
    if (templateId != null && templateId.startsWith('ask.')) {
      return '조금 더 자세히 말씀해 주세요.';
    }
    return switch (status) {
      AssistantResponse.completed => '요청을 처리했어요.',
      AssistantResponse.needsAppAction => '요청을 처리했어요.',
      AssistantResponse.needsInput => '조금 더 자세히 말씀해 주세요.',
      AssistantResponse.unsupported => '그 일은 아직 제가 할 수 없어요.',
      AssistantResponse.cancelled => cancelled,
      _ => '요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.',
    };
  }

  static String _error(
    String code,
    Map<String, dynamic> values,
  ) => switch (code) {
    'ASSISTANT_MODEL_UNAVAILABLE' =>
      '지금은 말씀을 이해하는 기능을 쓸 수 없어요. 잠시 후 다시 시도해 주세요.',
    'ASSISTANT_NOT_UNDERSTOOD' => '말씀을 이해하지 못했어요. 다른 표현으로 다시 말씀해 주세요.',
    'ASSISTANT_TIMEOUT' => '처리가 늦어져 멈췄어요. 다시 시도해 주세요.',
    'ASSISTANT_PENDING_ENDED' => '이미 끝난 질문이에요. 다시 말씀해 주세요.',
    'TOOL_LIMIT_REACHED' => '요청이 많아요. 잠시 후 다시 시도해 주세요.',
    'PLACE_NOT_FOUND' => '그 장소를 찾지 못했어요.',
    'PLACES_PROVIDER_UNAVAILABLE' => '지금은 장소 정보를 불러올 수 없어요. 잠시 후 다시 시도해 주세요.',
    'EXCHANGE_PROVIDER_UNAVAILABLE' => '지금은 환율을 불러올 수 없어요. 잠시 후 다시 시도해 주세요.',
    'CRYPTO_PROVIDER_UNAVAILABLE' => '지금은 코인 시세를 불러올 수 없어요. 잠시 후 다시 시도해 주세요.',
    'TRANSLATION_PROVIDER_UNAVAILABLE' => '지금은 번역할 수 없어요. 잠시 후 다시 시도해 주세요.',
    _ => '요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.',
  };

  /// 영업시간 답(backend/docs/assistant-api/results.md 7절 표). 시각은 장소 현지 시간이다.
  static String placeHours(String? name, PlaceOpeningHours? hours) {
    final subject = name == null ? '이곳은' : '$name${_josa(name, '은', '는')}';
    if (hours == null) {
      return '${name ?? '이곳'}의 영업시간을 확인할 수 없어요.';
    }
    final close = hours.nextCloseAt;
    final open = hours.nextOpenAt;
    final last = hours.lastCloseAt;
    return switch (hours.status) {
      OpeningStatus.open24Hours => '$subject 24시간 영업해요.',
      OpeningStatus.open when close == null =>
        '지금 영업 중이지만 몇 시까지 하는지는 확인할 수 없어요.',
      OpeningStatus.open when open != null =>
        '$subject ${_time(close!)}부터 브레이크 타임이고, ${_time(open)}에 다시 열어'
            '${last == null ? '요.' : ' ${_time(last)}까지 해요.'}',
      OpeningStatus.open =>
        '$subject ${close!.dayOffset == 0 ? '오늘 ' : ''}${_time(close)}까지 해요.',
      OpeningStatus.onBreak when open == null =>
        '지금은 브레이크 타임이에요. 다시 여는 시각은 확인할 수 없어요.',
      OpeningStatus.onBreak =>
        '지금은 브레이크 타임이에요. ${_time(open!)}에 다시 열어'
            '${last == null ? '요.' : ' ${_time(last)}까지 해요.'}',
      OpeningStatus.closed when open == null =>
        '지금은 영업이 끝났고, 언제 다시 여는지는 확인할 수 없어요.',
      OpeningStatus.closed => '지금은 영업이 끝났어요. ${_time(open!)}에 열어요.',
      OpeningStatus.unknown => '${name ?? '이곳'}의 영업시간을 확인할 수 없어요.',
    };
  }

  /// 환산 결과. 금액 계산은 호출한 쪽(ExchangeCalculator)이 한다.
  static String exchangeConverted({
    required double amount,
    required String fromCurrency,
    required double converted,
    required String toCurrency,
    String? rateDate,
    bool stale = false,
  }) {
    final base =
        '${_amount(amount, fromCurrency)} $fromCurrency${_josa(fromCurrency, '은', '는')} 약 '
        '${_amount(converted, toCurrency)} $toCurrency${_josa(toCurrency, '이에요', '예요')}.';
    return '$base${_rateNote(rateDate, stale)}';
  }

  static String _placeFound(Map<String, dynamic> v) {
    final count = v['count'];
    final label = _str(v['label']);
    final minutes = v['walkingMinutes'];
    final radius = v['radiusMeters'];
    final range = minutes is num
        ? '걸어서 약 ${minutes.toInt()}분 거리 안에서 '
        : radius is num
        ? '${_distance(radius.toInt())} 안에서 '
        : '';
    final what = label == null ? '장소' : _quote(label);
    final found = count is num
        ? '$range$what ${count.toInt()}곳을 지도에 표시했어요.'
        : '$range$what${_josa(what, '을', '를')} 지도에 표시했어요.';
    // 도보 시간은 분당 80m로 어림한 값이다(계약 5절).
    return minutes is num ? '$found 걸어서 걸리는 시간은 어림값이에요.' : found;
  }

  static String _placeDetail(Map<String, dynamic> v) {
    final name = _str(v['name']) ?? '이곳';
    final address = _str(v['address']);
    final rating = v['rating'];
    final hours = PlaceOpeningHours.tryParse(v['openingHours']);
    final lines = <String>[
      '$name${_josa(name, '은', '는')} 이런 곳이에요.',
      '주소: ${address ?? '정보 없음'}',
      '평점: ${rating is num ? rating.toStringAsFixed(1) : '정보 없음'}',
      if (hours != null) placeHours(name, hours),
    ];
    return lines.join('\n');
  }

  static String _exchangeRate(Map<String, dynamic> v) {
    final base = _str(v['base']) ?? '';
    final target = _str(v['target']) ?? '';
    final rate = v['rate'];
    if (rate is! num) return '환율을 확인하지 못했어요.';
    return '1 $base${_josa(base, '은', '는')} '
        '${_amount(rate.toDouble(), target, precise: true)} '
        '$target${_josa(target, '이에요', '예요')}.${_rateNote(_str(v['rateDate']), v['stale'] == true)}';
  }

  static String _cryptoPrice(Map<String, dynamic> v) {
    final symbol = _str(v['symbol']) ?? '';
    final price = v['price'];
    if (price is! num) return '시세를 확인하지 못했어요.';
    final stale = v['stale'] == true ? ' 최신 시세를 받지 못해 마지막으로 확인한 값이에요.' : '';
    return '$symbol 시세는 ${_amount(price.toDouble(), 'KRW')}원이에요.$stale';
  }

  static String _rateNote(String? rateDate, bool stale) {
    final date = rateDate == null ? '' : ' $rateDate 기준 환율이에요.';
    return stale ? '$date 최신 환율을 받지 못해 마지막으로 확인한 값이에요.' : date;
  }

  static String _target(Object? target) => switch (target) {
    'exchange' => '환율',
    'map' => '지도',
    'translation' => '번역',
    'schedule' => '일정',
    'duty_free' => '면세',
    'photo_translation' => '사진 번역',
    'voice_translation' => '음성 번역',
    _ => '요청한',
  };

  static String _intent(Object? intent) => switch (intent) {
    'place.search' || 'place.nearby' => '장소 찾기',
    'place.detail' => '장소 정보 확인',
    'exchange.convert' => '환율 계산',
    'exchange.rate' => '환율 확인',
    'crypto.price' => '코인 시세 확인',
    'translate.text' => '번역',
    'app.open' => '화면 열기',
    'general.question' => '질문 답변',
    _ => '다음 요청',
  };

  static String _currencyLabel(String? code) => switch (code) {
    'USD' => '미국 달러(USD)',
    'AUD' => '호주 달러(AUD)',
    'CAD' => '캐나다 달러(CAD)',
    'HKD' => '홍콩 달러(HKD)',
    'SGD' => '싱가포르 달러(SGD)',
    'NZD' => '뉴질랜드 달러(NZD)',
    'TWD' => '대만 달러(TWD)',
    'JPY' => '일본 엔(JPY)',
    'CNY' => '중국 위안(CNY)',
    null => '통화',
    _ => code,
  };

  // 소수점이 없는 통화는 정수로, 나머지는 소수 둘째 자리까지 쓴다.
  static const Set<String> _wholeCurrencies = {
    'KRW',
    'JPY',
    'VND',
    'IDR',
    'HUF',
    'ISK',
    'CLP',
    'TWD',
  };

  static String _amount(double value, String currency, {bool precise = false}) {
    if (precise && value.abs() < 1) {
      return NumberFormat('#,##0.####', 'en_US').format(value);
    }
    final pattern = _wholeCurrencies.contains(currency) && !precise
        ? '#,##0'
        : '#,##0.##';
    return NumberFormat(pattern, 'en_US').format(value);
  }

  static String _distance(int meters) => meters >= 1000
      ? '${NumberFormat('#,##0.#', 'en_US').format(meters / 1000)}km'
      : '${meters}m';

  static String _wait(int seconds) =>
      seconds >= 60 ? '${(seconds / 60).ceil()}분' : '$seconds초';

  static String _time(PlaceLocalTime value) => switch (value.dayOffset) {
    0 => value.time,
    1 => '내일 ${value.time}',
    _ => '${value.month}월 ${value.day}일 ${value.time}',
  };

  static String? _str(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  static String _quote(Object? value) => '‘${_str(value) ?? ''}’';

  /// 앞말의 받침에 따라 조사를 고른다(은/는, 을/를, 이에요/예요).
  /// 받침을 알 수 없으면(한자 등) "은(는)"처럼 둘 다 적는다.
  static String _josa(String word, String withFinal, String withoutFinal) =>
      switch (_hasFinalConsonant(word)) {
        true => withFinal,
        false => withoutFinal,
        null => '$withFinal($withoutFinal)',
      };

  // 끝에 붙은 따옴표·괄호·문장부호는 읽지 않는다("‘카페’", "라멘집(본점)").
  static final RegExp _trailingMarks = RegExp(
    '[\\s\'"‘’“”()\\[\\]「」『』.,!?·-]+\$',
  );

  // 영문 대문자 약어는 글자 이름으로 읽는다(EUR=이유알, KRW=케이알더블유). L·M·N·R만 받침이 있다.
  static final RegExp _acronym = RegExp(r'^[A-Z]+$');

  /// 받침이 있으면 true, 없으면 false, 알 수 없으면 null.
  static bool? _hasFinalConsonant(String word) {
    final text = word.replaceAll(_trailingMarks, '');
    if (text.isEmpty) return null;
    final last = text[text.length - 1];
    final code = last.codeUnitAt(0);
    if (code >= 0xAC00 && code <= 0xD7A3) return (code - 0xAC00) % 28 != 0;
    // 숫자 읽기: 영·일·삼·육·칠·팔은 받침이 있다.
    const digitsWithFinal = '013678';
    if (RegExp(r'[0-9]').hasMatch(last)) return digitsWithFinal.contains(last);
    final token = text.split(RegExp(r'[^A-Za-z]')).last;
    if (token.isNotEmpty &&
        token == text.substring(text.length - token.length)) {
      if (_acronym.hasMatch(token)) return 'LMNR'.contains(last);
      // 영어 단어는 l·m·n(ng 포함)으로 끝나면 받침으로 옮긴다(Hotel 호텔, Ramen 라멘, Cafe 카페).
      return 'lmnLMN'.contains(last);
    }
    // 일본어 가나는 ン·ん으로 끝날 때만 받침(ㄴ)이 있다. 한자 등은 알 수 없다.
    if (code >= 0x3040 && code <= 0x30FF) return last == 'ん' || last == 'ン';
    return null;
  }
}
