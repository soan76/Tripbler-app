import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/translation/translation_model.dart';
import '../../services/online_first.dart';
import '../../services/text_translation_api_service.dart';
import '../auth/auth_provider.dart';

/// 번역 탭이 보이는 화면: 기본(글 입력), 카메라(결과 포함), 음성 번역.
enum TranslationTabView { home, camera, voice }

class TranslationTabViewNotifier extends Notifier<TranslationTabView> {
  @override
  TranslationTabView build() => TranslationTabView.home;

  void openCamera() => state = TranslationTabView.camera;

  void openVoice() => state = TranslationTabView.voice;

  /// 기본 화면으로 돌아간다.
  void close() => state = TranslationTabView.home;
}

final translationTabViewProvider =
    NotifierProvider<TranslationTabViewNotifier, TranslationTabView>(
      TranslationTabViewNotifier.new,
    );

final textTranslationApiServiceProvider = Provider<TextTranslationApiService>((
  ref,
) {
  final service = TextTranslationApiService();
  ref.onDispose(service.dispose);
  return service;
});

/// 온라인을 먼저 쓰고 연결할 수 없을 때만 기기 번역으로 바꾸는 실행기. 글·사진 번역이 함께 쓴다.
final onlineFirstProvider = Provider<OnlineFirst>(
  (ref) => OnlineFirst(
    isReachable: ref.watch(textTranslationApiServiceProvider).isReachable,
  ),
);

/// 서버가 제공하는 글 번역 모델. 다시 받으려면 `invalidate`한다. 다시 받다 실패하면 이전 목록이 남는다.
final translationModelListProvider = FutureProvider<List<TranslationModel>>(
  (ref) => ref.watch(textTranslationApiServiceProvider).fetchModels(),
);

/// 화면에 보이는 모델 ID. 고르기 전에는 서버 목록의 첫 모델이고, 목록이 없거나 로그인하지 않았으면 null이다.
/// 번역을 요청할 때는 [requestModelId]를 쓴다.
class TranslationModelChoice extends Notifier<String?> {
  /// 마지막으로 받은 서버 목록.
  List<TranslationModel> _models = const [];

  /// 지금 모델이 사용자가 고른 것이 아니라 기본값인지.
  bool _isDefault = true;

  /// 번역을 요청할 때 보낼 모델 ID. 사용자가 직접 고른 모델만 보낸다.
  /// 기본값이면 null이며, 서버가 모델을 정하고 AI가 실패하거나 한도를 넘으면 Google로 번역한다.
  String? get requestModelId => _isDefault ? null : state;

  @override
  String? build() {
    // 고른 모델이 서버 목록에 없으면 첫 모델로 바꾼다. 이 때문에 목록을 요청하지는 않는다(weak).
    ref.listen(translationModelListProvider, weak: true, (_, next) {
      if (next.isLoading || next.hasError) return;
      _models = next.value ?? const [];
      if (_models.any((model) => model.id == state)) return;
      _resetToDefault();
    });
    // AI 모델은 로그인해야 쓸 수 있으므로 로그인 상태가 바뀌면 기본값으로 되돌린다.
    ref.listen(
      authProvider.select((auth) => (auth.sessionId, auth.isAuthenticated)),
      (_, _) => _resetToDefault(),
    );
    return null;
  }

  // 바뀐 값을 듣는 쪽이 [requestModelId]를 읽으므로 먼저 정한다.
  void _resetToDefault() {
    _isDefault = true;
    state = ref.read(authProvider).isAuthenticated
        ? _models.firstOrNull?.id
        : null;
  }

  void select(String modelId) {
    // 보이던 기본 모델을 직접 고르면 값은 같아도 요청할 모델이 바뀐다.
    final sameAsDefault = _isDefault && state == modelId;
    _isDefault = false;
    state = modelId;
    if (sameAsDefault) ref.notifyListeners();
  }
}

final translationModelProvider =
    NotifierProvider<TranslationModelChoice, String?>(
      TranslationModelChoice.new,
    );
