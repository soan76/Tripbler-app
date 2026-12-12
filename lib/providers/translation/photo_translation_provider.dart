import 'dart:async';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show Notifier, NotifierProvider;

import '../../core/network/api_exception.dart';
import '../../domain/translation/photo_paragraphs.dart';
import '../../domain/translation/text_paragraphs.dart';
import '../../models/translation/photo_translation_result.dart';
import '../../repositories/auth/auth_exceptions.dart';
import '../../services/fake_photo_translation.dart';
import '../../services/offline_photo_translation.dart'
    show OfflineTranslationException;
import '../../services/photo_normalizer.dart';
import '../auth/auth_provider.dart';
import 'photo_translation_dependencies.dart';
import 'photo_translation_state.dart';
import 'translation_provider.dart' show ocrServiceProvider;

export 'photo_translation_dependencies.dart';
export 'photo_translation_state.dart';

// 사진 번역 화면 안내 문구.
const String _noTextMessage =
    '사진에서 번역할 글자를 찾지 못했습니다.\n글자가 선명하게 보이도록 다시 찍어 주세요.';
const String _priceOnlyMessage =
    '사진에서 가격 말고는 번역할 글자를 찾지 못했습니다.\n메뉴 이름 같은 글자가 보이도록 다시 찍어 주세요.';
const String _unsupportedPhotoMessage = '이 사진은 읽을 수 없습니다.\n다른 사진을 골라 주세요.';
const String _prepareFailedMessage = '사진을 준비하는 중 문제가 발생했습니다.\n다시 찍어 주세요.';
const String _translateFailedMessage = '번역 중 문제가 발생했습니다.\n잠시 후 다시 시도해 주세요.';
const String _sessionChangedMessage = '로그인 상태가 바뀌었습니다.\n다시 찍어 주세요.';
const String _sessionExpiredMessage = '로그인이 만료되었습니다.\n다시 로그인한 뒤 찍어 주세요.';

/// 사진 번역 흐름: 사진 정리 → 글자 인식 → 문단 나누기 → (동의) → 업로드 → 결과.
///
/// 기준 사진은 이 Notifier가 소유한다. 다시 찍기·취소·화면 이탈·새 사진·정리 때 지운다.
class PhotoTranslationNotifier extends Notifier<PhotoTranslationState> {
  /// 가장 최근에 시작한 작업 번호. 늦게 끝난 이전 작업은 번호가 달라 결과를 반영하지 않는다.
  int _requestId = 0;

  /// 지금 소유한 기준 사진. 상태와 따로 두어 정리 뒤에도 지울 수 있게 한다.
  NormalizedPhoto? _photo;

  /// 정리 뒤(`ref`를 쓸 수 없을 때)에도 사진을 지울 수 있게 미리 받아 둔다.
  late PhotoNormalizer _normalizer;

  @override
  PhotoTranslationState build() {
    _normalizer = ref.read(photoNormalizerProvider);
    // 로그인 세션이 바뀌면(로그인·로그아웃·계정 전환) 이전 세션의 사진·문단·결과를 비운다.
    ref.listen(authProvider, (previous, next) {
      if (previous != null && previous.sessionId != next.sessionId) {
        _requestId++;
        _releasePhoto();
        state = state.reset();
      }
    });
    ref.onDispose(() {
      _requestId++;
      _releasePhoto();
    });
    // 번역 기본 화면과 언어를 함께 쓴다. 기본값은 영어 → 한국어(docs/mockups/translation-home.md).
    return const PhotoTranslationState(sourceLanguageCode: 'en');
  }

  /// [requestId]가 아직 가장 최근 작업이고 상태 객체가 살아 있는지.
  bool _isCurrent(int requestId) => ref.mounted && requestId == _requestId;

  /// 소유한 기준 사진을 지운다. 없으면 아무것도 하지 않는다.
  void _releasePhoto() {
    final photo = _photo;
    _photo = null;
    if (photo != null) {
      unawaited(_normalizer.delete(photo));
    }
  }

