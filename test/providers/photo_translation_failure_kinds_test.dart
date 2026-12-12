import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/translation/photo_paragraphs.dart';
import 'package:tripbler/models/translation/photo_translation_result.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart'
    show textTranslationApiServiceProvider;
import 'package:tripbler/providers/translation/translation_provider.dart'
    show
        lineTranslationApiServiceProvider,
        ocrServiceProvider,
        translationServiceProvider;
import 'package:tripbler/services/offline_photo_translation.dart';
import 'package:tripbler/services/translation_service.dart'
    show TranslationApiException;
import 'package:tripbler/core/network/api_exception.dart';
import 'package:tripbler/core/network/connection_failure.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_device_translation.dart';
import '../helpers/fake_photo_translation.dart';
import '../helpers/fake_text_translation_api.dart';

// 실패 종류 구분: 가격만 있는 사진의 글자 없음 안내, 오프라인 번역 실패의 다시 시도 여부.

/// 정한 예외를 던지는 오프라인 번역 가짜.
class _FailingOffline extends OfflinePhotoTranslation {
  _FailingOffline(this.error);

  final Object error;
  int calls = 0;

  @override
  Future<PhotoTranslationResult> translate(
    List<OcrParagraph> paragraphs,
    String source,
    String target, {
    void Function()? onStart,
    bool Function()? isNeeded,
    String packPlace = '',
  }) async {
    calls++;
    throw error;
  }
}

/// 문단마다 `기기:<원문>`으로 답하는 오프라인 번역 가짜.
class _WorkingOffline extends OfflinePhotoTranslation {
  int calls = 0;

  @override
  Future<PhotoTranslationResult> translate(
    List<OcrParagraph> paragraphs,
    String source,
    String target, {
    void Function()? onStart,
    bool Function()? isNeeded,
    String packPlace = '',
  }) async {
    calls++;
    return PhotoTranslationResult(
      sourceLanguageCode: source,
      targetLanguageCode: target,
      paragraphs: [
        for (final paragraph in paragraphs)
          TranslatedParagraph(
            id: paragraph.id,
            original: paragraph.text,
            translated: '기기:${paragraph.text}',
            uncertain: false,
            source: PhotoTranslationSource.offline,
          ),
      ],
    );
  }
}

