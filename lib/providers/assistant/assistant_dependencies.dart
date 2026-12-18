import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../models/assistant/assistant_request.dart';
import '../../services/assistant_api_service.dart';
import '../../services/map/location_service.dart';
import '../duty_free/duty_free_provider.dart';
import '../exchange/exchange_provider.dart';
import '../map/map_provider.dart';

/// 집사 API. 테스트에서 바꾼다.
final assistantApiServiceProvider = Provider<AssistantApiService>((ref) {
  final service = AssistantApiService();
  ref.onDispose(service.dispose);
  return service;
});

/// 지시 만료 판단에 쓰는 현재 시각. 테스트에서 바꾼다.
final assistantClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

/// 위치 답에 쓸 현재 위치. 권한·서비스 오류는 [LocationServiceException]으로 던진다.
final assistantPositionProvider = Provider<Future<Position> Function()>(
  (_) => const LocationService().getCurrentPosition,
);

/// 보내는 순간의 앱 상태를 요청 문맥으로 만든다. 지도 목록은 화면에 보이는 순서다.
/// [resultSetId]는 지금 지도 목록이 집사가 보여 준 목록 그대로일 때만 넣는다.
typedef AssistantContextReader =
    AssistantContext Function({
      String? resultSetId,
      List<String>? shownPlaceIds,
    });

final assistantContextReaderProvider = Provider<AssistantContextReader>((ref) {
  return ({String? resultSetId, List<String>? shownPlaceIds}) {
    final map = ref.read(mapProvider);
    final placeIds = [
      for (final place in map.searchResults.take(AssistantContext.maxPlaceIds))
        place.id,
    ];
    final sameList =
        shownPlaceIds != null &&
        shownPlaceIds.length == placeIds.length &&
        shownPlaceIds.toSet().containsAll(placeIds);
    return AssistantContext(
      preferredCurrency: ref.read(exchangeProvider).baseCurrency.code,
      travelCountries: ref.read(dutyFreeProvider).travel?.countries ?? const [],
      resultSetId: sameList ? resultSetId : null,
      placeIds: placeIds,
      selectedPlaceId: map.selectedPlace?.id,
    );
  };
});
