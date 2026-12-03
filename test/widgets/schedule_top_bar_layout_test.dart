import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/theme/app_theme.dart';
import 'package:tripbler/widgets/navigation/app_top_bar.dart';

void main() {
  testWidgets('일정 상단 세 동작은 폭 320 큰 글자에서도 제목과 겹치지 않는다', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: AppTopBar(
              title: '일정',
              actions: [
                for (final icon in [
                  Icons.inventory_2_outlined,
                  Icons.delete_outline,
                  Icons.history,
                ])
                  IconButton(onPressed: () {}, icon: Icon(icon)),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final title = tester.renderObject<RenderParagraph>(find.text('일정'));
      expect(title.didExceedMaxLines, isFalse);
      final titleRect = tester.getRect(find.text('일정'));
      final firstAction = tester.getRect(
        find.widgetWithIcon(IconButton, Icons.inventory_2_outlined),
      );
      expect(titleRect.right, lessThanOrEqualTo(firstAction.left));
      for (final button in find.byType(IconButton).evaluate()) {
        final size = tester.getSize(find.byWidget(button.widget));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      expect(tester.takeException(), isNull);
    }
  });
}
