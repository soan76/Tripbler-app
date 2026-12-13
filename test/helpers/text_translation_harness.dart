import 'dart:async';

// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/text_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/services/offline_photo_translation.dart';

import 'fake_auth_notifier.dart';
import 'fake_text_translation_api.dart';

class FakeTextOffline extends OfflinePhotoTranslation {
  final List<String> calls = [];
  final List<Completer<String>> pending = [];
  bool starts = true;

  @override
  Future<String> translateText(
    String text,
    String source,
    String target, {
    void Function()? onStart,
  }) {
    calls.add(text);
    if (starts) onStart?.call();
    pending.add(Completer());
    return pending.last.future;
  }
}

void runTextTranslation(
  void Function(
    FakeAsync async,
    ProviderContainer container,
    FakeTextApi service,
    FakeTextOffline offline,
  )
  body,
) {
  fakeAsync((async) {
    final service = FakeTextApi();
    final offline = FakeTextOffline();
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        authProvider.overrideWith(FakeAuthNotifier.new),
        textTranslationApiServiceProvider.overrideWithValue(service),
        authorizedRequestRunnerProvider.overrideWithValue(
          <T>(Future<T> Function(String) request) => request('Bearer t'),
        ),
        offlinePhotoTranslationProvider.overrideWithValue(offline),
      ],
    );
    container.listen(textTranslationProvider, (_, _) {});
    body(async, container, service, offline);
    container.dispose();
    async.flushMicrotasks();
  });
}

TextTranslationState readTextTranslation(ProviderContainer c) =>
    c.read(textTranslationProvider);
void typeText(ProviderContainer c, String text) =>
    c.read(textTranslationProvider.notifier).setText(text);
