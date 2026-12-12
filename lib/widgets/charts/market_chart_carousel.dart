import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'chart_period_scope.dart';
import '../../models/exchange_rate_history_model.dart';
import '../../presentation/charts/chart_swap_store.dart';
import 'chart_amount_scope.dart';
import 'currency_swap_pair.dart';

/// 환율 차트 캐러셀 위젯
/// 이 위젯은 기본 통화와 대상 통화 목록을 받아서, 각 대상 통화에 대한 환율 차트를 페이지 뷰 형태로 보여줌.
class MarketChartCarousel extends StatefulWidget {
  final List<String> itemIds;

  /// (context, index, period, shouldLoad, swapped, onSwap)
  /// onSwap은 저장된 방향을 읽기 전까지 null이다.
  final Widget Function(
    BuildContext,
    int,
    ChartPeriod,
    bool,
    bool,
    VoidCallback?,
  )
  cardBuilder;
  final bool active;

  /// 카드 뒤에 붙는 마지막 페이지(예: 차트 추가). null이면 두지 않는다.
  final Widget? trailing;

  /// 같은 자리 카드 하나의 ID만 바뀌었을 때(통화 변경) 새 카드의 방향.
  /// 이 변경을 만든 쪽(선택창의 한쪽 통화 변경)이 알려 준 방향만 새 ID에 쓴다.
  /// 비우거나 null을 돌려주면(삭제와 추가가 한 번에 반영된 경우 등) 옛 카드의
  /// 방향을 옮기지 않고 새 카드를 정방향으로 둔다.
  final bool? Function(String oldId, String newId)? swappedAfterReplace;

  /// 두 카드의 위치만 서로 바뀌었을 때 방향을 새로 정할 카드와 그 방향.
  /// 이 변경을 만든 쪽(선택창의 위치 교환)만 알려 주며, 비우거나 null을 돌려주면
  /// 두 카드 모두 자기 방향을 유지한다.
  final ({String id, bool swapped})? Function(String firstId, String secondId)?
  swappedAfterExchange;

  const MarketChartCarousel({
    super.key,
    required this.itemIds,
    required this.cardBuilder,
    this.active = true,
    this.trailing,
    this.swappedAfterReplace,
    this.swappedAfterExchange,
  });

  @override
  State<MarketChartCarousel> createState() => _MarketChartCarouselState();
}

/// 환율 차트 캐러셀 위젯 상태 클래스
class _MarketChartCarouselState extends State<MarketChartCarousel> {
  final PageController _pageController = PageController();

  int currentPage = 0;

  ChartPeriod _selectedPeriod = ChartPeriod.oneMonth;

  // 기간을 바꾸면 카드가 새로 만들어지므로 통화 방향은 캐러셀이 카드별로 보관한다.
  final _swapStore = ChartSwapStore();
  Set<String> _swappedIds = {};
  bool _swapLoaded = false;

  // 저장값을 읽기 전에 통화가 바뀐 카드의 방향(새 ID → 뒤집힘). 읽은 뒤 반영한다.
  final Map<String, bool> _pendingSwaps = {};

  // 위치 교환으로 방향이 정해져 이번 프레임에 움직임 없이 표시할 카드.
  String? _instantSwapId;

  // 통화나 기간을 바꾸면 카드가 새로 만들어지므로 입력한 금액도 캐러셀이 카드별로 보관한다.
  final Map<String, String> _amounts = {};

  // 초점이 페이지(카드, 추가 페이지) 안에 있는지 알아내는 데만 쓴다. 스스로 초점을 받지 않고
  // Tab 순서에도 들지 않는다.
  final _pagesFocus = FocusNode(
    debugLabel: 'market-chart-pages',
    canRequestFocus: false,
    skipTraversal: true,
  );

