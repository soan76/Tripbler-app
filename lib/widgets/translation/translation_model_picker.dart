import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../models/translation/translation_model.dart';

/// 번역 모델을 고르는 타원형 버튼. 목록은 버튼 위로 펼친다.
/// 목록은 서버가 준 [models]이다.
class TranslationModelPicker extends StatefulWidget {
  const TranslationModelPicker({
    super.key,
    required this.models,
    required this.selectedId,
    required this.onSelected,
    required this.onReload,
  });

  final AsyncValue<List<TranslationModel>> models;

  /// 고른 모델 ID. 없으면 null.
  final String? selectedId;
  final ValueChanged<String> onSelected;

  /// 목록을 다시 받는다.
  final VoidCallback onReload;

  static const String unselectedLabel = '모델 선택';
  static const String loadingLabel = '모델 불러오는 중';
  static const String emptyLabel = '고를 수 있는 모델 없음';
  static const String failedLabel = '모델을 불러오지 못함';
  static const String reloadLabel = '다시 불러오기';

  @override
  State<TranslationModelPicker> createState() => _TranslationModelPickerState();
}

class _TranslationModelPickerState extends State<TranslationModelPicker> {
  static const double _itemHeight = 48;
  static const double _menuPadding = 4;
  static const double _gap = 6;

  final MenuController _menu = MenuController();
  bool _open = false;

  /// 버튼 위에 남은 높이. 목록이 이보다 길면 버튼을 가리지 않고 목록 안에서 스크롤한다.
  double _spaceAbove = double.infinity;

  /// 보일 목록. 아직 없거나, 빈 목록을 다시 받는 중이거나 받다 실패했으면 null.
  /// 다시 받다 실패해도 이전 목록이 있으면 그것을 보인다.
  List<TranslationModel>? get _models {
    final models = widget.models.value;
    final usable = models != null && models.isNotEmpty;
    final settled = !widget.models.isLoading && !widget.models.hasError;
    return usable || settled ? models : null;
  }

  bool get _loading => widget.models.isLoading && _models == null;

  bool get _failed => widget.models.hasError && !_loading && _models == null;

