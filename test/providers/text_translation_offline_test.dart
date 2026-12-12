// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/network/api_exception.dart';
import 'package:tripbler/core/network/connection_failure.dart';
import 'package:tripbler/providers/translation/text_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/repositories/auth/auth_exceptions.dart';
import 'package:tripbler/services/offline_photo_translation.dart';

import '../helpers/fake_text_translation_api.dart';
import '../helpers/text_translation_harness.dart';

// 글 번역의 온라인 우선·오프라인 자동 전환.

void main() {
  const run = runTextTranslation;
  const read = readTextTranslation;
  const type = typeText;

  test('연결할 수 없으면 기기에서 하나씩 번역하고, 기다리다 바뀐 글은 건너뛴다', () {
    run((async, c, service, offline) {
      for (final text in ['one', 'two', 'three']) {
        service.errors[text] = fakeUnreachable;
      }
      for (final text in ['one', 'two', 'three']) {
        type(c, text);
        async.elapse(const Duration(seconds: 1));
      }
      expect(offline.calls, ['one']);
      offline.pending.first.complete('하나');
      async.flushMicrotasks();
      expect(offline.calls, ['one', 'three']);
      offline.pending.last.complete('셋');
      async.flushMicrotasks();
      expect(read(c).result, '셋');
      expect(read(c).onDevice, isTrue);
      expect(service.calls, ['one', 'two', 'three']);
      expect(service.reachableCalls, 0);
    });
  });

  test('언어팩이 없으면 언어팩 안내를 알린다', () {
    run((async, c, service, offline) {
      service.errors['one'] = fakeUnreachable;
      offline.starts = false;
      type(c, 'one');
      async.elapse(const Duration(seconds: 1));
      offline.pending.single.completeError(
        const OfflineTranslationException(
          message: '언어팩 필요',
          needsLanguagePack: true,
        ),
      );
      async.flushMicrotasks();
      expect(read(c).status, TextTranslationStatus.failed);
      expect(read(c).needsLanguagePack, isTrue);
      expect(read(c).onDevice, isFalse);
    });
  });

  ApiException failure(ConnectionFailure kind) =>
      ApiException(message: '연결 문제', connectionFailure: kind);

  /// 연결할 수 없어 [text]를 기기에서 번역한 상태로 만든다.
  void translateOnDevice(
    FakeAsync async,
    ProviderContainer c,
    FakeTextApi service,
    FakeTextOffline offline,
    String text,
  ) {
    service.errors[text] = fakeUnreachable;
    type(c, text);
    async.elapse(const Duration(seconds: 1));
    offline.pending.last.complete('기기:$text');
    async.flushMicrotasks();
    service.errors.remove(text);
  }

  test('기기 번역 뒤 연결돼도 결과를 그대로 두고, 다음 번역부터 온라인을 쓴다', () {
    run((async, c, service, offline) {
      translateOnDevice(async, c, service, offline, 'one');
      expect(read(c).result, '기기:one');
      expect(read(c).usedModel, isNull);
      async.elapse(const Duration(minutes: 1));
      expect(service.calls, ['one']);

      // 모델만 바꿔도 다음 번역이다. 온라인이 끝날 때까지 오프라인 안내를 남긴다.
      service.hold = true;
      c.read(translationModelProvider.notifier).select('gpt-x');
      async.elapse(const Duration(milliseconds: 1));
      expect(read(c).status, TextTranslationStatus.translating);
      expect(read(c).onDevice, isTrue);
      service.pending['one']!.complete('하나');
      async.flushMicrotasks();
      expect(read(c).result, '하나');
      expect(read(c).onDevice, isFalse);
      expect(offline.calls, ['one']);
    });
  });

  test('기기 번역은 같은 조건이어도 다시 시도하면 온라인으로 요청한다', () {
    run((async, c, service, offline) {
      translateOnDevice(async, c, service, offline, 'one');
      c.read(textTranslationProvider.notifier).retry();
      async.elapse(const Duration(milliseconds: 1));
      expect(service.calls, ['one', 'one']);
      expect(read(c).result, '통:one');
    });
  });

  test('기기 번역 뒤 글을 비우거나 서버 오류가 나면 오프라인 안내를 지운다', () {
    run((async, c, service, offline) {
      translateOnDevice(async, c, service, offline, 'one');
      service.errors['two'] = const ApiException(
        statusCode: 503,
        message: '장애',
      );
      type(c, 'two');
      async.elapse(const Duration(seconds: 1));
      expect(read(c).status, TextTranslationStatus.failed);
      expect(read(c).onDevice, isFalse);
      expect(read(c).result, '기기:one');

      translateOnDevice(async, c, service, offline, 'three');
      expect(read(c).onDevice, isTrue);
      type(c, '');
      expect(read(c).onDevice, isFalse);
    });
  });

  test('서버·인증 오류와 연결 거부는 기기 번역으로 바꾸지 않는다', () {
    for (final error in [
      const ApiException(statusCode: 401, message: 'x'),
      const ApiException(statusCode: 429, message: 'x'),
      const ApiException(statusCode: 503, message: 'x'),
      const ApiException(message: 'x'),
      failure(ConnectionFailure.rejected),
      const SessionExpiredException(),
    ]) {
      run((async, c, service, offline) {
        service.errors['one'] = error;
        type(c, 'one');
        async.elapse(const Duration(seconds: 1));
        expect(read(c).status, TextTranslationStatus.failed, reason: '$error');
        expect(offline.calls, isEmpty, reason: '$error');
        expect(service.reachableCalls, 0, reason: '$error');
      });
    }
  });

  test('연결할 수 없어 받지 못한 모델 목록은 온라인 번역에 성공하면 다시 받고, 끝난 번역은 그대로 둔다', () {
    run((async, c, service, offline) {
      service.modelsError = fakeUnreachable;
      c.listen(translationModelListProvider, (_, _) {});
      async.flushMicrotasks();
      translateOnDevice(async, c, service, offline, 'one');
      expect(service.modelsCalls, 1);

      service.modelsError = null;
      type(c, 'two');
      async.elapse(const Duration(seconds: 2));
      expect(service.modelsCalls, 2);
      expect(c.read(translationModelProvider), 'gemini-x');
      expect(service.calls, ['one', 'two']);
      expect(read(c).result, '통:two');
    });
  });

  test('응답을 기다리다 글이 바뀌면 이전 요청의 연결을 확인하지 않는다', () {
    run((async, c, service, offline) {
      service
        ..hold = true
        ..reachable = false;
      type(c, 'one');
      async.elapse(const Duration(seconds: 5));
      type(c, '');
      async.elapse(const Duration(seconds: 30));
      expect(service.reachableCalls, 0);
      expect(offline.calls, isEmpty);
    });
  });
}
