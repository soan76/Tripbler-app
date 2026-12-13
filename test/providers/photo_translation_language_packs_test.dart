import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/translation/offline_language_packs_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_dependencies.dart';
import 'package:tripbler/services/offline_photo_translation.dart';
import 'package:tripbler/widgets/translation/offline_language_packs_dialog.dart';

// 오프라인 언어팩 상태는 Notifier가 갖고, 대화상자는 읽고 입력만 넘긴다.

/// 설치 상태를 메모리로 흉내 내는 오프라인 번역 가짜.
class _FakePacks extends OfflinePhotoTranslation {
  final installed = <String, bool>{'ko': false, 'ja': true, 'zh': false};
  final checks = <String>[];
  final changes = <(String, bool)>[];
  Completer<bool>? held;
  bool failChecks = false;
  Completer<void>? checkHeld;

  @override
  Future<bool> isInstalled(String code) async {
    checks.add(code);
    await checkHeld?.future;
    if (failChecks) {
      throw StateError('확인 실패');
    }
    return installed[code] ?? false;
  }

  @override
  Future<bool> changeInstallation(String code, {required bool install}) async {
    changes.add((code, install));
    final completer = held;
    final ok = completer == null ? true : await completer.future;
    if (ok) {
      installed[code] = install;
    }
    return ok;
  }
}