  void _openMenu() {
    final button = context.findRenderObject()! as RenderBox;
    final view = View.of(context);
    final safeTop = view.padding.top / view.devicePixelRatio;
    setState(
      () => _spaceAbove = math.max(
        button.localToGlobal(Offset.zero).dy - safeTop - _gap,
        _itemHeight + _menuPadding * 2,
      ),
    );
    _menu.open();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final items = _buildItems(theme);
    final menuHeight = math.min(
      _itemHeight * items.length + _menuPadding * 2,
      _spaceAbove,
    );
    // 한 줄 안에서 카메라·음성 버튼과 나란히 놓이므로 글자가 커져도 모델명이 잘리지 않을 만큼만 키운다.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: PopScope(
        canPop: !_open,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _menu.close();
        },
        child: MenuAnchor(
          controller: _menu,
          onOpen: () => setState(() => _open = true),
          onClose: () {
            if (mounted) setState(() => _open = false);
          },
          style: MenuStyle(
            maximumSize: WidgetStatePropertyAll(
              Size(double.infinity, menuHeight),
            ),
            alignment: AlignmentDirectional.topStart,
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(vertical: _menuPadding),
            ),
            backgroundColor: WidgetStatePropertyAll(colorScheme.surface),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.cornerRadius),
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
          ),
          alignmentOffset: Offset(0, -(menuHeight + _gap)),
          menuChildren: items,
          child: _buildButton(theme),
        ),
      ),
    );
  }

  List<Widget> _buildItems(ThemeData theme) {
    final models = _models;
    return [
      if (_loading)
        _buildNotice(
          theme,
          const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          TranslationModelPicker.loadingLabel,
        )
      else if (_failed) ...[
        _buildNotice(
          theme,
          Icon(Icons.error_outline, size: 20, color: theme.colorScheme.error),
          TranslationModelPicker.failedLabel,
        ),
        _buildReload(),
      ] else if (models == null || models.isEmpty) ...[
        _buildNotice(
          theme,
          const Icon(Icons.info_outline, size: 20),
          TranslationModelPicker.emptyLabel,
        ),
        _buildReload(),
      ] else
        for (final model in models) _buildItem(theme, model),
    ];
  }

  /// 긴 모델 이름은 화면 밖으로 나가지 않고 말줄임표로 줄인다.
  ButtonStyle get _itemStyle => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(160, _itemHeight)),
    maximumSize: WidgetStatePropertyAll(
      Size(MediaQuery.sizeOf(context).width - 32, double.infinity),
    ),
  );

  Widget _buildItem(ThemeData theme, TranslationModel model) {
    final colorScheme = theme.colorScheme;
    final selected = model.id == widget.selectedId;
    return MenuItemButton(
      style: _itemStyle,
      leadingIcon: _ModelMark(provider: model.provider),
      trailingIcon: selected
          ? Icon(Icons.check, color: colorScheme.primary)
          : null,
      onPressed: () => widget.onSelected(model.id),
      child: Semantics(
        selected: selected,
        child: Text(
          model.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: selected
              ? theme.textTheme.labelLarge?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w700,
                )
              : null,
        ),
      ),
    );
  }

  /// 목록 대신 보이는 상태 안내. 누를 수 없다.
  Widget _buildNotice(ThemeData theme, Widget icon, String label) =>
      MenuItemButton(
        // 비활성 기본색은 흐려서 야외에서 읽기 어렵다.
        style: _itemStyle.copyWith(
          foregroundColor: WidgetStatePropertyAll(theme.colorScheme.onSurface),
          iconColor: WidgetStatePropertyAll(theme.colorScheme.onSurfaceVariant),
        ),
        leadingIcon: icon,
        child: Semantics(liveRegion: true, child: Text(label)),
      );

  Widget _buildReload() => MenuItemButton(
    style: _itemStyle,
    leadingIcon: const Icon(Icons.refresh, size: 20),
    // 펼친 채로 결과를 보인다.
    closeOnActivate: false,
    onPressed: widget.onReload,
    child: const Text(TranslationModelPicker.reloadLabel),
  );

  Widget _buildButton(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    // 목록을 다시 받는 동안에도 고른 모델의 이름을 보인다.
    final selected = widget.models.value
        ?.where((model) => model.id == widget.selectedId)
        .firstOrNull;
    final label = selected?.name ?? TranslationModelPicker.unselectedLabel;
    final foreground = colorScheme.onSurface;
    void onTap() => _menu.isOpen ? _menu.close() : _openMenu();
    return Semantics(
      button: true,
      enabled: true,
      expanded: _open,
      label: '번역 모델: $label',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: colorScheme.surface,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          // 버튼을 눌러도 입력 중인 키보드가 닫히지 않게 한다.
          canRequestFocus: false,
          child: SizedBox(
            height: _itemHeight,
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ModelMark(provider: selected?.provider),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: foreground,
                      ),
                    ),
                  ),
                  Icon(
                    _open ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                    size: 20,
                    color: foreground,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelMark extends StatelessWidget {
  const _ModelMark({required this.provider});

  /// 모델 제공자. 고른 모델이 없으면 null.
  final String? provider;

  /// 마크 그림이 있는 제공자. 없는 제공자는 공통 아이콘을 쓴다.
  static const Map<String, String> _marks = {
    'gemini': 'assets/images/ai/gemini.png',
    'gpt': 'assets/images/ai/gpt.png',
  };

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final mark = _marks[provider];
    if (mark == null) {
      return Icon(Icons.auto_awesome, size: 20, color: onSurface);
    }
    return Image.asset(
      mark,
      width: 20,
      height: 20,
      excludeFromSemantics: true,
      // GPT 마크는 한 색이라 밝은·어두운 바탕에 맞춰 글자색으로 칠한다.
      color: provider == 'gpt' ? onSurface : null,
    );
  }
}
