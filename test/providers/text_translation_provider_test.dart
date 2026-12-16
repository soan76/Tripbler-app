// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/network/api_exception.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/text_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/repositories/auth/auth_exceptions.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_text_translation_api.dart';
import '../helpers/text_translation_harness.dart';

void main() {
  const run = runTextTranslation;
  const read = readTextTranslation;
  const type = typeText;

  test('입력이 0.8초 멈춰야 번역하고 다시 입력하면 처음부터 센다', () {
    run((async, c, service, _) {
      type(c, 'hel');
      async.elapse(const Duration(milliseconds: 700));
      type(c, 'hello');
      async.elapse(const Duration(milliseconds: 799));
      expect(service.calls, isEmpty);
      async.elapse(const Duration(milliseconds: 1));
      expect(service.calls, ['hello']);
      expect(read(c).status, TextTranslationStatus.completed);
      expect(read(c).result, '통:hello');
    });
  });

  test('늦게 온 이전 결과는 쓰지 않는다', () {
    run((async, c, service, _) {
      service.hold = true;
      type(c, 'one');
      async.elapse(const Duration(seconds: 1));
      type(c, 'two');
      async.elapse(const Duration(seconds: 1));
      service.pending['two']!.complete('둘');
      async.flushMicrotasks();
      service.pending['one']!.complete('하나');
      async.flushMicrotasks();
      expect(read(c).result, '둘');
    });
  });

  test('빈칸뿐이면 결과를 지우고 진행 중이던 번역도 버린다', () {
    run((async, c, service, _) {
      service.hold = true;
      type(c, 'one');
      async.elapse(const Duration(seconds: 1));
      type(c, '  \n');
      expect(read(c).status, TextTranslationStatus.idle);
      service.pending['one']!.complete('하나');
      async.elapse(const Duration(seconds: 1));
      expect(read(c).status, TextTranslationStatus.idle);
      expect(read(c).result, isEmpty);
    });
  });

  test('조건이 직전 번역과 같으면 다시 요청하지 않는다', () {
    run((async, c, service, _) {
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      type(c, 'hello!');
      type(c, 'hello ');
      async.elapse(const Duration(seconds: 1));
      expect(service.calls, ['hello']);
      expect(read(c).status, TextTranslationStatus.completed);
    });
  });

  test('언어를 교환하면 기다리지 않고 한 번만 다시 번역한다', () {
    run((async, c, service, _) {
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      c
          .read(photoTranslationProvider.notifier)
          .changeLanguages(source: 'ko', target: 'en');
      async.elapse(const Duration(milliseconds: 1));
      expect(service.calls, hasLength(2));
    });
  });

  test('실패하면 이전 결과를 남기고 다시 시도할 수 있다', () {
    run((async, c, service, _) {
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      service.errors['bye'] = const ApiException(message: '연결 실패');
      type(c, 'bye');
      async.elapse(const Duration(seconds: 1));
      expect(read(c).status, TextTranslationStatus.failed);
      expect(read(c).errorMessage, '연결 실패');
      expect(read(c).result, '통:hello');

      service.errors.clear();
      c.read(textTranslationProvider.notifier).retry();
      async.elapse(const Duration(milliseconds: 1));
      expect(read(c).status, TextTranslationStatus.completed);
      expect(read(c).result, '통:bye');
    });
  });

  test('로그인 세션이 바뀌면 글과 결과를 비우고, 같은 글을 다시 입력하면 번역한다', () {
    run((async, c, service, _) {
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      service.hold = true;
      type(c, 'next');
      async.elapse(const Duration(seconds: 1));
      (c.read(authProvider.notifier) as FakeAuthNotifier).signOut();
      async.flushMicrotasks();
      expect(read(c).status, TextTranslationStatus.idle);
      expect(read(c).result, isEmpty);
      expect(c.read(textTranslationProvider.notifier).text, isEmpty);
      service.pending['next']!.complete('늦음');
      async.flushMicrotasks();
      expect(read(c).result, isEmpty);

      service.hold = false;
      type(c, 'next');
      async.elapse(const Duration(seconds: 1));
      expect(read(c).result, '통:next');
    });
  });

  test('5000자를 넘으면 요청하지 않고 알린다', () {
    run((async, c, service, _) {
      type(c, 'a' * 5001);
      async.elapse(const Duration(seconds: 1));
      expect(service.calls, isEmpty);
      expect(read(c).errorMessage, TextTranslationNotifier.tooLongMessage);
    });
  });

  test('모델을 바꾸면 그 ID로 바로 다시 번역하고, 실제 쓴 모델을 알린다', () {
    run((async, c, service, _) {
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      expect(service.modelIds, [null]);
      expect(service.headers, ['Bearer t']);
      expect(read(c).usedModel?.name, 'Gemini X');

      c.read(translationModelProvider.notifier).select('gpt-x');
      async.elapse(const Duration(milliseconds: 1));
      expect(service.modelIds, [null, 'gpt-x']);
      expect(read(c).usedModel?.name, 'GPT X');
    });
  });

  test('고르기 전에는 첫 모델을 보이되 서버가 모델을 정하게 하고, 로그아웃하면 비운다', () {
    run((async, c, service, _) {
      c.listen(translationModelListProvider, (_, _) {});
      async.flushMicrotasks();
      expect(c.read(translationModelProvider), 'gemini-x');
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      expect(service.modelIds, [null]);

      (c.read(authProvider.notifier) as FakeAuthNotifier).signOut();
      async.flushMicrotasks();
      expect(c.read(translationModelProvider), isNull);
    });
  });

  test('기본으로 보이던 모델을 직접 고르면 그 모델로 다시 번역하고, 또 고르면 번역하지 않는다', () {
    run((async, c, service, _) {
      c.listen(translationModelListProvider, (_, _) {});
      async.flushMicrotasks();
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      expect(service.modelIds, [null]);

      for (var i = 0; i < 2; i++) {
        c.read(translationModelProvider.notifier).select('gemini-x');
        async.elapse(const Duration(seconds: 1));
        expect(service.modelIds, [null, 'gemini-x']);
      }
    });
  });

  test('번역 중에 목록을 받아 기본 모델이 정해져도 다시 요청하지 않는다', () {
    run((async, c, service, _) {
      service.hold = true;
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      c.listen(translationModelListProvider, (_, _) {});
      async.elapse(const Duration(seconds: 1));
      expect(c.read(translationModelProvider), 'gemini-x');
      expect(service.modelIds, [null]);
      service.pending['hello']!.complete('안녕');
      async.flushMicrotasks();
      expect(read(c).result, '안녕');
    });
  });

  test('서버 목록이 비면 모델을 비운다', () {
    run((async, c, service, _) {
      c.listen(translationModelListProvider, (_, _) {});
      async.flushMicrotasks();
      expect(c.read(translationModelProvider), 'gemini-x');

      service.models = const [];
      c.invalidate(translationModelListProvider);
      async.elapse(const Duration(milliseconds: 1));
      expect(c.read(translationModelProvider), isNull);
    });
  });

  test('로그인하지 않았으면 목록을 받아도 모델을 정하지 않는다', () {
    run((async, c, service, _) {
      (c.read(authProvider.notifier) as FakeAuthNotifier).signOut();
      c.listen(translationModelListProvider, (_, _) {});
      async.flushMicrotasks();
      expect(c.read(translationModelProvider), isNull);
    });
  });

  test('로그아웃하면 고른 모델을 비운다', () {
    run((async, c, service, _) {
      c.read(translationModelProvider.notifier).select('gpt-x');
      (c.read(authProvider.notifier) as FakeAuthNotifier).signOut();
      async.flushMicrotasks();
      expect(c.read(translationModelProvider), isNull);
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      expect(service.modelIds, [null]);
      expect(read(c).status, TextTranslationStatus.completed);
    });
  });

  test('로그인하지 않았으면 인증 없이 요청한다', () {
    run((async, c, service, _) {
      (c.read(authProvider.notifier) as FakeAuthNotifier).signOut();
      async.flushMicrotasks();
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      expect(service.headers, [null]);
    });
  });

  test('고른 모델이 서버에서 사라지면 목록을 다시 받고 기본값으로 번역한다', () {
    run((async, c, service, _) {
      c.listen(translationModelListProvider, (_, _) {});
      async.flushMicrotasks();
      c.read(translationModelProvider.notifier).select('gpt-x');
      service.models = fakeTranslationModels.take(1).toList();
      service.chosenModelError = const ApiException(
        statusCode: 400,
        code: 'TRANSLATION_MODEL_NOT_AVAILABLE',
        message: '모델 없음',
      );
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      expect(service.modelsCalls, 2);
      expect(c.read(translationModelProvider), 'gemini-x');
      expect(service.modelIds, ['gpt-x', null]);
      expect(read(c).status, TextTranslationStatus.completed);
    });
  });

  test('목록을 다시 받다 실패하면 고른 모델을 유지한다', () {
    run((async, c, service, _) {
      c.listen(translationModelListProvider, (_, _) {});
      async.flushMicrotasks();
      c.read(translationModelProvider.notifier).select('gpt-x');
      service.modelsError = const ApiException(message: '연결 실패');
      c.invalidate(translationModelListProvider);
      async.elapse(const Duration(milliseconds: 1));
      expect(service.modelsCalls, 2);
      expect(c.read(translationModelProvider), 'gpt-x');
    });
  });

  group('로그인 상태에서 인증이 실패하면', () {
    late Object authError;

    void runWithAuthError(
      Object error,
      void Function(FakeAsync, ProviderContainer, FakeTextApi) body,
    ) {
      authError = error;
      fakeAsync((async) {
        final service = FakeTextApi();
        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            authProvider.overrideWith(FakeAuthNotifier.new),
            textTranslationApiServiceProvider.overrideWithValue(service),
            authorizedRequestRunnerProvider.overrideWithValue(
              <T>(Future<T> Function(String) request) async => throw authError,
            ),
          ],
        );
        container.listen(textTranslationProvider, (_, _) {});
        body(async, container, service);
        container.dispose();
        async.flushMicrotasks();
      });
    }

    test('정해진 모델이 없으면 로그인 없이 한 번 더 요청한다', () {
      runWithAuthError(const ApiException(statusCode: 500, message: 'x'), (
        async,
        c,
        service,
      ) {
        type(c, 'hello');
        async.elapse(const Duration(seconds: 1));
        expect(service.headers, [null]);
        expect(read(c).status, TextTranslationStatus.completed);
      });
    });

    test('모델이 정해졌으면 다시 요청하지 않는다', () {
      runWithAuthError(const ApiException(statusCode: 500, message: 'x'), (
        async,
        c,
        service,
      ) {
        c.read(translationModelProvider.notifier).select('gpt-x');
        type(c, 'hello');
        async.elapse(const Duration(seconds: 1));
        expect(service.calls, isEmpty);
        expect(read(c).status, TextTranslationStatus.failed);
      });
    });

    test('세션이 끝난 경우에는 다시 요청하지 않는다', () {
      runWithAuthError(const SessionExpiredException(), (async, c, service) {
        type(c, 'hello');
        async.elapse(const Duration(seconds: 1));
        expect(service.calls, isEmpty);
      });
    });
  });

  test('번역 자체가 실패하면 로그인 없이 다시 요청하지 않는다', () {
    run((async, c, service, _) {
      service.errors['hello'] = const ApiException(
        statusCode: 503,
        message: '장애',
      );
      type(c, 'hello');
      async.elapse(const Duration(seconds: 1));
      expect(service.headers, ['Bearer t']);
      expect(read(c).errorMessage, '장애');
    });
  });
}
