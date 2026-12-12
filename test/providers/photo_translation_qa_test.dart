import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/core/network/api_exception.dart';
import 'package:tripbler/models/translation/line_translation_result.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_provider.dart'
    show ocrServiceProvider;
import 'package:tripbler/services/photo_consent_store.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_device_translation.dart';
import '../helpers/fake_photo_translation.dart';

// 검수용: 기본 방식(기기 읽기 + 글자 번역)의 빈 입력·잘못된 입력과, 앱 재시작(새 컨테이너) 뒤 상태.

/// 동의 저장소를 읽기만 해도 실패하게 한다. 기본 방식은 동의를 묻지 않아야 한다.
class _ThrowingConsent extends FakeConsent {
  int checks = 0;

  @override
  Future<bool> hasValidConsent() async {
    checks++;
    throw StateError('기본 방식은 동의를 확인하지 않아야 한다');
  }
}

/// 빈 번역을 돌려주는 줄별 번역 가짜.
class _EmptyLineApi extends FakeLineApi {
  @override
  Future<LineTranslationResult> translateLines({
    required List<String> lines,
    required String sourceLanguageCode,
    required String targetLanguageCode,
    required String authorizationHeader,
  }) async {
    calls.add((lines: lines, header: authorizationHeader));
    return const LineTranslationResult(
      sourceLanguageCode: 'ja',
      targetLanguageCode: 'ko',
      lines: [],
    );
  }
}

class _MemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