  /// 사진을 정리하고 글자를 읽어 문단으로 나눈다. 동의가 유효하면 바로 보내고, 아니면 동의를 기다린다.
  Future<void> processPhoto(String sourcePath) async {
    final requestId = ++_requestId;
    _releasePhoto();
    state = state.reset(status: PhotoTranslationStatus.preparing);

    final NormalizedPhoto photo;
    try {
      photo = await _normalizer.normalize(
        sourcePath: sourcePath,
        outputDirectory: ref.read(photoOutputDirectoryProvider),
      );
    } on UnsupportedPhotoException {
      if (_isCurrent(requestId)) {
        state = state.reset(
          status: PhotoTranslationStatus.unsupportedPhoto,
          errorMessage: _unsupportedPhotoMessage,
        );
      }
      return;
    } catch (error) {
      debugPrint('사진 정리 실패: ${error.runtimeType}');
      if (_isCurrent(requestId)) {
        state = state.reset(
          status: PhotoTranslationStatus.failed,
          errorMessage: _prepareFailedMessage,
        );
      }
      return;
    }

    if (!_isCurrent(requestId)) {
      // 버려진 작업이 만든 사진은 아무도 소유하지 않으므로 여기서 지운다.
      unawaited(_normalizer.delete(photo));
      return;
    }
    _photo = photo;
    state = state.copyWith(photo: photo);

    final ({List<OcrParagraph> paragraphs, int omitted}) ocr;
    final protectedRegions = <Rect>[];
    try {
      final lines = await ref
          .read(ocrServiceProvider)
          .recognizeTextLines(
            imagePath: photo.path,
            sourceLanguageCode: state.sourceLanguageCode,
          );
      if (!_isCurrent(requestId)) {
        return;
      }
      final translatable = <RecognizedTextLine>[];
      for (final line in lines) {
        if (isStandalonePrice(line.text)) {
          protectedRegions.add(line.box);
        } else {
          translatable.add(line);
        }
      }
      ocr = toOcrParagraphs(
        translatable,
        photoWidth: photo.width,
        photoHeight: photo.height,
        priceBoxes: protectedRegions,
      );
    } catch (error) {
      debugPrint('사진 글자 인식 실패: ${error.runtimeType}');
      if (_isCurrent(requestId)) {
        _releasePhoto();
        state = state.reset(
          status: PhotoTranslationStatus.failed,
          errorMessage: _prepareFailedMessage,
        );
      }
      return;
    }

    if (ocr.paragraphs.isEmpty) {
      // 가격만 있는 사진도 번역할 문단이 없으므로 글자 없음으로 알린다.
      _releasePhoto();
      state = state.reset(
        status: PhotoTranslationStatus.noText,
        errorMessage: protectedRegions.isEmpty
            ? _noTextMessage
            : _priceOnlyMessage,
      );
      return;
    }

    state = state.copyWith(
      paragraphs: List<OcrParagraph>.unmodifiable(ocr.paragraphs),
      protectedRegions: List.unmodifiable(protectedRegions),
      omittedCount: ocr.omitted,
    );

    if (_keepsOriginal) {
      // 원문 언어와 번역 언어가 같으면 서버에 보내지 않고 동의도 묻지 않는다.
      state = state.copyWith(
        result: _originalResult(),
        status: PhotoTranslationStatus.completed,
      );
      return;
    }

    if (_sendsTextOnly) {
      // 사진을 보내지 않으므로 사진 전송 동의를 묻지 않는다.
      await _upload(requestId);
      return;
    }

    final bool consented;
    try {
      consented = await ref.read(photoConsentStoreProvider).hasValidConsent();
    } catch (_) {
      if (_isCurrent(requestId)) {
        state = state.copyWith(status: PhotoTranslationStatus.awaitingConsent);
      }
      return;
    }
    if (!_isCurrent(requestId)) {
      return;
    }

    if (!consented) {
      state = state.copyWith(status: PhotoTranslationStatus.awaitingConsent);
      return;
    }

    await _upload(requestId);
  }

  /// 동의를 기록하고 업로드한다. 동의를 기다릴 때만 동작하며, 겹친 두 번째 호출은 무시한다.
  Future<void> acceptConsentAndTranslate() async {
    if (state.status != PhotoTranslationStatus.awaitingConsent) {
      return;
    }
    final requestId = _requestId;
    // 첫 await 전에 상태를 바꿔 두 번째 호출이 위 확인에서 걸러지게 한다.
    state = state.copyWith(
      status: PhotoTranslationStatus.uploading,
      clearErrorMessage: true,
    );

    try {
      await ref.read(photoConsentStoreProvider).accept();
    } catch (error) {
      // 사용자는 이번에 동의했다. 저장에 실패하면 다음에 다시 물을 뿐이므로 이번 전송은 진행한다.
      debugPrint('사진 전송 동의 저장 실패: ${error.runtimeType}');
    }
    if (!_isCurrent(requestId)) {
      return;
    }

    await _upload(requestId);
  }

  /// 동의를 거절했다. 임시 사진을 지우고 처음으로 돌아간다. 아무것도 보내지 않는다.
  void cancelConsent() {
    _requestId++;
    _releasePhoto();
    state = state.reset();
  }

  /// 실패한 업로드를 같은 기준 사진·같은 문단으로 다시 보낸다. 동의는 다시 묻지 않는다.
  /// 다시 보내도 같은 결과일 실패([PhotoTranslationState.canRetry]가 false)는 무시한다.
  Future<void> retry() async {
    if (state.status != PhotoTranslationStatus.failed ||
        !state.canRetry ||
        state.photo == null ||
        state.paragraphs.isEmpty) {
      return;
    }
    final requestId = ++_requestId;
    await _upload(requestId);
  }

  /// 진행 중인 작업을 버리고 임시 사진을 지운 뒤 처음으로 돌아간다.
  void retake() {
    _requestId++;
    _releasePhoto();
    state = state.reset();
  }

