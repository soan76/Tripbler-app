import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

/// 번역 카메라의 배율(줌) 제어. [TranslationCamera]가 컨트롤러를 붙이고 떼며 쓴다.
///
/// - 범위: 앱 범위([minLimit]~[maxLimit])와 기기가 지원하는 범위가 겹치는 부분. 기기 범위를 읽지 못하면
///   배율을 바꿀 수 없다(1×만).
/// - 기기 배율을 바꾸므로 미리보기와 찍은 사진이 함께 확대되고 사진 비율은 그대로다.
/// - 두 손가락 줌은 매 프레임 배율을 바꾼다. 기기에는 [sendInterval]마다 마지막 값만 보낸다. 앞 요청의
///   응답은 기다리지 않는다: Android(CameraX)는 배율이 실제 화면에 반영된 뒤에야 응답해, 기다리면 배율이
///   띄엄띄엄 바뀌어 끊겨 보인다. 새 요청이 오면 앞 요청은 기기가 취소하고 마지막 값이 남는다.
/// - 컨트롤러를 떼면 아직 보내지 않은 값은 버려, 이전 요청이 새 컨트롤러에 반영되지 않는다.
class TranslationCameraZoom {
  /// 앱이 허용하는 가장 작은·큰 배율.
  static const double minLimit = 0.6;
  static const double maxLimit = 10;

  /// 기본 배율(범위 밖이면 범위 안 가장 가까운 값).
  static const double defaultLevel = 1;

  /// 기기에 배율을 보내는 간격(카메라 미리보기 약 30프레임에 맞춘다).
  static const Duration sendInterval = Duration(milliseconds: 33);

  final ValueNotifier<double> _level = ValueNotifier<double>(defaultLevel);
  CameraController? _controller;
  double _min = defaultLevel;
  double _max = defaultLevel;
  bool _isDisposed = false;

  // 붙은 컨트롤러에 아직 보내지 않은 마지막 배율, 다음에 보낼 시각, 마지막으로 보낸 요청.
  double? _pending;
  Timer? _timer;
  Future<void>? _lastSent;

  /// 지금 배율(화면 표시용). 기기에 아직 보내는 중이어도 마지막으로 요청한 값이다.
  ValueListenable<double> get level => _level;

  /// 지금 컨트롤러에서 쓸 수 있는 배율 범위.
  double get min => _min;
  double get max => _max;

  /// 배율을 바꿀 수 있는지(기기 범위를 읽었고 범위가 한 점이 아니다).
  bool get isAdjustable => _controller != null && _max - _min > 0.01;

  /// 기본 배율을 지금 범위에 맞춘 값.
  double get defaultInRange => defaultLevel.clamp(_min, _max).toDouble();

  /// [controller]가 지원하는 배율 범위를 읽어 앱 범위와 겹치는 부분을 돌려준다. 읽지 못하면 null.
  static Future<({double min, double max})?> readRange(
    CameraController controller,
  ) async {
    try {
      final deviceMin = await controller.getMinZoomLevel();
      final deviceMax = await controller.getMaxZoomLevel();
      if (!deviceMin.isFinite || !deviceMax.isFinite || deviceMax < deviceMin) {
        return null;
      }
      final low = math.max(minLimit, deviceMin);
      final high = math.min(maxLimit, deviceMax);
      if (high < low) {
        // 기기 범위가 앱 범위와 겹치지 않는다: 기본값에 가장 가까운 기기 배율 하나만 쓴다.
        final only = defaultLevel.clamp(deviceMin, deviceMax).toDouble();
        return (min: only, max: only);
      }
      return (min: low, max: high);
    } catch (error) {
      debugPrint('카메라 배율 범위 확인 실패: ${error.runtimeType}');
      return null;
    }
  }

  /// [controller]를 붙이고 [range]를 쓴다. 기본 배율이 기기 기본(1×)과 다르면 기기에 보낸다.
  void attach(CameraController controller, ({double min, double max})? range) {
    if (_isDisposed) {
      return;
    }
    _clearRequests();
    _controller = controller;
    _min = range?.min ?? defaultLevel;
    _max = range?.max ?? defaultLevel;
    final initial = defaultInRange;
    _level.value = initial;
    if (range != null && initial != defaultLevel) {
      _queue(controller, initial);
    }
  }

  /// 컨트롤러를 뗀다(닫기·바꾸기 전). 보내지 않은 배율은 버리고 표시는 기본값으로 돌린다.
  void detach() {
    _clearRequests();
    _controller = null;
    _min = defaultLevel;
    _max = defaultLevel;
    if (!_isDisposed) {
      _level.value = defaultLevel;
    }
  }

  /// 배율을 [requested]로 바꾼다(범위로 자른다). 붙은 컨트롤러가 없거나 바꿀 수 없으면 무시한다.
  void set(double requested) {
    final controller = _controller;
    if (_isDisposed || controller == null || !isAdjustable) {
      return;
    }
    final level = requested.clamp(_min, _max).toDouble();
    if (level == _level.value) {
      return;
    }
    _level.value = level;
    _queue(controller, level);
  }

  /// 마지막으로 요청한 배율이 기기에 반영될 때까지(실패 포함) 기다린다. 촬영 직전에 쓴다.
  Future<void> settled(CameraController controller) {
    if (!identical(_controller, controller)) {
      return Future<void>.value();
    }
    _sendPending(controller);
    return _lastSent ?? Future<void>.value();
  }

  // 앞에 보낸 지 [sendInterval]이 지났으면 바로 보내고, 아니면 그때 마지막 값을 보낸다.
  void _queue(CameraController controller, double level) {
    _pending = level;
    if (_timer == null) {
      _sendPending(controller);
      _startTimer(controller);
    }
  }

  void _startTimer(CameraController controller) {
    _timer = Timer(sendInterval, () {
      _timer = null;
      if (_pending != null) {
        _sendPending(controller);
        _startTimer(controller);
      }
    });
  }

  void _sendPending(CameraController controller) {
    final level = _pending;
    if (level != null) {
      _pending = null;
      _lastSent = _send(controller, level);
    }
  }

  static Future<void> _send(CameraController controller, double level) async {
    try {
      await controller.setZoomLevel(level);
    } catch (error) {
      debugPrint('카메라 배율 변경 실패: ${error.runtimeType}');
    }
  }

  void _clearRequests() {
    _timer?.cancel();
    _timer = null;
    _pending = null;
    _lastSent = null;
  }

  void dispose() {
    if (_isDisposed) {
      return;
    }
    detach();
    _isDisposed = true;
    _level.dispose();
  }
}