void main() {
  late FakeNormalizer normalizer;
  late FakeOcr ocr;
  late FakeConsent consent;
  late FakeApi api;
  late FakeLineApi lineApi;
  late FakeTextService textService;
  final containers = <ProviderContainer>[];

  ProviderContainer device({required bool signedIn}) {
    final c = buildDeviceTranslationContainer(
      signedIn: signedIn,
      normalizer: normalizer,
      ocr: ocr,
      consent: consent,
      api: api,
      lineApi: lineApi,
      textService: textService,
    );
    containers.add(c);
    return c;
  }

  setUp(() {
    normalizer = FakeNormalizer();
    ocr = FakeOcr()
      ..lines = [fakeLine('醤油ラーメン', 0, 10), fakeLine('980円', 1, 100)];
    consent = FakeConsent();
    api = FakeApi();
    lineApi = FakeLineApi();
    textService = FakeTextService();
  });

  tearDown(() {
    for (final c in containers) {
      c.dispose();
    }
    containers.clear();
  });

  Future<void> capture(ProviderContainer c) async {
    await c.read(photoTranslationProvider.notifier).processPhoto('a.jpg');
    await pumpEventQueue();
  }

  group('정상 입력', () {
    test('기본 방식은 동의 저장소를 확인조차 하지 않는다', () async {
      final throwing = _ThrowingConsent();
      consent = throwing;
      final c = device(signedIn: true);

      await capture(c);

      expect(
        c.read(photoTranslationProvider).status,
        PhotoTranslationStatus.completed,
      );
      expect(throwing.checks, 0);
      expect(api.calls, isEmpty);
    });
  });

  group('빈 입력', () {
    test('OCR 결과가 빈 목록이면 noText, 번역 호출 없음, 사진 삭제', () async {
      ocr.lines = const [];
      final c = device(signedIn: true);

      await capture(c);

      final s = c.read(photoTranslationProvider);
      expect(s.status, PhotoTranslationStatus.noText);
      expect(s.photo, isNull);
      expect(lineApi.calls, isEmpty);
      expect(textService.calls, isEmpty);
      expect(normalizer.deleted, ['tmp/photo_1.jpg']);
    });

    test('OCR 줄이 공백뿐이면 noText, 번역 호출 없음', () async {
      ocr.lines = [fakeLine('   ', 0, 10), fakeLine('\t', 1, 100)];
      final c = device(signedIn: false);

      await capture(c);

      expect(
        c.read(photoTranslationProvider).status,
        PhotoTranslationStatus.noText,
      );
      expect(lineApi.calls, isEmpty);
      expect(textService.calls, isEmpty);
    });

    test('줄별 번역 응답이 비면 완료하되 상자 없이 모든 문단이 빠진 것으로 남는다', () async {
      lineApi = _EmptyLineApi();
      final c = device(signedIn: true);

      await capture(c);

      final s = c.read(photoTranslationProvider);
      expect(s.status, PhotoTranslationStatus.completed);
      expect(s.result!.paragraphs, isEmpty);
      // '980円'은 가격만 있는 줄이라 번역 문단이 아니라 보호 영역으로 빠진다.
      expect(s.paragraphs.map((p) => p.text), ['醤油ラーメン']);
      expect(s.protectedRegions, hasLength(1));
    });
  });

  group('잘못된 입력', () {
    test('디코딩할 수 없는 사진은 unsupportedPhoto, 번역 호출 없음', () async {
      normalizer.unsupported = true;
      final c = device(signedIn: true);

      await capture(c);

      expect(
        c.read(photoTranslationProvider).status,
        PhotoTranslationStatus.unsupportedPhoto,
      );
      expect(ocr.calls, 0);
      expect(lineApi.calls, isEmpty);
    });

    test('줄별 번역 연결 실패(상태 코드 없음)는 다시 시도할 수 있다', () async {
      lineApi.error = const ApiException(message: '연결 실패');
      final c = device(signedIn: true);

      await capture(c);

      final s = c.read(photoTranslationProvider);
      expect(s.status, PhotoTranslationStatus.failed);
      expect(s.canRetry, isTrue);
      expect(s.photo, isNotNull);
    });

    test('줄별 번역 429는 다시 시도할 수 있고 400은 못 한다', () async {
      lineApi.error = const ApiException(statusCode: 429, message: '많음');
      final c = device(signedIn: true);
      await capture(c);
      expect(c.read(photoTranslationProvider).canRetry, isTrue);

      lineApi.error = const ApiException(statusCode: 400, message: '잘못됨');
      await capture(c);
      expect(
        c.read(photoTranslationProvider).status,
        PhotoTranslationStatus.failed,
      );
      expect(c.read(photoTranslationProvider).canRetry, isFalse);
    });

    // 줄별 API 제한(줄 200자)을 넘는 문단은 앞 200자로 잘라 보낸다(사용자 결정, 2026-12-07).
    // OCR 문단 한도는 300자라 201~300자 문단이 실제로 생긴다.
    test('로그인: 200자를 넘는 문단은 200자로 잘라 보내고 결과에 남긴다', () async {
      final long = 'あ' * 250;
      ocr.lines = [fakeLine('醤油ラーメン', 0, 10), fakeLine(long, 1, 100)];
      final c = device(signedIn: true);

      await capture(c);

      final s = c.read(photoTranslationProvider);
      expect(s.status, PhotoTranslationStatus.completed);
      expect(s.paragraphs.map((p) => p.text.length), [6, 250]);
      expect(lineApi.calls.single.lines, ['醤油ラーメン', 'あ' * 200]);
      expect(s.result!.paragraphs.map((p) => p.id), ['p1', 'p2']);
      expect(s.omittedCount, 0);
    });

    test('비로그인: 200자를 넘는 문단은 200자로 잘라 보낸다', () async {
      final long = 'あ' * 250;
      ocr.lines = [fakeLine(long, 0, 10)];
      final c = device(signedIn: false);

      await capture(c);

      expect(textService.calls, ['あ' * 200]);
      expect(
        c.read(photoTranslationProvider).status,
        PhotoTranslationStatus.completed,
      );
    });
  });

  group('새로고침 후 상태', () {
    test('완료 뒤 앱을 다시 시작하면 사진·결과 없이 처음 상태이고 이전 사진은 지워진다', () async {
      final first = device(signedIn: true);
      await capture(first);
      expect(
        first.read(photoTranslationProvider).status,
        PhotoTranslationStatus.completed,
      );

      first.dispose();
      containers.remove(first);
      await pumpEventQueue();
      expect(normalizer.deleted, contains('tmp/photo_1.jpg'));

      final second = device(signedIn: true);
      final s = second.read(photoTranslationProvider);
      expect(s.status, PhotoTranslationStatus.idle);
      expect(s.photo, isNull);
      expect(s.result, isNull);
      expect(s.paragraphs, isEmpty);

      await capture(second);
      expect(
        second.read(photoTranslationProvider).status,
        PhotoTranslationStatus.completed,
      );
      expect(consent.acceptCalls, 0);
    });

    test('실패 뒤 다시 시도(재조회)는 같은 문단을 보내고 결과로 바뀐다', () async {
      lineApi.error = const ApiException(statusCode: 503, message: '잠시');
      final c = device(signedIn: true);
      await capture(c);
      final before = c.read(photoTranslationProvider).paragraphs;

      lineApi.error = null;
      await c.read(photoTranslationProvider.notifier).retry();
      await pumpEventQueue();

      final s = c.read(photoTranslationProvider);
      expect(s.status, PhotoTranslationStatus.completed);
      expect(identical(s.paragraphs, before), isTrue);
      expect(lineApi.calls[0].lines, lineApi.calls[1].lines);
    });

    group('사진 AI 번역 방식의 동의 유지', () {
      late _MemorySecureStorage secure;

      setUp(() {
        SharedPreferences.setMockInitialValues({});
        secure = _MemorySecureStorage();
      });

      ProviderContainer aiApp(FakeApi photoApi) {
        final c = ProviderContainer(
          overrides: [
            photoFakeTranslationProvider.overrideWithValue(false),
            photoAiTranslationProvider.overrideWithValue(true),
            photoNormalizerProvider.overrideWithValue(normalizer),
            photoOutputDirectoryProvider.overrideWithValue('tmp'),
            ocrServiceProvider.overrideWithValue(ocr),
            // 앱 재시작처럼 매번 새 저장소 객체를 만들되 같은 기기 저장값을 읽는다.
            photoConsentStoreProvider.overrideWithValue(
              PhotoConsentStore(
                secureStorage: secure,
                prefs: SharedPreferences.getInstance,
              ),
            ),
            photoTranslationApiServiceProvider.overrideWithValue(photoApi),
            authProvider.overrideWith(FakeAuthNotifier.new),
            authorizedRequestRunnerProvider.overrideWithValue(
              <T>(Future<T> Function(String) request) => request('Bearer t'),
            ),
          ],
        );
        c.listen(photoTranslationProvider, (_, _) {});
        containers.add(c);
        return c;
      }

      test('동의 뒤 재시작하면 다시 묻지 않고 바로 보낸다', () async {
        final api1 = FakeApi();
        final first = aiApp(api1);
        await capture(first);
        expect(
          first.read(photoTranslationProvider).status,
          PhotoTranslationStatus.awaitingConsent,
        );
        expect(api1.calls, isEmpty);

        // 가짜 API는 테스트가 완료할 때까지 응답하지 않으므로 기다리지 않는다.
        final upload = first
            .read(photoTranslationProvider.notifier)
            .acceptConsentAndTranslate();
        await pumpEventQueue();
        expect(api1.calls, hasLength(1));
        api1.calls.single.completer.complete(
          fakeResult(api1.calls.single.paragraphs),
        );
        await upload;
        expect(
          first.read(photoTranslationProvider).status,
          PhotoTranslationStatus.completed,
        );
        first.dispose();
        containers.remove(first);

        final api2 = FakeApi();
        final second = aiApp(api2);
        final processing = second
            .read(photoTranslationProvider.notifier)
            .processPhoto('b.jpg');
        await pumpEventQueue();
        expect(
          second.read(photoTranslationProvider).status,
          PhotoTranslationStatus.uploading,
        );
        expect(api2.calls, hasLength(1));
        api2.calls.single.completer.complete(
          fakeResult(api2.calls.single.paragraphs),
        );
        await processing;
      });

      test('저장값만 복원되고 설치 표식이 없으면(새 기기) 재시작 뒤 다시 묻는다', () async {
        final api1 = FakeApi();
        final first = aiApp(api1);
        await capture(first);
        final upload = first
            .read(photoTranslationProvider.notifier)
            .acceptConsentAndTranslate();
        await pumpEventQueue();
        api1.calls.single.completer.complete(
          fakeResult(api1.calls.single.paragraphs),
        );
        await upload;
        first.dispose();
        containers.remove(first);

        secure.values.clear();
        final api2 = FakeApi();
        final second = aiApp(api2);
        await capture(second);
        expect(
          second.read(photoTranslationProvider).status,
          PhotoTranslationStatus.awaitingConsent,
        );
        expect(api2.calls, isEmpty);
      });

      test('동의를 취소하고 재시작하면 다시 묻는다(전송 0건)', () async {
        final api1 = FakeApi();
        final first = aiApp(api1);
        await capture(first);
        first.read(photoTranslationProvider.notifier).cancelConsent();
        expect(
          first.read(photoTranslationProvider).status,
          PhotoTranslationStatus.idle,
        );
        expect(normalizer.deleted, contains('tmp/photo_1.jpg'));
        first.dispose();
        containers.remove(first);

        final api2 = FakeApi();
        final second = aiApp(api2);
        await capture(second);
        expect(
          second.read(photoTranslationProvider).status,
          PhotoTranslationStatus.awaitingConsent,
        );
        expect(api1.calls, isEmpty);
        expect(api2.calls, isEmpty);
      });
    });
  });
}
