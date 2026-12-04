import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/duty_free/duty_free_codes.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';

import '../../helpers/duty_free_screen_harness.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _pick(WidgetTester tester, String key, String option) async {
  await tester.ensureVisible(_key(key));
  await tester.tap(_key(key));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('담배는 종류를 골라야 저장되고, 종류에 맞는 단위로 묻는다', (tester) async {
    final storage = await pumpDutyFree(tester);
    await tester.tap(_key('duty-free-add'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('duty-free-name'), '담배');
    await tester.enterText(_key('duty-free-amount'), '40');
    await tester.tap(
      find.descendant(
        of: _key('duty-free-category'),
        matching: find.text('담배'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(_key('duty-free-save'));
    await tester.pumpAndSettle();
    expect(find.text('담배 종류를 골라 주세요'), findsOneWidget);
    expect(storage.stored.items, isEmpty);

    await _pick(tester, 'duty-free-tobacco-type', '엽궐련');
    expect(find.text('상자 수 · 상자당 개비'), findsOneWidget);
    expect(find.text('개비 / 상자'), findsOneWidget);

    await _pick(tester, 'duty-free-tobacco-type', '니코틴 용액');
    expect(find.text('병 수 · 병당 mL'), findsOneWidget);
    expect(find.text('mL / 병'), findsOneWidget);

    await _pick(tester, 'duty-free-tobacco-type', '궐련');
    expect(find.text('갑 수 · 갑당 개비'), findsOneWidget);
    expect(find.text('개비 / 갑'), findsOneWidget);

    // 갑당 개비는 기본값 없이 직접 넣는다.
    await tester.tap(_key('duty-free-save'));
    await tester.pumpAndSettle();
    expect(find.text('0보다 큰 숫자로 입력해 주세요'), findsOneWidget);
    expect(storage.stored.items, isEmpty);

    await tester.enterText(_key('duty-free-quantity'), '2');
    await tester.enterText(_key('duty-free-volume'), '20');
    await tester.tap(_key('duty-free-save'));
    await tester.pumpAndSettle();
    final saved = storage.stored.items.single;
    expect(saved.tobaccoType, DutyFreeCodes.cigarette);
    expect(saved.quantity, 2);
    expect(saved.volume, 20);
  });

  testWidgets('예전 담배 기록은 종류를 짐작하지 않고 확인 필요로 둔다', (tester) async {
    await pumpDutyFree(
      tester,
      items: [
        dutyFreeItem('a', name: '예전 담배', category: DutyFreeCategory.tobacco),
      ],
    );
    expect(find.text('확인 필요'), findsWidgets);
    expect(find.textContaining('담배 기준 초과'), findsNothing);
    expect(_key('duty-free-unknown-notice'), findsOneWidget);
  });

  testWidgets('세율 품목을 모르는 물건으로 한도를 넘으면 세금 대신 계산 불가 이유를 보인다', (tester) async {
    await pumpDutyFree(tester, items: [dutyFreeItem('a', amount: 900)]);
    expect(find.text('입국할 때 세관 신고가 필요할 수 있어요'), findsOneWidget);
    await tester.ensureVisible(_key('duty-free-tax-toggle'));
    await tester.tap(_key('duty-free-tax-toggle'));
    await tester.pumpAndSettle();
    expect(_key('duty-free-tax-blocked'), findsOneWidget);
    expect(find.text('예상 세금'), findsNothing);
  });

  testWidgets('새 물건은 일반 세율 품목으로 시작하고 다른 품목으로 바꿀 수 있다', (tester) async {
    final storage = await pumpDutyFree(tester);
    await tester.tap(_key('duty-free-add'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('duty-free-name'), '구두');
    await tester.enterText(_key('duty-free-amount'), '100');
    await _pick(
      tester,
      'duty-free-tax-category',
      DutyFreeCodes.taxLabel('LEATHER_TEXTILE_FOOTWEAR'),
    );
    await tester.ensureVisible(_key('duty-free-save'));
    await tester.tap(_key('duty-free-save'));
    await tester.pumpAndSettle();
    expect(storage.stored.items.single.taxCategory, 'LEATHER_TEXTILE_FOOTWEAR');
  });
}