  // 초점이 있던 페이지가 숨겨지거나 사라지면 Flutter는 초점 기록의 바로 앞 항목으로 돌려보낸다.
  // 그 항목이 전에 쓴 입력칸이면 키보드가 뜨고 화면이 입력칸으로 올라가므로, 그 전에 기록째 푼다.
  // 페이지 밖 입력칸에 초점이 있을 때는 건드리지 않아, 키보드를 띄운 채로 카드를 넘길 수 있다.
  // 카드 안 금액 입력칸은 페이지에 속하므로 초점이 풀리고 키보드도 닫힌다.
  void _releasePageFocus() {
    if (_pagesFocus.hasFocus) FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  void initState() {
    super.initState();
    _swapStore.read().then((ids) {
      if (!mounted) return;
      setState(() {
        // 저장값을 읽은 뒤에만 정리해 읽기 전 상태로 기존 값을 지우지 않는다.
        _swappedIds = ChartSwapStore.retained(ids, widget.itemIds);
        _swapLoaded = true;
        _pendingSwaps.forEach(_setSwap);
        _pendingSwaps.clear();
      });
      unawaited(_swapStore.retain(widget.itemIds));
    });
  }

  // 메모리와 저장값의 [id] 방향을 정한다(같은 값이어도 남은 옛 저장값을 덮어쓴다).
  void _setSwap(String id, bool swapped) {
    _swappedIds = {..._swappedIds};
    swapped ? _swappedIds.add(id) : _swappedIds.remove(id);
    unawaited(_swapStore.write(id, swapped: swapped));
  }

  // 같은 자리 카드 하나의 ID만 바뀌었으면 (옛 ID, 새 ID)를 돌려준다.
  static (String, String)? _replacedInPlace(
    List<String> oldIds,
    List<String> newIds,
  ) {
    if (oldIds.length != newIds.length) return null;
    (String, String)? replaced;
    for (var i = 0; i < oldIds.length; i++) {
      if (oldIds[i] == newIds[i]) continue;
      if (replaced != null) return null;
      replaced = (oldIds[i], newIds[i]);
    }
    if (replaced == null ||
        newIds.contains(replaced.$1) ||
        oldIds.contains(replaced.$2)) {
      return null;
    }
    return replaced;
  }

  // 두 카드의 위치만 서로 바뀌었으면 그 두 ID를 돌려준다.
  static (String, String)? _exchangedPositions(
    List<String> oldIds,
    List<String> newIds,
  ) {
    if (oldIds.length != newIds.length) return null;
    final changed = [
      for (var i = 0; i < oldIds.length; i++)
        if (oldIds[i] != newIds[i]) i,
    ];
    if (changed.length != 2 ||
        oldIds[changed[0]] != newIds[changed[1]] ||
        oldIds[changed[1]] != newIds[changed[0]]) {
      return null;
    }
    return (oldIds[changed[0]], oldIds[changed[1]]);
  }

  // 위치 교환으로 옮겨 온 카드의 방향을 알려 준 대로 정한다. 다른 차트로 바뀌어 보이는
  // 것이라 스왑을 눌렀을 때의 움직임 없이 바로 표시한다.
  void _applyExchangedDirection(String firstId, String secondId) {
    final direction = widget.swappedAfterExchange?.call(firstId, secondId);
    if (direction == null) return;
    if (!_swapLoaded) {
      _pendingSwaps[direction.id] = direction.swapped;
      return;
    }
    _setSwap(direction.id, direction.swapped);
    _instantSwapId = direction.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _instantSwapId = null);
    });
  }

  void _toggleSwap(String id) {
    final swapped = !_swappedIds.contains(id);
    setState(() {
      _swappedIds = {..._swappedIds};
      swapped ? _swappedIds.add(id) : _swappedIds.remove(id);
    });
    unawaited(_swapStore.write(id, swapped: swapped));
  }

  @override
  void didUpdateWidget(covariant MarketChartCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!listEquals(oldWidget.itemIds, widget.itemIds)) _releasePageFocus();

    // 선택창에서 카드의 통화를 바꾸면 화면에 보이던 좌우가 유지되도록 알려 준
    // 방향을 새 ID에 쓴다. 알려 준 방향이 없으면 다른 쌍으로 바뀐 것이므로
    // 옛 카드의 방향을 옮기지 않고 정방향으로 둔다.
    final replaced = _replacedInPlace(oldWidget.itemIds, widget.itemIds);
    if (replaced != null) {
      final (oldId, newId) = replaced;
      // 같은 자리에서 통화만 바꾼 것이므로 입력한 금액은 새 환율로 다시 계산되게 넘긴다.
      final amount = _amounts.remove(oldId);
      if (amount != null) _amounts[newId] = amount;
      if (!_swapLoaded) _pendingSwaps.remove(oldId);
      final swapped = widget.swappedAfterReplace?.call(oldId, newId) ?? false;
      if (_swapLoaded) {
        _setSwap(newId, swapped);
      } else {
        _pendingSwaps[newId] = swapped;
      }
    }
    final exchanged = _exchangedPositions(oldWidget.itemIds, widget.itemIds);
    if (exchanged != null) _applyExchangedDirection(exchanged.$1, exchanged.$2);
    _amounts.removeWhere((id, _) => !widget.itemIds.contains(id));

    // 삭제된 통화나 바뀐 기준 통화의 옛 조합은 방향 저장값에서 지운다.
    // 있던 카드를 모두 지워 비었으면 그 카드들의 방향도 지운다(다시 추가하면 정방향).
    if (_swapLoaded && !listEquals(oldWidget.itemIds, widget.itemIds)) {
      final emptied = widget.itemIds.isEmpty;
      _swappedIds = ChartSwapStore.retained(
        _swappedIds,
        widget.itemIds,
        emptied: emptied,
      );
      unawaited(_swapStore.retain(widget.itemIds, emptied: emptied));
    }

    // 삭제/재정렬 후에도 보고 있던 카드를 가능한 한 유지한다. 그 카드의 통화만
    // 바뀌었거나 지워졌으면 같은 자리(없으면 마지막 카드)에 머문다. 추가 페이지에서
    // 카드를 더했으면 새 카드로 간다. 두 카드의 위치만 바뀌었으면 페이지를 그대로 두어
    // 지금 자리에서 고른 차트를 보여 준다.
    final oldIds = oldWidget.itemIds;
    final newIds = widget.itemIds;
    int nextPage;
    if (exchanged != null) {
      nextPage = currentPage;
    } else if (currentPage < oldIds.length) {
      final index = newIds.indexOf(oldIds[currentPage]);
      nextPage = index >= 0 ? index : math.min(currentPage, newIds.length - 1);
    } else {
      nextPage = newIds.length > oldIds.length
          ? newIds.length - 1
          : currentPage;
    }
    nextPage = nextPage.clamp(0, math.max(0, _pageCount - 1));
    if (nextPage != currentPage || newIds.length != oldIds.length) {
      currentPage = nextPage;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _pageController.hasClients &&
            widget.itemIds.isNotEmpty) {
          _pageController.jumpToPage(currentPage);
        }
      });
    }
  }

  int get _pageCount =>
      widget.itemIds.length + (widget.trailing == null ? 0 : 1);

  // 키보드로 기간을 바꿔 새 카드의 선택된 기간 버튼에 초점을 줘야 하는지. 새 카드를 만드는
  // 프레임에만 true로 두어, 뒤에 다른 이유로 만들어지는 카드가 초점을 가져가지 않게 한다.
  bool _focusSelectedPeriod = false;

  /// 기본 글자 크기에서의 카드 높이.
  static const cardHeight = 450.0;

  /// 글자 배율이 1 늘 때 카드 위쪽(통화쌍·환율 요약·금액 환산·갱신 상태·기간 버튼)이
  /// 늘어나는 높이. 360dp 폭에서 200%일 때 위쪽이 약 191px 늘어 그래프 자리가 없어지고
  /// 19px 넘쳤다(2026-11-14 측정). 이만큼 카드를 키워 큰 글자에서도 그래프가
  /// 기본 크기와 비슷한 높이로 남게 한다. 요약·기간 버튼은 글자 배율에 상한이 있어
  /// 중간 배율에서는 실제보다 조금 넉넉하게 늘어난다.
  static const _growthPerTextScale = 191.0;

  /// 글자 배율에 맞춘 카드 높이. 기본 크기 이하에서는 [cardHeight] 그대로다.
  static double cardHeightFor(TextScaler textScaler) {
    // 비선형 배율(Android 14+)도 있어 본문 크기 하나를 기준으로 배율을 잰다.
    final scale = textScaler.scale(14) / 14;
    // 소수 높이는 안쪽 배치(가운데 맞춤 등)에 미세한 오차를 남기므로 정수로 맞춘다.
    return (cardHeight + math.max(0, scale - 1) * _growthPerTextScale)
        .roundToDouble();
  }

  void _changePeriod(ChartPeriod period, {required bool focused}) {
    if (period == _selectedPeriod) return;
    // 기간을 바꾸면 카드가 새로 만들어져 안에 있던 초점이 사라진다. 사라지기 전에 풀어
    // 전에 쓴 입력칸으로 돌아가지 않게 한다.
    _releasePageFocus();
    // 키보드로 눌렀으면(누른 버튼에 초점이 있었으면) 새 카드의 선택된 버튼으로 초점을
    // 이어 준다. 터치로 눌렀으면 초점을 푼 채로 둔다.
    if (focused) {
      _focusSelectedPeriod = true;
      // 넘길 때 처음 만들어지는 카드는 캐러셀을 다시 그리지 않고 범위 값을 읽으므로
      // setState로 범위까지 되돌린다.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _focusSelectedPeriod = false);
      });
    }
    setState(() {
      _selectedPeriod = period;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 카드를 모두 지웠어도 추가 페이지가 있으면 그것만 보여 준다.
    if (_pageCount == 0) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 기간 버튼은 각 카드 안 그래프 아래에 있다. 기간은 카드끼리 같아 여기서 들고 있는다.
        ChartPeriodScope(
          period: _selectedPeriod,
          onChanged: _changePeriod,
          focusSelected: _focusSelectedPeriod,
          child: SizedBox(
            height: cardHeightFor(MediaQuery.textScalerOf(context)),
            child: Focus(
              focusNode: _pagesFocus,
              includeSemantics: false,
              child: PageView.builder(
                controller: _pageController,
                itemCount: _pageCount,
                // 카드가 자리를 옮겨도 받아 둔 데이터와 상태를 그대로 쓰게 한다.
                findChildIndexCallback: (key) {
                  if (key is! ValueKey<String>) return null;
                  final index = widget.itemIds.indexOf(key.value);
                  return index < 0 ? null : index;
                },
                onPageChanged: (index) {
                  _releasePageFocus();
                  setState(() {
                    currentPage = index;
                  });
                },
                itemBuilder: (context, index) {
                  if (index >= widget.itemIds.length) {
                    return KeyedSubtree(
                      key: const ValueKey('market-chart-trailing'),
                      child: widget.trailing!,
                    );
                  }
                  final id = widget.itemIds[index];
                  return KeyedSubtree(
                    key: ValueKey(id),
                    // 항상 두어 값이 바뀌어도 카드의 위치(상태)가 그대로다.
                    // 넘겨 둔 카드는 상태를 유지한 채 화면 밖에 남으므로, 키보드로 조작되지 않게
                    // 초점에서 뺀다. 조회 여부(shouldLoad)와 달리 active에 묶지 않아, 조회만
                    // 꺼 둔 캐러셀에서도 지금 보이는 카드는 초점을 받는다.
                    child: ExcludeFocus(
                      excluding: index != currentPage,
                      child: InstantSwapScope(
                        instant: id == _instantSwapId,
                        child: ChartAmountScope(
                          text: _amounts[id] ?? '',
                          onChanged: (text) => _amounts[id] = text,
                          child: widget.cardBuilder(
                            context,
                            index,
                            _selectedPeriod,
                            widget.active && currentPage == index,
                            _swappedIds.contains(id) ||
                                (_pendingSwaps[id] ?? false),
                            _swapLoaded ? () => _toggleSwap(id) : null,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _buildPageIndicator(),
      ],
    );
  }

  // 페이지 인디케이터를 빌드하는 메서드
  Widget _buildPageIndicator() {
    if (_pageCount <= 1) {
      return const SizedBox.shrink();
    }

    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(_pageCount, (index) {
        final isSelected = currentPage == index;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: isSelected ? 18 : 7,
          height: 7,
          decoration: BoxDecoration(
            color: isSelected
                ? colorScheme.primary
                : colorScheme.outlineVariant,
            borderRadius: BorderRadius.circular(99),
          ),
        );
      }),
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    _pagesFocus.dispose();
    super.dispose();
  }
}