  /// 화면을 떠난다. 진행 중인 작업을 버리고 임시 사진을 지운다.
  ///
  /// 화면 제거 뒤 늦게 불릴 수 있다. 그 사이 Notifier가 정리됐으면 정리 때 사진을 이미 지웠으므로
  /// 아무것도 하지 않는다.
  void leave() {
    if (!ref.mounted) {
      return;
    }
    retake();
  }

  void toggleOriginal() {
    state = state.copyWith(showOriginal: !state.showOriginal);
  }

  /// 다음 사진부터 적용한다.
  void changeSourceLanguage(String languageCode) {
    if (state.sourceLanguageCode != languageCode) {
      state = state.copyWith(sourceLanguageCode: languageCode);
    }
  }

  /// 다음 사진부터 적용한다.
  void changeTargetLanguage(String languageCode) {
    if (state.targetLanguageCode != languageCode) {
      state = state.copyWith(targetLanguageCode: languageCode);
    }
  }

  /// 원문·번역 언어를 한 번에 바꾼다(교환).
  void changeLanguages({required String source, required String target}) {
    if (state.sourceLanguageCode != source ||
        state.targetLanguageCode != target) {
      state = state.copyWith(
        sourceLanguageCode: source,
        targetLanguageCode: target,
      );
    }
  }

  bool get _keepsOriginal =>
      state.sourceLanguageCode != 'auto' &&
      state.sourceLanguageCode == state.targetLanguageCode;

  /// 기본 방식: 사진은 보내지 않고 기기에서 읽은 글자만 번역한다(가짜·사진 AI 번역이 아닐 때).
  bool get _sendsTextOnly =>
      !ref.read(photoFakeTranslationProvider) &&
      !ref.read(photoAiTranslationProvider);

  PhotoTranslationResult _originalResult() {
    return PhotoTranslationResult(
      sourceLanguageCode: state.sourceLanguageCode,
      targetLanguageCode: state.targetLanguageCode,
      paragraphs: List<TranslatedParagraph>.unmodifiable(
        state.paragraphs.map(
          (paragraph) => TranslatedParagraph(
            id: paragraph.id,
            original: paragraph.text,
            translated: paragraph.text,
            uncertain: false,
            source: PhotoTranslationSource.original,
          ),
        ),
      ),
    );
  }

  /// 상태의 기준 사진과 문단을 보낸다. [requestId]는 호출부가 정한 작업 번호.
  Future<void> _upload(int requestId) async {
    final photo = state.photo!;
    final paragraphs = state.paragraphs;
    final source = state.sourceLanguageCode;
    final target = state.targetLanguageCode;

    state = state.copyWith(
      status: PhotoTranslationStatus.uploading,
      clearResult: true,
      clearErrorMessage: true,
      canRetry: false,
    );

    if (ref.read(photoFakeTranslationProvider)) {
      // 개발용: 아무것도 보내지 않고 로그인도 쓰지 않는다. 문단 ID에 가짜 번역을 붙인다.
      await Future<void>.delayed(ref.read(photoFakeTranslationDelayProvider));
      if (!_isCurrent(requestId)) {
        return;
      }
      state = state.copyWith(
        result: buildFakePhotoTranslation(
          paragraphs: paragraphs,
          sourceLanguageCode: source,
          targetLanguageCode: target,
        ),
        showOriginal: false,
        status: PhotoTranslationStatus.completed,
      );
      return;
    }

    try {
      final engine = ref.read(photoTranslationEngineProvider);
      final result = await engine(
        photo,
        paragraphs,
        source,
        target,
        isNeeded: () => _isCurrent(requestId),
      );
      if (!_isCurrent(requestId)) {
        return;
      }

      state = state.copyWith(
        result: result,
        showOriginal: false,
        status: PhotoTranslationStatus.completed,
      );
    } catch (error) {
      debugPrint('사진 번역 실패: ${error.runtimeType}');

      if (!_isCurrent(requestId)) {
        return;
      }

      state = state.copyWith(
        errorMessage: _errorMessage(error),
        canRetry: _isRetryable(error),
        status: PhotoTranslationStatus.failed,
      );
    }
  }

  /// 같은 사진을 다시 보내 나아질 수 있는 실패인지(연결 실패·시간 초과, 429, 5xx).
  /// 오프라인 번역 실패는 상태 코드가 없으므로 예외가 정한 값을 따른다.
  static bool _isRetryable(Object error) {
    if (error is OfflineTranslationException) {
      return error.retryable;
    }
    if (error is! ApiException) {
      return false;
    }
    final statusCode = error.statusCode;
    return statusCode == null || statusCode == 429 || statusCode >= 500;
  }

  static String _errorMessage(Object error) {
    if (error is SessionChangedException) {
      return _sessionChangedMessage;
    }
    if (error is SessionExpiredException) {
      return _sessionExpiredMessage;
    }
    if (error is ApiException) {
      return error.message;
    }
    return _translateFailedMessage;
  }
}

final photoTranslationProvider =
    NotifierProvider<PhotoTranslationNotifier, PhotoTranslationState>(
      PhotoTranslationNotifier.new,
    );
