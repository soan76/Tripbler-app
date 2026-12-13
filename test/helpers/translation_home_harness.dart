import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/theme/app_theme.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/screens/translation_home_screen.dart';
import 'package:tripbler/services/offline_photo_translation.dart';
import 'package:tripbler/widgets/navigation/keyboard_visibility.dart';

import 'fake_auth_notifier.dart';
import 'fake_text_translation_api.dart';

/// 설치한 언어팩을 정할 수 있는 기기 번역 가짜.
class FakeDevice extends OfflinePhotoTranslation {
  Set<String> installed = {'ko', 'ja', 'zh'};
  Object? checkError;

  @override
  Future<bool> isInstalled(String code) async {
    final error = checkError;
    if (error != null) throw error;
    return code == 'en' || installed.contains(code);
  }

  @override
  Future<String> translateText(
    String text,
    String source,
    String target, {
    void Function()? onStart,
  }) async {
    if (!await isInstalled(source) || !await isInstalled(target)) {
      throw const OfflineTranslationException(
        message: '언어팩이 필요해요',
        needsLanguagePack: true,
      );
    }
    onStart?.call();
    return '기기:$text';
  }
}

/// 번역 기본 화면을 띄운다.
Future<ProviderContainer> pumpTranslationHome(
  WidgetTester tester, {
  required FakeTextApi service,
  required FakeDevice device,
  Size size = const Size(360, 740),
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      authProvider.overrideWith(FakeAuthNotifier.new),
      textTranslationApiServiceProvider.overrideWithValue(service),
      authorizedRequestRunnerProvider.overrideWithValue(
        <T>(Future<T> Function(String) request) => request('Bearer t'),
      ),
      offlinePhotoTranslationProvider.overrideWithValue(device),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: brightness == Brightness.light
            ? AppTheme.lightTheme
            : AppTheme.darkTheme,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: const KeyboardVisibility(
              child: Scaffold(
                body: Padding(
                  padding: EdgeInsets.only(top: 56),
                  child: TranslationHomeScreen(),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}
