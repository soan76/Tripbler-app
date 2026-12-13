import 'package:flutter/widgets.dart';

/// 키보드가 화면을 가리는지 아래 위젯에 알린다.
///
/// Scaffold는 본문에서 키보드 높이를 빼고 전달하므로 본문에서는 키보드가 열렸는지 알 수 없다. Scaffold 위에
/// 두고 [of]로 읽는다. [child]는 부모가 만든 같은 위젯이라, 키보드가 움직이는 동안에는 열림·닫힘이 바뀔 때만
/// 읽는 곳이 다시 그려진다.
class KeyboardVisibility extends StatelessWidget {
  const KeyboardVisibility({super.key, required this.child});

  final Widget child;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_KeyboardScope>()?.open ??
      false;

  @override
  Widget build(BuildContext context) => _KeyboardScope(
    open: MediaQuery.viewInsetsOf(context).bottom > 0,
    child: child,
  );
}

class _KeyboardScope extends InheritedWidget {
  const _KeyboardScope({required this.open, required super.child});

  final bool open;

  @override
  bool updateShouldNotify(_KeyboardScope oldWidget) => open != oldWidget.open;
}