void main() {
  late FakeNormalizer normalizer;
  late FakeOcr ocr;
  late FakeLineApi lineApi;
  late FakeTextService textService;
  late FakeTextApi textApi;
  final containers = <ProviderContainer>[];

  setUp(() {
    lineApi = FakeLineApi()..error = fakeUnreachable;
    textService = FakeTextService();
    textApi = FakeTextApi();
    normalizer = FakeNormalizer();
    ocr = FakeOcr()
      ..lines = [fakeLine('醤油ラーメン', 0, 10), fakeLine('980円', 1, 100)];
  });

  tearDown(() {
    for (final c in containers) {
      c.dispose();
    }
    containers.clear();
  });

  ProviderContainer offlineApp(
    OfflinePhotoTranslation offline, {
    bool signedIn = true,
  }) {
    final c = ProviderContainer(
      overrides: [
        photoFakeTranslationProvider.overrideWithValue(false),
        photoAiTranslationProvider.overrideWithValue(false),
        photoNormalizerProvider.overrideWithValue(normalizer),
        photoOutputDirectoryProvider.overrideWithValue('tmp'),
        ocrServiceProvider.overrideWithValue(ocr),
        photoConsentStoreProvider.overrideWithValue(FakeConsent()),
        offlinePhotoTranslationProvider.overrideWithValue(offline),
        authProvider.overrideWith(
          () => FakeAuthNotifier(initiallySignedIn: signedIn),
        ),
        lineTranslationApiServiceProvider.overrideWithValue(lineApi),
        translationServiceProvider.overrideWithValue(textService),
        textTranslationApiServiceProvider.overrideWithValue(textApi),
        authorizedRequestRunnerProvider.overrideWithValue(
          <T>(Future<T> Function(String) request) => request('Bearer t'),
        ),
      ],
    );
    c.listen(photoTranslationProvider, (_, _) {});
    containers.add(c);
    return c;
  }

  Future<void> capture(ProviderContainer c) async {
    await c.read(photoTranslationProvider.notifier).processPhoto('a.jpg');
    await pumpEventQueue();
  }

  group('가격만 있는 사진', () {
    test('번역할 문단 없이 가격만 있으면 글자 없음으로 알리고 아무것도 보내지 않는다', () async {
      ocr.lines = [fakeLine('980円', 0, 10)];
      final lineApi = FakeLineApi();
      final textService = FakeTextService();
      final c = buildDeviceTranslationContainer(
        signedIn: true,
        normalizer: normalizer,
        ocr: ocr,
        consent: FakeConsent(),
        api: FakeApi(),
        lineApi: lineApi,
        textService: textService,
      );
      containers.add(c);

      await capture(c);

      final s = c.read(photoTranslationProvider);
      expect(s.status, PhotoTranslationStatus.noText);
      expect(s.errorMessage, contains('가격 말고는'));
      expect(s.result, isNull);
      expect(s.photo, isNull);
      expect(normalizer.deleted, ['tmp/photo_1.jpg']);
      expect(lineApi.calls, isEmpty);
      expect(textService.calls, isEmpty);
    });
  });

  group('오프라인 자동 전환', () {
    Iterable<PhotoTranslationSource> sources(ProviderContainer c) => c
        .read(photoTranslationProvider)
        .result!
        .paragraphs
        .map((paragraph) => paragraph.source)
        .toSet();

    test('연결할 수 없으면 기기에서 번역하고, 다음 촬영은 온라인부터 쓴다', () async {
      final offline = _WorkingOffline();
      final c = offlineApp(offline);
      await capture(c);
      expect(
        c.read(photoTranslationProvider).status,
        PhotoTranslationStatus.completed,
      );
      expect(sources(c), [PhotoTranslationSource.offline]);

      lineApi.error = null;
      await capture(c);
      expect(offline.calls, 1);
      expect(sources(c), [PhotoTranslationSource.deviceText]);
    });

    test('통번역 중 연결이 끊기면 온라인 결과와 섞지 않고 모두 기기에서 번역한다', () async {
      ocr.lines = [fakeLine('一番', 0, 10), fakeLine('二番', 1, 400)];
      textService.errors['二番'] = const TranslationApiException(
        message: '끊김',
        connectionFailure: ConnectionFailure.interrupted,
      );
      textApi.reachable = false;
      final c = offlineApp(_WorkingOffline(), signedIn: false);
      await capture(c);
      expect(textApi.reachableCalls, 1);
      expect(sources(c), [PhotoTranslationSource.offline]);
    });

    test('연결을 확인하는 사이 사진을 버리면 기기 번역을 시작하지 않는다', () async {
      lineApi.error = const ApiException(
        message: '끊김',
        connectionFailure: ConnectionFailure.interrupted,
      );
      final gate = textApi.reachableGate = Completer<void>();
      textApi.reachable = false;
      final offline = _WorkingOffline();
      final c = offlineApp(offline);
      unawaited(capture(c));
      await pumpEventQueue();
      expect(textApi.reachableCalls, 1);
      c.read(photoTranslationProvider.notifier).retake();
      gate.complete();
      await pumpEventQueue();
      expect(offline.calls, 0);
    });

    test('서버 오류는 기기 번역으로 바꾸지 않는다', () async {
      lineApi.error = const ApiException(statusCode: 503, message: '장애');
      final offline = _WorkingOffline();
      final c = offlineApp(offline);
      await capture(c);
      expect(offline.calls, 0);
      expect(c.read(photoTranslationProvider).errorMessage, '장애');
      expect(c.read(photoTranslationProvider).canRetry, isTrue);
    });
  });

  group('오프라인 번역 실패의 다시 시도', () {
    test('지원하지 않는 언어처럼 다시 보내도 같은 실패는 다시 시도할 수 없다', () async {
      final offline = _FailingOffline(
        const OfflineTranslationException(message: '지원하지 않는 언어입니다.'),
      );
      final c = offlineApp(offline);

      await capture(c);

      final s = c.read(photoTranslationProvider);
      expect(s.status, PhotoTranslationStatus.failed);
      expect(s.errorMessage, '지원하지 않는 언어입니다.');
      expect(s.canRetry, isFalse);

      await c.read(photoTranslationProvider.notifier).retry();
      expect(offline.calls, 1);
    });

    test('언어팩 미설치나 다른 작업이 진행 중이어서 실패하면 다시 시도할 수 있다', () async {
      final offline = _FailingOffline(
        const OfflineTranslationException(message: '진행 중', retryable: true),
      );
      final c = offlineApp(offline);

      await capture(c);

      expect(c.read(photoTranslationProvider).canRetry, isTrue);
      await c.read(photoTranslationProvider.notifier).retry();
      expect(offline.calls, 2);
    });
  });
}
