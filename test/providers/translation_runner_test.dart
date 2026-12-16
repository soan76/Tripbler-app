// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/providers/translation/translation_runner.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_text_translation_api.dart';
import '../helpers/text_translation_harness.dart' show FakeTextOffline;

TranslationRequest _request(String text, {String source = 'ko'}) =>
    TranslationRequest(text: text, source: source, target: 'en', modelId: null);

void _run(
  void Function(
    FakeAsync async,
    TranslationRunner runner,
    FakeTextApi api,
    FakeTextOffline offline,
  )
  body,
) {
  fakeAsync((async) {
    final api = FakeTextApi();
    final offline = FakeTextOffline();
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        authProvider.overrideWith(FakeAuthNotifier.new),
        textTranslationApiServiceProvider.overrideWithValue(api),
        authorizedRequestRunnerProvider.overrideWithValue(
          <T>(Future<T> Function(String) request) => request('Bearer t'),
        ),
        offlinePhotoTranslationProvider.overrideWithValue(offline),
      ],
    );
    body(async, c.read(translationRunnerProvider), api, offline);
    c.dispose();
    async.flushMicrotasks();
  });
}

void main() {
  test('원문과 번역 언어가 같으면 서버에 보내지 않고 원문을 돌려준다', () {
    _run((async, runner, api, _) {
      String? text;
      runner
          .run(_request('hi', source: 'en'), isNeeded: () => true)
          .then((value) => text = value.$1.text);
      async.flushMicrotasks();
      expect(text, 'hi');
      expect(api.calls, isEmpty);
    });
  });

  test('요청마다 isNeeded를 따로 보아, 한 요청을 버려도 다른 요청은 끝까지 받는다', () {
    _run((async, runner, api, _) {
      api.hold = true;
      final results = <String>[];
      var firstNeeded = true;
      runner
          .run(_request('one'), isNeeded: () => firstNeeded)
          .then((value) => results.add(value.$1.text));
      runner
          .run(_request('two'), isNeeded: () => true)
          .then((value) => results.add(value.$1.text));
      async.flushMicrotasks();
      firstNeeded = false;
      api.pending['two']!.complete('둘');
      api.pending['one']!.complete('하나');
      async.flushMicrotasks();
      // Runner는 결과를 버리지 않는다. 쓸지 말지는 부르는 쪽(isNeeded를 넘긴 쪽)이 정한다.
      expect(results, ['둘', '하나']);
    });
  });

  test('연결할 수 없으면 기기 번역을 한 번에 하나씩 하고, 필요 없어진 요청은 시작하지 않는다', () {
    _run((async, runner, api, offline) {
      api.errors['one'] = fakeUnreachable;
      api.errors['two'] = fakeUnreachable;
      api.errors['three'] = fakeUnreachable;
      var twoNeeded = true;
      final starts = <String>[];
      final results = <String>[];
      for (final text in ['one', 'two', 'three']) {
        runner
            .run(
              _request(text),
              isNeeded: () => text != 'two' || twoNeeded,
              onDeviceStart: () => starts.add(text),
            )
            .then((value) => results.add(value.$1.text));
      }
      async.flushMicrotasks();
      expect(offline.calls, ['one'], reason: '앞 번역이 끝나기 전에는 다음을 시작하지 않는다');
      twoNeeded = false;
      offline.pending.single.complete('기기:one');
      async.flushMicrotasks();
      expect(offline.calls, ['one', 'three']);
      expect(starts, ['one', 'three']);
      offline.pending.last.complete('기기:three');
      async.flushMicrotasks();
      expect(results, ['기기:one', '', '기기:three']);
    });
  });
}
