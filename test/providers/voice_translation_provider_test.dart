import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/network/api_exception.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/providers/translation/voice_translation_provider.dart';
import 'package:tripbler/services/speech_recognition_service.dart';
import 'package:tripbler/services/text_translation_api_service.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_text_translation_api.dart';
import '../helpers/voice_translation_harness.dart';

void main() {
  test('말을 시작하면 바로 카드를 만들고 인식 중인 글을 실시간으로 바꾼다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      expect(readVoice(c).listen, VoiceListenStatus.listening);
      expect(speech.localeIds, ['ko_XX']);
      expect(readVoice(c).cards, isEmpty, reason: '말소리가 오기 전에는 빈 카드를 만들지 않는다');

      speech.say('공항까지');
      expect(readVoice(c).cards.single.original, '공항까지');
      expect(readVoice(c).cards.single.status, VoiceCardStatus.listening);
      speech.say('공항까지 얼마나 걸려요?');
      expect(readVoice(c).cards.single.original, '공항까지 얼마나 걸려요?');
      expect(api.calls, isEmpty, reason: '확정 전에는 서버로 보내지 않는다');
    });
  });

  test('발화가 끝나면 번역을 기다리지 않고 다음 차례로 바꾸고 선택한 모델로 번역한다', () {
    runVoice((async, c, speech, api) {
      api.hold = true;
      c.read(translationModelProvider.notifier).select('gpt-x');
      startVoice(async, c);
      speech.say('안녕');
      speech.finish('안녕하세요');
      final card = readVoice(c).cards.single;
      expect(card.status, VoiceCardStatus.translating);
      expect(card.original, '안녕하세요');
      expect((card.sourceCode, card.targetCode), ('ko', 'en'));
      expect(card.modelId, 'gpt-x');
      expect(readVoice(c).speakingSource, isFalse);
      expect(readVoice(c).listen, VoiceListenStatus.idle);

      async.flushMicrotasks();
      expect(api.calls, ['안녕하세요']);
      expect(api.modelIds, ['gpt-x']);
      api.pending['안녕하세요']!.complete('Hello');
      async.flushMicrotasks();
      expect(readVoice(c).cards.single.status, VoiceCardStatus.completed);
      expect(readVoice(c).cards.single.translated, 'Hello');

      // 다음 발화는 상대 언어(영어)로 듣고 영어 → 한국어 카드를 새로 만든다.
      startVoice(async, c);
      expect(speech.localeIds.last, 'en_XX');
      speech.finish('Thank you');
      async.flushMicrotasks();
      expect(readVoice(c).cards, hasLength(2));
      expect(
        (
          readVoice(c).cards.last.sourceCode,
          readVoice(c).cards.last.targetCode,
        ),
        ('en', 'ko'),
      );
      expect(
        readVoice(c).cards.first.translated,
        'Hello',
        reason: '이전 카드는 유지한다',
      );
      expect(readVoice(c).speakingSource, isTrue);
    });
  });

  test('듣는 중에 마이크를 다시 누르면 확정해 번역하고, 확정 중에는 다시 눌러도 무시한다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      speech.say('얼마예요');
      voiceOf(c).toggle();
      async.flushMicrotasks();
      expect(speech.stops, 1);
      expect(readVoice(c).listen, VoiceListenStatus.stopping);
      voiceOf(c).toggle();
      async.flushMicrotasks();
      expect(speech.stops, 1);
      expect(speech.prepares, 1);

      speech.finish('얼마예요?');
      async.flushMicrotasks();
      expect(api.calls, ['얼마예요?']);
      expect(readVoice(c).cards.single.translated, '통:얼마예요?');
    });
  });

  test('아무 말도 인식하지 못하고 끝나면 카드 없이 안내하고 차례를 바꾸지 않는다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      speech.done();
      expect(readVoice(c).cards, isEmpty);
      expect(
        readVoice(c).notice?.message,
        VoiceTranslationNotifier.noSpeechMessage,
      );
      expect(readVoice(c).speakingSource, isTrue);
      expect(readVoice(c).listen, VoiceListenStatus.idle);

      startVoice(async, c);
      speech.say('어');
      speech.fail(noSpeech: true);
      expect(readVoice(c).cards, isEmpty, reason: '인식 실패면 듣던 카드도 지운다');
      expect(api.calls, isEmpty);
    });
  });

  test('화면 이탈 등으로 취소하면 확정 전 발화를 지우고 늦게 온 결과도 서버로 보내지 않는다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      speech.say('취소될 말');
      final late = speech.lastListener!;
      voiceOf(c).cancelListening();
      expect(speech.cancels, 1);
      expect(readVoice(c).cards, isEmpty);
      expect(readVoice(c).listen, VoiceListenStatus.idle);

      late(const SpeechFinal('취소될 말입니다'));
      async.flushMicrotasks();
      expect(readVoice(c).cards, isEmpty);
      expect(api.calls, isEmpty);
      expect(readVoice(c).speakingSource, isTrue);
    });
  });

  test('준비(권한 확인) 중에 취소하면 듣기를 시작하지 않는다', () {
    runVoice((async, c, speech, api) {
      voiceOf(c).toggle();
      expect(readVoice(c).listen, VoiceListenStatus.preparing);
      voiceOf(c).cancelListening();
      async.flushMicrotasks();
      expect(speech.localeIds, isEmpty);
      expect(readVoice(c).listen, VoiceListenStatus.idle);
    });
  });

  test('번역은 카드마다 독립이라 늦게 끝난 응답도 자기 카드에만 들어간다', () {
    runVoice((async, c, speech, api) {
      api.hold = true;
      startVoice(async, c);
      speech.finish('하나');
      startVoice(async, c);
      speech.finish('two');
      async.flushMicrotasks();
      expect(api.calls, ['하나', 'two']);

      api.pending['two']!.complete('둘');
      async.flushMicrotasks();
      expect(readVoice(c).cards[0].status, VoiceCardStatus.translating);
      expect(readVoice(c).cards[1].translated, '둘');
      api.pending['하나']!.complete('one');
      async.flushMicrotasks();
      expect(readVoice(c).cards.map((card) => card.translated), ['one', '둘']);
    });
  });

  test('실패한 카드는 같은 언어·모델로 다시 시도하고, 번역 중에는 다시 시도를 무시한다', () {
    runVoice((async, c, speech, api) {
      api.errors['안녕'] = const ApiException(statusCode: 500, message: '서버 오류');
      startVoice(async, c);
      speech.finish('안녕');
      async.flushMicrotasks();
      final failed = readVoice(c).cards.single;
      expect(failed.status, VoiceCardStatus.failed);
      expect(failed.errorMessage, '서버 오류');

      // 모델을 바꿔도 이 카드는 확정 때의 모델을 쓴다(새 카드부터 적용).
      c.read(translationModelProvider.notifier).select('gpt-x');
      api.errors.clear();
      api.hold = true;
      voiceOf(c).retry(failed.id);
      voiceOf(c).retry(failed.id);
      async.flushMicrotasks();
      expect(api.calls, ['안녕', '안녕']);
      expect(api.modelIds.last, isNull);
      expect(readVoice(c).cards.single.attempt, 1);
      api.pending['안녕']!.complete('Hi');
      async.flushMicrotasks();
      expect(readVoice(c).cards.single.translated, 'Hi');
      expect(readVoice(c).cards.single.errorMessage, isNull);
    });
  });

  test('상대가 말한 카드라는 표시는 듣기·확정·실패·다시 시도 뒤에도 남는다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      speech.finish('안녕');
      async.flushMicrotasks();
      expect(readVoice(c).cards.single.incoming, isFalse);

      api.errors['hello'] = const ApiException(statusCode: 500, message: '오류');
      startVoice(async, c);
      speech.say('hel');
      expect(readVoice(c).cards.last.incoming, isTrue);
      speech.finish('hello');
      async.flushMicrotasks();
      expect(readVoice(c).cards.last.status, VoiceCardStatus.failed);
      expect(readVoice(c).cards.last.incoming, isTrue);

      api.errors.clear();
      voiceOf(c).retry(readVoice(c).cards.last.id);
      async.flushMicrotasks();
      expect(readVoice(c).cards.last.status, VoiceCardStatus.completed);
      expect(readVoice(c).cards.last.incoming, isTrue);
    });
  });

  test('호출 한도를 넘으면 한도 안내를 보이고 자동으로 다시 보내지 않는다', () {
    runVoice((async, c, speech, api) {
      api.errors['많이'] = const ApiException(
        statusCode: 429,
        code: 'TOO_MANY_REQUESTS',
        message: '서버 문구',
      );
      c.read(translationModelProvider.notifier).select('gpt-x');
      startVoice(async, c);
      speech.finish('많이');
      async.elapse(const Duration(minutes: 1));
      final card = readVoice(c).cards.single;
      expect(card.status, VoiceCardStatus.failed);
      expect(card.rateLimited, isTrue);
      expect(card.errorMessage, VoiceTranslationNotifier.rateLimitMessage);
      expect(api.calls, ['많이']);
    });
  });

  test('모델을 직접 고르지 않았으면 서버가 모델을 정하게 하고 실제 쓴 모델을 보인다', () {
    runVoice((async, c, speech, api) {
      expect(c.read(translationModelProvider), 'gemini-x');
      startVoice(async, c);
      speech.finish('안녕');
      async.flushMicrotasks();
      expect(api.modelIds, [null]);
      expect(api.headers, ['Bearer t'], reason: '로그인 상태로 보내야 AI를 먼저 쓴다');
      final card = readVoice(c).cards.single;
      expect(card.modelId, isNull);
      expect(card.usedModel, isNotNull);
    });
  });

  test('로그인하지 않아 고를 모델이 없으면 한도 초과 때 서버 문구를 보인다', () {
    runVoice((async, c, speech, api) {
      (c.read(authProvider.notifier) as FakeAuthNotifier).signOut();
      async.flushMicrotasks();
      api.errors['많이'] = const ApiException(
        statusCode: 429,
        code: 'TOO_MANY_REQUESTS',
        message: '서버 문구',
      );
      startVoice(async, c);
      speech.finish('많이');
      async.flushMicrotasks();
      final card = readVoice(c).cards.single;
      expect(card.modelId, isNull);
      expect(card.status, VoiceCardStatus.failed);
      expect(card.rateLimited, isTrue);
      expect(card.errorMessage, '서버 문구');
    });
  });

  test('고른 모델이 사라져 실패하면 다시 시도할 때 지금 고른 모델을 쓴다', () {
    runVoice((async, c, speech, api) {
      api.errors['모델'] = const ApiException(
        statusCode: 400,
        code: TextTranslationApiService.modelNotAvailableCode,
        message: '없는 모델',
      );
      c.read(translationModelProvider.notifier).select('gpt-x');
      // 목록에서도 사라져 선택이 기본값으로 돌아간다.
      api.models = fakeTranslationModels.take(1).toList();
      startVoice(async, c);
      speech.finish('모델');
      async.elapse(const Duration(milliseconds: 1));
      expect(readVoice(c).cards.single.modelUnavailable, isTrue);
      expect(api.modelsCalls, 2, reason: '모델 목록을 다시 받는다');

      api.errors.clear();
      voiceOf(c).retry(readVoice(c).cards.single.id);
      async.flushMicrotasks();
      expect(api.modelIds, ['gpt-x', null]);
      expect(readVoice(c).cards.single.status, VoiceCardStatus.completed);
    });
  });

  test('로그인 세션이 바뀌면 대화를 비우고 이전 세션의 늦은 응답은 버린다', () {
    runVoice((async, c, speech, api) {
      api.hold = true;
      startVoice(async, c);
      speech.finish('비밀');
      async.flushMicrotasks();
      (c.read(authProvider.notifier) as FakeAuthNotifier).signOut();
      async.flushMicrotasks();
      expect(readVoice(c).cards, isEmpty);
      expect(readVoice(c).speakingSource, isTrue);

      api.pending['비밀']!.complete('secret');
      async.flushMicrotasks();
      expect(readVoice(c).cards, isEmpty);
    });
  });

  test('원문이 자동 감지이거나 두 언어가 같으면 듣기를 시작하지 않는다', () {
    runVoice(source: 'auto', target: 'ko', (async, c, speech, api) {
      startVoice(async, c);
      expect(speech.prepares, 0);
      expect(readVoice(c).listen, VoiceListenStatus.idle);
    });
  });

  test('언어를 바꾸면 듣던 발화는 버리고, 끝난 카드는 그대로 두고 새 카드부터 새 언어를 쓴다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      speech.finish('안녕');
      async.flushMicrotasks();
      startVoice(async, c);
      speech.say('Hel');
      c
          .read(photoTranslationProvider.notifier)
          .changeLanguages(source: 'ja', target: 'en');
      async.flushMicrotasks();
      expect(readVoice(c).cards, hasLength(1));
      expect(readVoice(c).cards.single.translated, '통:안녕');
      expect(readVoice(c).listen, VoiceListenStatus.idle);
      expect(api.calls, ['안녕']);

      // 차례는 번역 언어(영어)로 남아 있다.
      startVoice(async, c);
      speech.finish('Hello');
      async.flushMicrotasks();
      expect(
        (
          readVoice(c).cards.last.sourceCode,
          readVoice(c).cards.last.targetCode,
        ),
        ('en', 'ja'),
      );
    });
  });

  test('차례가 넘어간 뒤 위쪽 언어를 맞바꾸면 같은 사람이 이어서 말할 수 있다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      speech.finish('안녕');
      async.flushMicrotasks();
      c
          .read(photoTranslationProvider.notifier)
          .changeLanguages(source: 'en', target: 'ko');
      async.flushMicrotasks();
      startVoice(async, c);
      expect(speech.localeIds, ['ko_XX', 'ko_XX']);
    });
  });

  test('권한이 없거나 기기가 언어를 인식하지 못하면 이유를 알리고 듣지 않는다', () {
    runVoice((async, c, speech, api) {
      speech.availability = SpeechAvailability.permissionDenied;
      startVoice(async, c);
      expect(readVoice(c).issue, VoiceIssue.permissionDenied);
      expect(readVoice(c).listen, VoiceListenStatus.idle);

      speech.availability = SpeechAvailability.available;
      speech.unsupported.add('ko');
      startVoice(async, c);
      expect(readVoice(c).issue, VoiceIssue.localeUnavailable);
      expect(readVoice(c).issueLanguageCode, 'ko');
      expect(speech.localeIds, isEmpty);

      // 위쪽 언어를 맞바꾸면 안내를 지우고 영어로 들을 수 있다.
      c
          .read(photoTranslationProvider.notifier)
          .changeLanguages(source: 'en', target: 'ko');
      async.flushMicrotasks();
      expect(readVoice(c).issue, isNull);
      startVoice(async, c);
      expect(speech.localeIds, ['en_XX']);
    });
  });

  test('듣는 중 권한 오류가 나면 듣던 카드를 지우고 권한 안내를 보인다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      speech.say('말');
      speech.fail(permissionDenied: true);
      expect(readVoice(c).cards, isEmpty);
      expect(readVoice(c).issue, VoiceIssue.permissionDenied);
    });
  });
}
