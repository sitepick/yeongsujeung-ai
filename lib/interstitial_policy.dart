/// 전면 광고(Interstitial) 노출 조건을 계산하는 순수 Dart 도우미.
///
/// - 쿨타임: 전면 광고는 최소 3분(180초) 간격으로만 노출한다.
/// - 추천 1: 엑셀 저장/공유 완료 직후 쿨타임이 지났으면 1회 노출.
/// - 영수증 저장은 전면 광고를 띄우지 않는다(사용자 요청으로 제거).
library;

/// 전면 광고 최소 노출 간격(3분).
const Duration interstitialCooldown = Duration(seconds: 180);

/// 전면 광고 노출 여부를 판단하는 상태(쿨타임).
class InterstitialPolicy {
  InterstitialPolicy({this.cooldown = interstitialCooldown, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Duration cooldown;
  final DateTime Function() _clock;

  DateTime? _lastShownAt;

  /// 마지막으로 전면 광고를 실제로 보여 준 시각.
  DateTime? get lastShownAt => _lastShownAt;

  /// 지금 전면 광고를 보여도 되는지(쿨타임이 지났는지).
  bool canShow([DateTime? now]) {
    final time = now ?? _clock();
    final last = _lastShownAt;
    if (last == null) return true;
    return !time.isBefore(last.add(cooldown));
  }

  /// 엑셀 저장/공유 성공 직후 전면 광고를 보여도 되는지(쿨타임만 확인).
  bool registerExcelExport([DateTime? now]) => canShow(now);

  /// 실제로 전면 광고를 보여 준 시각을 기록한다.
  void markShown([DateTime? now]) {
    _lastShownAt = now ?? _clock();
  }

  /// 상태를 초기화한다(테스트 및 AdService.resetInterstitialForTest에서 사용).
  void reset() {
    _lastShownAt = null;
  }
}
