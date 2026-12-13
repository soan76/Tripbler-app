import 'dart:io' show Directory;

import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;

import '../../core/network/api_exception.dart';
import '../../domain/translation/photo_paragraphs.dart';
import '../../models/translation/photo_translation_result.dart';
import '../../services/translation_service.dart' show TranslationApiException;
import '../auth/auth_provider.dart';
import 'translation_home_provider.dart';
import 'translation_provider.dart';

import '../../domain/translation/photo_text_translation.dart'
    show translateParagraphText;
import '../../services/fake_photo_translation.dart';
import '../../services/photo_consent_store.dart';
import '../../services/offline_photo_translation.dart';
import '../../services/photo_normalizer.dart';
import '../../services/photo_translation_api_service.dart';

/// 사진 번역 흐름이 쓰는 서비스·설정. 테스트에서 override한다.

/// 선택한 사진을 기준 사진으로 정리한다.
final photoNormalizerProvider = Provider<PhotoNormalizer>(
  (ref) => PhotoNormalizer(),
);

/// 기준 사진을 임시로 저장할 폴더. 사진은 번역이 끝나거나 화면을 떠나면 지운다.
final photoOutputDirectoryProvider = Provider<String>(
  (ref) => Directory.systemTemp.path,
);

/// 사진 전송 동의 저장소.
final photoConsentStoreProvider = Provider<PhotoConsentStore>(
  (ref) => PhotoConsentStore(),
);

/// 사진 번역 API를 호출하는 서비스(로그인 필요).
final photoTranslationApiServiceProvider = Provider<PhotoTranslationApiService>(
  (ref) {
    final service = PhotoTranslationApiService();
    ref.onDispose(service.dispose);
    return service;
  },
);

/// 개발용 가짜 번역을 쓸지. 릴리스 빌드에서는 항상 false다([photoFakeTranslationEnabled]).
final photoFakeTranslationProvider = Provider<bool>(
  (ref) => photoFakeTranslationEnabled,
);

/// 사진을 서버 AI로 보내 번역할지(`--dart-define=TRIPBLER_PHOTO_TRANSLATION=true`).
///
/// false(기본)면 사진은 보내지 않고 기기에서 읽은 글자만 번역해 흰 상자에 붙인다
/// ([translateParagraphText]). 나중에 Gemini 사진 번역을 붙이면 기본을 바꾼다.
/// 설계: docs/superpowers/specs/2026-11-27-device-photo-translation-design.md
final photoAiTranslationProvider = Provider<bool>(
  (ref) => const bool.fromEnvironment('TRIPBLER_PHOTO_TRANSLATION'),
);

/// 가짜 번역이 끝나기까지 기다리는 시간. 전송 중 화면을 잠깐 보여 주려고 둔다.
final photoFakeTranslationDelayProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 700),
);

/// 사진과 OCR 문단을 받아 화면이 사용하는 공통 결과를 반환한다.
/// 사진의 수명과 전송 동의는 호출자가 관리한다.
/// isNeeded가 false면(사진을 버렸으면) 기기 번역을 시작하지 않거나 멈춘다.
typedef PhotoTranslationEngine =
    Future<PhotoTranslationResult> Function(
      NormalizedPhoto photo,
      List<OcrParagraph> paragraphs,
      String source,
      String target, {
      bool Function() isNeeded,
    });

final photoTranslationEngineProvider = Provider<PhotoTranslationEngine>((ref) {
  final sendsPhoto = ref.watch(photoAiTranslationProvider);
  Future<PhotoTranslationResult> translateOnline(
    NormalizedPhoto photo,
    List<OcrParagraph> paragraphs,
    String source,
    String target,
  ) {
    if (sendsPhoto) {
      final service = ref.read(photoTranslationApiServiceProvider);
      return ref.read(authorizedRequestRunnerProvider)(
        (authorizationHeader) => service.translate(
          photo: photo,
          paragraphs: paragraphs,
          sourceLanguageCode: source,
          targetLanguageCode: target,
          authorizationHeader: authorizationHeader,
        ),
      );
    }

    final lineService = ref.read(lineTranslationApiServiceProvider);
    final textService = ref.read(translationServiceProvider);
    final runner = ref.read(authorizedRequestRunnerProvider);
    return translateParagraphText(
      paragraphs: paragraphs,
      sourceLanguageCode: source,
      targetLanguageCode: target,
      signedIn: ref.read(authProvider).isAuthenticated,
      translateLines: (lines) => runner(
        (authorizationHeader) => lineService.translateLines(
          lines: lines,
          sourceLanguageCode: source,
          targetLanguageCode: target,
          authorizationHeader: authorizationHeader,
        ),
      ),
      translateText: (text) async {
        try {
          return await textService.translate(
            text: text,
            sourceLanguageCode: source,
            targetLanguageCode: target,
          );
        } on TranslationApiException catch (error) {
          // 통번역 오류에는 상태 코드가 없어 다시 보내도 같을 오류(입력 오류 등)를 가려낼 수 없다.
          // 서비스 문구는 그대로 보이고, 연결 실패처럼 다시 시도할 수 있게 statusCode 없이 바꾼다.
          throw ApiException(
            message: error.message,
            connectionFailure: error.connectionFailure,
          );
        }
      },
    );
  }

  // 연결할 수 없으면 온라인 결과를 버리고 문단 전체를 기기에서 번역한다(섞지 않는다).
  return (photo, paragraphs, source, target, {isNeeded = _always}) {
    final device = ref.read(offlinePhotoTranslationProvider);
    return ref
        .read(onlineFirstProvider)
        .run(
          online: () => translateOnline(photo, paragraphs, source, target),
          device: () =>
              device.translate(paragraphs, source, target, isNeeded: isNeeded),
          isNeeded: isNeeded,
        );
  };
});

bool _always() => true;

final offlinePhotoTranslationProvider = Provider<OfflinePhotoTranslation>(
  (ref) => OfflinePhotoTranslation(),
);
