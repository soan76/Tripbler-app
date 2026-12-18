import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/exchange/exchange_calculator.dart';
import '../../models/assistant/assistant_request.dart';
import '../../models/assistant/assistant_response.dart';
import '../../models/place_model.dart';
import '../../presentation/assistant/assistant_phrases.dart';
import '../map/map_provider.dart';
import '../tab_provider.dart';
import '../translation/translation_home_provider.dart';

/// 지시 하나를 실행한 결과. [text]는 말풍선에 보일 문장이며 보조 지시는 null일 수 있다.
class AssistantActionOutcome {
  const AssistantActionOutcome(this.status, {this.errorCode, this.text});

  final String status;
  final String? errorCode;
  final String? text;

  bool get succeeded => status == AssistantActionResult.succeeded;
}

/// 서버 실행 지시를 다시 검증하고 앱 상태(탭, 지도, 번역 화면)에 반영한다
/// (backend/docs/assistant-api/actions.md 5절). 위젯이 아니라 Notifier가 부른다.
class AssistantActionRunner {
  AssistantActionRunner(this._ref);

  final Ref _ref;

  static const int maxPlaces = 20;
  static final double _maxAmount = 1e12;

  static const Map<String, int> _tabs = {
    'exchange': 0,
    'map': 1,
    'translation': 2,
    'schedule': 3,
    'duty_free': 4,
  };

  static const int _mapTab = 1;
  static const int _translationTab = 2;

  AssistantActionOutcome run(AssistantAction action) {
    try {
      return switch (action.type) {
        AssistantAction.showPlaces => _showPlaces(action),
        AssistantAction.showPlaceDetail => _showPlaceDetail(action),
        AssistantAction.exchangeCalculate => _calculate(action),
        AssistantAction.tabOpen => _openTab(action),
        AssistantAction.screenOpen => _openScreen(action),
        _ => const AssistantActionOutcome(
          AssistantActionResult.rejected,
          errorCode: 'UNKNOWN_ACTION',
          text: AssistantPhrases.unsupportedAction,
        ),
      };
    } on FormatException {
      return _rejected(action);
    }
  }

  AssistantActionOutcome _showPlaces(AssistantAction action) {
    final raw = action.data['places'];
    if (raw is! List || raw.isEmpty || raw.length > maxPlaces) {
      return _rejected(action);
    }
    final places = [
      for (final item in raw)
        if (item is Map<String, dynamic>)
          PlaceModel.fromJson(item)
        else
          throw const FormatException('장소 형식이 아닙니다.'),
    ];
    final label = action.succeeded?.values['label'];
    final outcome = _succeeded(action);
    // 지도로 넘어가면 집사 말풍선이 보이지 않으므로 같은 문구를 검색창 아래에도 띄운다.
    final shown = _ref
        .read(mapProvider.notifier)
        .showAssistantPlaces(
          places,
          label: label is String ? label : null,
          notice: outcome.text,
        );
    if (!shown) {
      return _failed(action, 'MAP_UNAVAILABLE');
    }
    _ref.read(tabProvider.notifier).selectTab(_mapTab);
    return outcome;
  }

  AssistantActionOutcome _showPlaceDetail(AssistantAction action) {
    final raw = action.data['place'];
    if (raw is! Map<String, dynamic>) return _rejected(action);
    _ref
        .read(mapProvider.notifier)
        .applyAssistantPlaceDetail(PlaceModel.fromJson(raw));
    // 보조 지시: 본문 문구는 응답의 message가 맡는다.
    return const AssistantActionOutcome(AssistantActionResult.succeeded);
  }

  AssistantActionOutcome _calculate(AssistantAction action) {
    final data = action.data;
    final amount = data['amount'];
    final rate = data['rate'];
    final from = data['fromCurrency'];
    final to = data['toCurrency'];
    final code = RegExp(r'^[A-Z]{3}$');
    if (amount is! num ||
        rate is! num ||
        from is! String ||
        to is! String ||
        !code.hasMatch(from) ||
        !code.hasMatch(to) ||
        !amount.isFinite ||
        amount <= 0 ||
        amount > _maxAmount ||
        !rate.isFinite ||
        rate <= 0) {
      return _rejected(action);
    }
    final converted = const ExchangeCalculator().convertFromBase(
      baseAmount: amount.toDouble(),
      rate: rate.toDouble(),
    );
    final rateDate = data['rateDate'];
    return AssistantActionOutcome(
      AssistantActionResult.succeeded,
      text: AssistantPhrases.exchangeConverted(
        amount: amount.toDouble(),
        fromCurrency: from,
        converted: converted,
        toCurrency: to,
        rateDate: rateDate is String ? rateDate : null,
        stale: data['stale'] == true,
      ),
    );
  }

  AssistantActionOutcome _openTab(AssistantAction action) {
    final index = _tabs[action.data['tab']];
    if (index == null) return _rejected(action);
    _ref.read(tabProvider.notifier).selectTab(index);
    return _succeeded(action);
  }

  AssistantActionOutcome _openScreen(AssistantAction action) {
    final view = _ref.read(translationTabViewProvider.notifier);
    switch (action.data['screen']) {
      case 'photo_translation':
        view.openCamera();
      case 'voice_translation':
        view.openVoice();
      default:
        return _rejected(action);
    }
    _ref.read(tabProvider.notifier).selectTab(_translationTab);
    return _succeeded(action);
  }

  static AssistantActionOutcome _succeeded(AssistantAction action) =>
      AssistantActionOutcome(
        AssistantActionResult.succeeded,
        text: action.succeeded == null
            ? null
            : AssistantPhrases.message(action.succeeded),
      );

  static AssistantActionOutcome _failed(AssistantAction action, String code) =>
      AssistantActionOutcome(
        AssistantActionResult.failed,
        errorCode: code,
        text: AssistantPhrases.message(
          action.failed,
          status: AssistantResponse.failed,
        ),
      );

  static AssistantActionOutcome _rejected(AssistantAction action) =>
      const AssistantActionOutcome(
        AssistantActionResult.rejected,
        errorCode: 'INVALID_ACTION',
        text: AssistantPhrases.unsupportedAction,
      );
}
