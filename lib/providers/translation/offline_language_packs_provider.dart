import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show Notifier, NotifierProvider;

import '../../services/offline_photo_translation.dart';
import 'photo_translation_dependencies.dart'
    show offlinePhotoTranslationProvider;

const String _loadFailedMessage = '언어팩 상태를 확인하지 못했습니다.';
const String _changeFailedMessage = '언어팩을 변경하지 못했습니다.';

/// 오프라인 언어팩 설치 상태. 영어는 기본 제공이라 항상 설치돼 있다.
@immutable
class OfflineLanguagePacksState {
  const OfflineLanguagePacksState({
    this.installed = const {'en': true},
    this.busy = false,
    this.message,
  });

  /// 언어 코드별 설치 여부. 확인하지 못한 언어는 키가 없다.
  final Map<String, bool> installed;

  /// 설치 상태를 확인하거나 내려받기·삭제 중인지.
  final bool busy;

  /// 확인·변경 실패 안내.
  final String? message;

  /// 설치 여부를 확인하지 못한 언어가 있는지. 있으면 다시 확인할 수 있다.
  bool get hasUnchecked => OfflinePhotoTranslation.languages.keys.any(
    (code) => !installed.containsKey(code),
  );
}

/// 번역 기본 화면과 언어팩 대화상자가 함께 쓰는 설치 상태와 내려받기·삭제 흐름. 둘 다 닫히면 정리된다.
class OfflineLanguagePacksNotifier extends Notifier<OfflineLanguagePacksState> {
  late OfflinePhotoTranslation _service;

  /// 영어를 뺀(기본 제공이 아닌) 언어 코드.
  static final List<String> _downloadable = [
    for (final code in OfflinePhotoTranslation.languages.keys)
      if (code != 'en') code,
  ];

  @override
  OfflineLanguagePacksState build() {
    _service = ref.read(offlinePhotoTranslationProvider);
    // 첫 상태는 확인 중으로 두고, 결과는 await 뒤에 반영한다.
    unawaited(_refresh(_downloadable));
    return const OfflineLanguagePacksState(busy: true);
  }

  /// [code] 언어팩을 내려받거나([install]) 지운다. 진행 중이면 무시한다.
  /// 끝나면 바꾼 언어의 설치 여부만 다시 확인한다.
  Future<void> change(String code, {required bool install}) async {
    if (state.busy) {
      return;
    }
    state = OfflineLanguagePacksState(installed: state.installed, busy: true);
    String? message;
    try {
      final changed = await _service.changeInstallation(code, install: install);
      if (!changed) {
        message = _changeFailedMessage;
      }
    } catch (_) {
      message = _changeFailedMessage;
    }
    if (!ref.mounted) {
      return;
    }
    await _refresh([code], message: message);
  }

  /// 확인하지 못한 언어의 설치 여부를 다시 확인한다. 진행 중이거나
  /// 확인하지 못한 언어가 없으면 무시한다.
  Future<void> recheck() async {
    if (state.busy) {
      return;
    }
    final unchecked = [
      for (final code in _downloadable)
        if (!state.installed.containsKey(code)) code,
    ];
    if (unchecked.isEmpty) {
      return;
    }
    state = OfflineLanguagePacksState(installed: state.installed, busy: true);
    await _refresh(unchecked);
  }

  Future<void> _refresh(List<String> codes, {String? message}) async {
    List<bool>? results;
    var error = message;
    try {
      results = await Future.wait(codes.map(_service.isInstalled));
    } catch (_) {
      error ??= _loadFailedMessage;
    }
    if (!ref.mounted) {
      return;
    }
    // build 안에서 불릴 때는 아직 state가 없으므로 await 뒤에 읽는다.
    final installed = Map<String, bool>.of(state.installed);
    if (results != null) {
      for (var i = 0; i < codes.length; i++) {
        installed[codes[i]] = results[i];
      }
    }
    state = OfflineLanguagePacksState(
      installed: Map.unmodifiable(installed),
      message: error,
    );
  }
}

final offlineLanguagePacksProvider =
    NotifierProvider.autoDispose<
      OfflineLanguagePacksNotifier,
      OfflineLanguagePacksState
    >(OfflineLanguagePacksNotifier.new);