void main() {
  late _FakePacks packs;
  late ProviderContainer container;

  setUp(() {
    packs = _FakePacks();
    container = ProviderContainer(
      overrides: [offlinePhotoTranslationProvider.overrideWithValue(packs)],
    );
  });

  tearDown(() => container.dispose());

  /// 대화상자가 열려 있는 동안처럼 구독해 자동 정리되지 않게 한다.
  Future<OfflineLanguagePacksState> open() async {
    container.listen(offlineLanguagePacksProvider, (_, _) {});
    await pumpEventQueue();
    return container.read(offlineLanguagePacksProvider);
  }

  OfflineLanguagePacksNotifier notifier() =>
      container.read(offlineLanguagePacksProvider.notifier);

  test('열면 확인 중으로 시작하고 영어를 뺀 언어의 설치 여부를 한 번씩 확인한다', () async {
    container.listen(offlineLanguagePacksProvider, (_, _) {});
    expect(container.read(offlineLanguagePacksProvider).busy, isTrue);

    final s = await open();

    expect(s.busy, isFalse);
    expect(s.installed, {'en': true, 'ko': false, 'ja': true, 'zh': false});
    expect(packs.checks..sort(), ['ja', 'ko', 'zh']);
    expect(s.message, isNull);
  });

  test('내려받으면 바꾼 언어만 다시 확인한다', () async {
    await open();
    packs.checks.clear();

    await notifier().change('ko', install: true);

    final s = container.read(offlineLanguagePacksProvider);
    expect(packs.changes, [('ko', true)]);
    expect(packs.checks, ['ko']);
    expect(s.installed['ko'], isTrue);
    expect(s.busy, isFalse);
  });

  test('진행 중에는 두 번째 변경을 무시한다', () async {
    await open();
    packs.held = Completer<bool>();

    final first = notifier().change('ko', install: true);
    expect(container.read(offlineLanguagePacksProvider).busy, isTrue);
    await notifier().change('zh', install: true);
    packs.held!.complete(true);
    await first;

    expect(packs.changes, [('ko', true)]);
  });

  test('변경에 실패하면 안내하고 설치 상태는 그대로 둔다', () async {
    await open();
    packs.held = Completer<bool>()..complete(false);

    await notifier().change('ko', install: true);

    final s = container.read(offlineLanguagePacksProvider);
    expect(s.message, '언어팩을 변경하지 못했습니다.');
    expect(s.installed['ko'], isFalse);
  });

  test('상태 확인에 실패하면 안내하고 확인하지 못한 언어는 고를 수 없게 비워 둔다', () async {
    packs.failChecks = true;

    final s = await open();

    expect(s.message, '언어팩 상태를 확인하지 못했습니다.');
    expect(s.installed.keys, ['en']);
  });

  test('첫 확인에 실패해도 다시 확인에 성공하면 안내를 지우고 상태를 채운다', () async {
    packs.failChecks = true;
    expect((await open()).hasUnchecked, isTrue);
    packs
      ..failChecks = false
      ..checks.clear();

    await notifier().recheck();

    final s = container.read(offlineLanguagePacksProvider);
    expect(packs.checks..sort(), ['ja', 'ko', 'zh']);
    expect(s.installed, {'en': true, 'ko': false, 'ja': true, 'zh': false});
    expect(s.message, isNull);
    expect(s.busy, isFalse);
    expect(s.hasUnchecked, isFalse);
  });

  test('다시 확인 중에는 두 번째 다시 확인과 변경을 무시한다', () async {
    packs.failChecks = true;
    await open();
    packs
      ..failChecks = false
      ..checks.clear()
      ..checkHeld = Completer<void>();

    final first = notifier().recheck();
    expect(container.read(offlineLanguagePacksProvider).busy, isTrue);
    await notifier().recheck();
    await notifier().change('ko', install: true);
    packs.checkHeld!.complete();
    await first;

    expect(packs.checks..sort(), ['ja', 'ko', 'zh']);
    expect(packs.changes, isEmpty);
  });

  test('다시 확인 중 대화상자를 닫으면 결과를 반영하지 않고 오류도 없다', () async {
    packs.failChecks = true;
    final sub = container.listen(offlineLanguagePacksProvider, (_, _) {});
    await pumpEventQueue();
    packs
      ..failChecks = false
      ..checkHeld = Completer<void>();
    final recheck = notifier().recheck();

    sub.close();
    await pumpEventQueue();
    packs.checkHeld!.complete();
    await recheck;
  });

  testWidgets('첫 확인 실패 뒤 다시 확인을 누르면 언어팩 버튼이 활성화된다', (tester) async {
    packs.failChecks = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showOfflineLanguagePacks(context),
              child: const Text('언어팩'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('언어팩'));
    await tester.pumpAndSettle();

    TextButton packButton(String language) => tester.widget<TextButton>(
      find.descendant(
        of: find.widgetWithText(ListTile, language),
        matching: find.byType(TextButton),
      ),
    );
    expect(find.text('언어팩 상태를 확인하지 못했습니다.'), findsOneWidget);
    expect(packButton('일본어').onPressed, isNull);
    final retry = find.widgetWithText(TextButton, '다시 확인');
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));

    packs.failChecks = false;
    await tester.tap(retry);
    await tester.pumpAndSettle();

    expect(packButton('일본어').onPressed, isNotNull);
    expect(find.text('삭제'), findsOneWidget);
    expect(find.text('다시 확인'), findsNothing);
    expect(find.text('언어팩 상태를 확인하지 못했습니다.'), findsNothing);
  });

  test('대화상자를 닫은 뒤 끝난 변경은 반영하지 않고 오류도 없다', () async {
    final sub = container.listen(offlineLanguagePacksProvider, (_, _) {});
    await pumpEventQueue();
    packs.held = Completer<bool>();
    final change = notifier().change('ko', install: true);

    sub.close();
    await pumpEventQueue();
    packs.held!.complete(true);
    await change;

    packs.checks.clear();
    container.listen(offlineLanguagePacksProvider, (_, _) {});
    // 다시 열면 새로 확인한다.
    expect(container.read(offlineLanguagePacksProvider).busy, isTrue);
    await pumpEventQueue();
    expect(packs.checks..sort(), ['ja', 'ko', 'zh']);
  });

  testWidgets('대화상자는 상태를 보여 주고 누르면 Notifier로 넘긴다', (tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showOfflineLanguagePacks(context),
              child: const Text('언어팩'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('언어팩'));
    await tester.pumpAndSettle();

    expect(find.text('기본 제공'), findsOneWidget);
    expect(find.textContaining('Wi-Fi가 필요해요'), findsOneWidget);
    expect(find.text('삭제'), findsOneWidget);
    expect(find.text('다운로드'), findsNWidgets(2));

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, '일본어'),
        matching: find.text('삭제'),
      ),
    );
    await tester.pumpAndSettle();

    expect(packs.changes, [('ja', false)]);
    expect(find.text('다운로드'), findsNWidgets(3));
  });
}
