/// 전면 광고(Interstitial) 노출 조건을 계산하는 순수 Dart 도우미.
///
/// - 쿨타임: 전면 광고는 최소 3분(180초) 간격으로만 노출한다.
/// - 추천 1: 엑셀 저장/공유 완료 직후 쿨타임이 지났으면 1회 노출.
/// - 추천 2: 영수증 저장 성공 건수가 3의 배수(3·6·9…)에 도달하고
///   쿨타임이 지났으면 1회 노출.
library;

/// 전면 광고 최소 노출 간격(3분).
const Duration interstitialCooldown = Duration(seconds: 180);

/// 영수증 저장 성공 몇 건마다 전면 광고를 고려할지.
const int receiptSavesPerInterstitial = 3;

/// 전면 광고 노출 여부를 판단하는 상태(쿨타임 + 저장 횟수).
class InterstitialPolicy {
  InterstitialPolicy({this.cooldown = interstitialCooldown, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Duration cooldown;
  final DateTime Function() _clock;

  int _completedSaves = 0;
  DateTime? _lastShownAt;

  /// 지금까지 성공한 영수증 저장 건수.
  int get completedSaves => _completedSaves;

  /// 마지막으로 전면 광고를 실제로 보여 준 시각.
  DateTime? get lastShownAt => _lastShownAt;

  /// 지금 전면 광고를 보여도 되는지(쿨타임이 지났는지).
  bool canShow([DateTime? now]) {
    final time = now ?? _clock();
    final last = _lastShownAt;
    if (last == null) return true;
    return !time.isBefore(last.add(cooldown));
  }

  /// 영수증 저장 성공 [count]건을 기록한다.
  /// 이번 저장으로 성공 건수가 3의 배수 구간을 새로 넘었고 쿨타임도 지났으면 true.
  bool registerReceiptSaves(int count, [DateTime? now]) {
    if (count <= 0) return false;
    final before = _completedSaves ~/ receiptSavesPerInterstitial;
    _completedSaves += count;
    final after = _completedSaves ~/ receiptSavesPerInterstitial;
    return after > before && canShow(now);
  }

  /// 엑셀 저장/공유 성공 직후 전면 광고를 보여도 되는지(쿨타임만 확인).
  bool registerExcelExport([DateTime? now]) => canShow(now);

  /// 실제로 전면 광고를 보여 준 시각을 기록한다.
  void markShown([DateTime? now]) {
    _lastShownAt = now ?? _clock();
  }

  /// 상태를 초기화한다(테스트 및 AdService.resetInterstitialForTest에서 사용).
  void reset() {
    _completedSaves = 0;
    _lastShownAt = null;
  }
}
