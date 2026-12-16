import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/widgets/translation/translation_language_picker.dart';

void main() {
  test('언어 이름은 목록의 이름을 쓰고, 목록에 없는 코드면 예외 대신 코드를 보인다', () {
    for (final language in translationLanguages) {
      expect(translationLanguageLabel(language.code), language.label);
    }
    expect(translationLanguageLabel('xx'), 'xx');
  });
}
