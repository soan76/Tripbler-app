import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/translation/photo_paragraphs.dart';
import 'package:tripbler/models/translation/photo_translation_result.dart';
import 'package:tripbler/services/offline_photo_translation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('google_mlkit_on_device_translator');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const paragraphs = [
    OcrParagraph(id: 'p1', text: 'Soup', box: Rect.fromLTWH(0, 0, 40, 20)),
  ];

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('언어팩이 없으면 번역 호출이나 자동 다운로드를 하지 않는다', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return false;
    });

    await expectLater(
      OfflinePhotoTranslation().translate(paragraphs, 'en', 'ko'),
      throwsA(
        isA<OfflineTranslationException>()
            .having((e) => e.needsLanguagePack, 'needsLanguagePack', isTrue)
            .having((e) => e.retryable, 'retryable', isTrue)
            .having(
              (e) => e.message,
              'message',
              '오프라인 번역에는 한국어 언어팩이 필요해요. '
                  '인터넷에 연결한 뒤 번역 기본 화면에서 내려받아 주세요.',
            ),
      ),
    );
    expect(calls, ['nlp#manageLanguageModelModels']);
  });

  test('글 번역은 없는 언어팩을 모두 알리고 시작했다고 알리지 않는다', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    var started = false;
    await expectLater(
      OfflinePhotoTranslation().translateText(
        'こんにちは',
        'ja',
        'ko',
        onStart: () => started = true,
      ),
      throwsA(
        isA<OfflineTranslationException>().having(
          (e) => e.message,
          'message',
          '오프라인 번역에는 일본어·한국어 언어팩이 필요해요. 인터넷에 연결한 뒤 내려받아 주세요.',
        ),
      ),
    );
    expect(started, isFalse);
  });

  Matcher offlineFailure(String messagePart) => throwsA(
    isA<OfflineTranslationException>()
        .having((e) => e.message, 'message', contains(messagePart))
        .having((e) => e.retryable, 'retryable', isFalse),
  );

  test('번역 언어를 지원하지 않으면 원문 감지 실패가 아니라 번역 언어 안내를 한다', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return true;
    });

    await expectLater(
      OfflinePhotoTranslation().translate(paragraphs, 'en', 'fr'),
      offlineFailure('로만 번역할 수 있습니다'),
    );
    expect(calls, isEmpty);
  });

  test('고른 원문 언어를 지원하지 않으면 원문 언어 안내를 한다', () async {
    await expectLater(
      OfflinePhotoTranslation().translate(paragraphs, 'fr', 'ko'),
      offlineFailure('원문만 번역할 수 있습니다'),
    );
  });

  test('자동 감지가 실패하면 원문 언어를 고르라고 안내한다', () async {
    const identifier = MethodChannel('google_mlkit_language_identifier');
    messenger.setMockMethodCallHandler(identifier, (call) async {
      return call.method == 'nlp#startLanguageIdentifier' ? 'und' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(identifier, null));

    await expectLater(
      OfflinePhotoTranslation().translate(paragraphs, 'auto', 'ko'),
      offlineFailure('원문 언어를 감지하지 못했습니다'),
    );
  });

  test('언어팩을 내려받는 중이면 다시 시도할 수 있는 실패로 알린다', () async {
    final download = Completer<Object?>();
    messenger.setMockMethodCallHandler(channel, (call) => download.future);
    final service = OfflinePhotoTranslation();

    final installing = service.changeInstallation('ja', install: true);
    await expectLater(
      service.translate(paragraphs, 'en', 'ko'),
      throwsA(
        isA<OfflineTranslationException>()
            .having((e) => e.retryable, 'retryable', isTrue)
            .having((e) => e.message, 'message', contains('언어팩을 내려받는 중이에요')),
      ),
    );
    download.complete('success');
    expect(await installing, isTrue);
  });

  test('버린 번역은 남은 문단을 멈추고, 다음 번역은 기다렸다가 시작한다', () async {
    final first = Completer<Object?>();
    final texts = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'nlp#manageLanguageModelModels':
          return true;
        case 'nlp#startLanguageTranslator':
          texts.add((call.arguments as Map)['text']);
          return texts.length == 1 ? await first.future : '번역';
      }
      return null;
    });
    OcrParagraph paragraph(String text) =>
        OcrParagraph(id: text, text: text, box: Rect.zero);
    final service = OfflinePhotoTranslation();
    var needed = true;
    final dropped = expectLater(
      service.translate(
        [paragraph('a'), paragraph('b')],
        'en',
        'ko',
        isNeeded: () => needed,
      ),
      throwsA(isA<OfflineTranslationException>()),
    );
    await pumpEventQueue();
    needed = false;
    final next = service.translate([paragraph('c')], 'en', 'ko');
    first.complete('번역');
    await dropped;
    expect((await next).paragraphs.single.id, 'c');
    expect(texts, ['a', 'c']);
  });

  test('기기 번역 결과에 문단 ID를 유지하고 번역기를 닫는다', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'nlp#manageLanguageModelModels' => true,
        'nlp#startLanguageTranslator' => '수프',
        _ => null,
      };
    });
    final result = await OfflinePhotoTranslation().translate(
      paragraphs,
      'en',
      'ko',
    );

    expect(result.paragraphs.single.id, 'p1');
    expect(result.paragraphs.single.translated, '수프');
    expect(result.paragraphs.single.source, PhotoTranslationSource.offline);
    expect(calls.last, 'nlp#closeLanguageTranslator');
  });
}
