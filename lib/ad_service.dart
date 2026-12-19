/// AdMob(Google Mobile Ads) 보상형·배너·전면 광고 서비스.
///
/// - 보상형 광고: `✨ AI 정밀 판독` 버튼을 누르면 시청하고, 시청 완료(onUserEarnedReward)
///   시점에 정밀 판독을 진행한다.
/// - 배너 광고: 홈 화면 내비게이션 바 바로 위에 작은 배너 1개를 표시한다.
/// - 전면 광고: 엑셀 저장 완료 직후(최소 3분 간격 쿨타임) 1회 노출한다.
///   영수증 저장 시에는 전면 광고를 띄우지 않는다.
/// - 광고 로드 실패·미지원 환경·위젯 테스트에서는 플러그인을 호출하지 않고 안전하게 넘어간다.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
// Flutter 3.47+ 기본 템플릿은 package:material_ui를 쓰지만, 구버전 Flutter(3.24+) 호환을 위해
// 기존 material.dart를 유지한다.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'interstitial_policy.dart';
import 'pro_subscription.dart';

// ---------------------------------------------------------------------------
// 광고 단위 ID (빌드 모드 자동 분기)
//
// - 릴리즈 빌드(kReleaseMode, Play Store 배포용): 실제 AdMob 광고 단위 ID 사용
// - 디버그·프로파일 빌드(kDebugMode / kProfileMode, flutter test 포함):
//   Google 공식 Android 테스트 광고 단위 ID 사용
//
// 테스트 빌드에서 실제 광고를 누르면 부정 클릭으로 AdMob 계정이 정지될 수 있으므로
// 릴리즈 빌드가 아니면 절대 실제 ID를 사용하지 않는다.
//
// App ID(AndroidManifest.xml의 com.google.android.gms.ads.APPLICATION_ID)도
// android/app/build.gradle.kts의 manifestPlaceholders에서 같은 규칙으로 분기한다.
//   - debug / profile: Google 테스트 App ID
//   - release:         실제 AdMob App ID (ca-app-pub-1498809733418152~6210097693)
// ---------------------------------------------------------------------------

/// Google 공식 Android 테스트 배너 광고 단위 ID (디버그·프로파일 빌드용).
const String kAdMobTestBannerUnitId = 'ca-app-pub-3940256099942544/6300978111';

/// Google 공식 Android 테스트 보상형 광고 단위 ID (디버그·프로파일 빌드용).
const String kAdMobTestRewardedUnitId = 'ca-app-pub-3940256099942544/5224354917';

/// 실제 AdMob 배너 광고 단위 ID (`하단 배너`, 릴리즈 빌드 전용).
const String kAdMobReleaseBannerUnitId = 'ca-app-pub-1498809733418152/1364965125';

/// 실제 AdMob 보상형 광고 단위 ID (`AI 정밀 판독`, 릴리즈 빌드 전용).
const String kAdMobReleaseRewardedUnitId = 'ca-app-pub-1498809733418152/6255852237';

/// Google 공식 Android 테스트 전면 광고 단위 ID (디버그·프로파일 빌드용).
const String kAdMobTestInterstitialUnitId = 'ca-app-pub-3940256099942544/1033173712';

/// 실제 AdMob 전면 광고 단위 ID (릴리즈 빌드 전용).
const String kAdMobReleaseInterstitialUnitId = 'ca-app-pub-1498809733418152/3436236871';

/// 현재 빌드 모드에 맞는 배너 광고 단위 ID.
/// 릴리즈 빌드에서만 실제 ID를 쓰고, 디버그·프로파일 빌드에서는 테스트 ID를 쓴다.
const String kAdMobBannerUnitId =
    kReleaseMode ? kAdMobReleaseBannerUnitId : kAdMobTestBannerUnitId;

/// 현재 빌드 모드에 맞는 보상형 광고 단위 ID.
/// 릴리즈 빌드에서만 실제 ID를 쓰고, 디버그·프로파일 빌드에서는 테스트 ID를 쓴다.
const String kAdMobRewardedUnitId =
    kReleaseMode ? kAdMobReleaseRewardedUnitId : kAdMobTestRewardedUnitId;

/// 현재 빌드 모드에 맞는 전면 광고 단위 ID.
/// 릴리즈 빌드에서만 실제 ID를 쓰고, 디버그·프로파일 빌드에서는 테스트 ID를 쓴다.
const String kAdMobInterstitialUnitId =
    kReleaseMode ? kAdMobReleaseInterstitialUnitId : kAdMobTestInterstitialUnitId;

/// 보상형 광고 시청 결과.
enum RewardedAdResult {
  /// 광고를 끝까지 시청해 보상을 받았다.
  rewarded,

  /// 광고를 중간에 닫아 보상을 받지 못했다.
  dismissed,

  /// 광고를 불러오지 못했거나 지금 표시할 수 없다.
  unavailable,
}

class AdService {
  AdService._();

  static final AdService instance = AdService._();

  /// 위젯 테스트에서 보상형 광고 시청 결과를 흉내 낼 때 사용한다.
  @visibleForTesting
  static Future<RewardedAdResult> Function()? showRewardedAdOverride;

  /// 위젯 테스트에서 전면 광고 노출 여부(true=노출됨)를 흉내 낼 때 사용한다.
  @visibleForTesting
  static Future<bool> Function()? showInterstitialOverride;

  /// 전면 광고 쿨타임(3분) 상태.
  static final InterstitialPolicy interstitialPolicy = InterstitialPolicy();

  /// 테스트 사이에 전면 광고 상태(쿨타임)를 초기화한다.
  @visibleForTesting
  static void resetInterstitialForTest() {
    interstitialPolicy.reset();
    showInterstitialOverride = null;
  }

  bool _initialized = false;
  Future<void>? _initializing;
  RewardedAd? _rewardedAd;
  bool _loadingRewarded = false;
  final List<Completer<bool>> _rewardWaiters = [];
  InterstitialAd? _interstitialAd;
  bool _loadingInterstitial = false;
  bool _showingInterstitial = false;

  /// 위젯 테스트(flutter test) 실행 중인지 확인한다.
  /// 테스트에서는 광고 플러그인을 호출하지 않아야 앱과 테스트가 멈추지 않는다.
  static bool get isTestEnvironment {
    if (kIsWeb) return true;
    if (const bool.fromEnvironment('FLUTTER_TEST')) return true;
    try {
      final value = Platform.environment['FLUTTER_TEST'];
      return value != null && value.toLowerCase() != 'false' && value.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Android/iOS 실기기에서 광고를 호출할 수 있는 환경인지.
  static bool get isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// 광고 SDK를 호출해도 되는 환경인지(지원 플랫폼이면서 테스트가 아닌 경우).
  bool get adsAvailable => isSupportedPlatform && !isTestEnvironment;

  /// MobileAds 초기화. 여러 번 불러도 한 번만 실행된다.
  Future<void> initialize() {
    if (!adsAvailable) return Future.value();
    if (_initialized) return Future.value();
    return _initializing ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    try {
      await MobileAds.instance.initialize();
      _initialized = true;
      preloadRewardedAd();
      preloadInterstitialAd();
    } catch (error) {
      debugPrint('AdMob init error: $error');
    } finally {
      _initializing = null;
    }
  }

  /// 보상형 광고를 미리 불러 둔다. 이미 준비됐거나 로딩 중이면 아무 일도 하지 않는다.
  void preloadRewardedAd() {
    if (!adsAvailable || _initialized == false) return;
    if (_rewardedAd != null || _loadingRewarded) return;
    _loadingRewarded = true;
    unawaited(_loadRewarded());
  }

  Future<void> _loadRewarded() async {
    try {
      await RewardedAd.load(
        adUnitId: kAdMobRewardedUnitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _loadingRewarded = false;
            _rewardedAd = ad;
            debugPrint('Rewarded ad ready');
            _notifyRewardWaiters(true);
          },
          onAdFailedToLoad: (error) {
            _loadingRewarded = false;
            debugPrint('Rewarded ad load failed: ${error.code} ${error.message}');
            _notifyRewardWaiters(false);
          },
        ),
      );
    } catch (error) {
      _loadingRewarded = false;
      debugPrint('Rewarded ad load error: $error');
      _notifyRewardWaiters(false);
    }
  }

  void _notifyRewardWaiters(bool loaded) {
    if (_rewardWaiters.isEmpty) return;
    final waiters = List<Completer<bool>>.from(_rewardWaiters);
    _rewardWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete(loaded);
    }
  }

  // ------------------------------------------------------------------ 전면 광고

  /// 전면 광고를 미리 불러 둔다. 이미 준비됐거나 로딩 중이면 아무 일도 하지 않는다.
  void preloadInterstitialAd() {
    if (!adsAvailable || _initialized == false) return;
    if (_interstitialAd != null || _loadingInterstitial || _showingInterstitial) return;
    _loadingInterstitial = true;
    unawaited(_loadInterstitial());
  }

  Future<void> _loadInterstitial() async {
    try {
      await InterstitialAd.load(
        adUnitId: kAdMobInterstitialUnitId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _loadingInterstitial = false;
            _interstitialAd = ad;
            debugPrint('Interstitial ad ready');
          },
          onAdFailedToLoad: (error) {
            _loadingInterstitial = false;
            debugPrint('Interstitial ad load failed: ${error.code} ${error.message}');
          },
        ),
      );
    } catch (error) {
      _loadingInterstitial = false;
      debugPrint('Interstitial ad load error: $error');
    }
  }

  /// 전면 광고를 표시하고 실제로 노출됐는지 돌려준다.
  /// 로드 실패·오프라인·미지원 환경·아직 로드 전이면 기다리지 않고 바로 false를 돌려줘
  /// 저장·엑셀 흐름을 절대 막지 않는다. Pro·VIP 이면 광고를 띄우지 않는다.
  Future<bool> showInterstitial() async {
    if (!adsAllowedFor(ProAccessController.instance.value)) return false;
    final override = showInterstitialOverride;
    if (override != null) return override();
    if (!adsAvailable) return false;
    await initialize();
    if (!_initialized) return false;
    final ad = _interstitialAd;
    if (ad == null) {
      preloadInterstitialAd();
      return false;
    }
    if (_showingInterstitial) return false;
    _showingInterstitial = true;
    _interstitialAd = null;
    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
      onAdShowedFullScreenContent: (ad) {
        debugPrint('Interstitial ad shown');
      },
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        if (!completer.isCompleted) completer.complete(true);
        _showingInterstitial = false;
        preloadInterstitialAd();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('Interstitial ad show failed: ${error.code} ${error.message}');
        ad.dispose();
        if (!completer.isCompleted) completer.complete(false);
        _showingInterstitial = false;
        preloadInterstitialAd();
      },
    );
    try {
      await ad.show();
    } catch (error) {
      debugPrint('Interstitial ad show error: $error');
      try {
        ad.dispose();
      } catch (_) {}
      _showingInterstitial = false;
      preloadInterstitialAd();
      return false;
    }
    return completer.future.timeout(
      const Duration(minutes: 1),
      onTimeout: () {
        _showingInterstitial = false;
        return true;
      },
    );
  }

  /// 영수증 저장 성공 시에는 전면 광고를 띄우지 않는다(기능 제거).
  /// 엑셀 저장/공유 성공 직후 호출한다. 쿨타임(3분)이 지났으면 전면 광고를 1회 노출한다.
  /// Pro·VIP 이면 아무 것도 하지 않는다.
  /// 광고를 못 띄워도 조용히 넘어간다.
  Future<void> onExcelExported() async {
    try {
      if (!adsAllowedFor(ProAccessController.instance.value)) return;
      if (!interstitialPolicy.registerExcelExport(DateTime.now())) return;
      final shown = await showInterstitial();
      if (shown) interstitialPolicy.markShown(DateTime.now());
    } catch (error) {
      debugPrint('Interstitial excel trigger error: $error');
    }
  }

  /// 보상형 광고를 표시하고, 광고가 닫힐 때까지 기다렸다가 결과를 돌려준다.
  /// 시청 완료(onUserEarnedReward) 이벤트가 발생해야 [RewardedAdResult.rewarded]가 된다.
  /// Pro·VIP 이면 광고 없이 쓸 수 있는 상태이므로 불러오지 않고 [RewardedAdResult.unavailable]을 돌려준다.
  Future<RewardedAdResult> showRewardedAd() async {
    if (!adsAllowedFor(ProAccessController.instance.value)) return RewardedAdResult.unavailable;
    final override = showRewardedAdOverride;
    if (override != null) return override();
    if (!adsAvailable) return RewardedAdResult.unavailable;

    await initialize();
    if (!_initialized) return RewardedAdResult.unavailable;

    var ad = _rewardedAd;
    if (ad == null) {
      if (!_loadingRewarded) preloadRewardedAd();
      final waiter = Completer<bool>();
      _rewardWaiters.add(waiter);
      final loaded = await waiter.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () => false,
      );
      ad = _rewardedAd;
      if (!loaded || ad == null) {
        // 다음 시도를 위해 다시 미리 불러 온다.
        if (!_loadingRewarded && _rewardedAd == null) preloadRewardedAd();
        return RewardedAdResult.unavailable;
      }
    }
    _rewardedAd = null;

    final completer = Completer<RewardedAdResult>();
    var earned = false;
    var finished = false;
    void finish(RewardedAdResult result) {
      if (finished) return;
      finished = true;
      if (!completer.isCompleted) completer.complete(result);
    }

    ad.fullScreenContentCallback = FullScreenContentCallback<RewardedAd>(
      onAdShowedFullScreenContent: (ad) {
        debugPrint('Rewarded ad shown');
      },
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        finish(earned ? RewardedAdResult.rewarded : RewardedAdResult.dismissed);
        preloadRewardedAd();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('Rewarded ad show failed: ${error.code} ${error.message}');
        ad.dispose();
        finish(RewardedAdResult.unavailable);
        preloadRewardedAd();
      },
    );

    try {
      await ad.show(
        onUserEarnedReward: (ad, reward) {
          earned = true;
          debugPrint('Rewarded ad completed: ${reward.amount} ${reward.type}');
        },
      );
    } catch (error) {
      debugPrint('Rewarded ad show error: $error');
      try {
        ad.dispose();
      } catch (_) {}
      finish(RewardedAdResult.unavailable);
      preloadRewardedAd();
      return RewardedAdResult.unavailable;
    }

    return completer.future.timeout(
      const Duration(minutes: 5),
      onTimeout: () => earned ? RewardedAdResult.rewarded : RewardedAdResult.dismissed,
    );
  }
}

/// 내비게이션 바 바로 위에 표시하는 작은 AdMob 배너 광고 위젯.
/// 광고가 없거나 테스트·미지원 환경이면 아무 공간도 차지하지 않는다.
class AdBannerWidget extends StatefulWidget {
  const AdBannerWidget({super.key});

  @override
  State<AdBannerWidget> createState() => _AdBannerWidgetState();
}

class _AdBannerWidgetState extends State<AdBannerWidget> {
  BannerAd? _bannerAd;
  BannerAd? _loadingBanner;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    // Pro·VIP 로 바뀌면 이미 불러온 배너도 내리고 자리도 차지하지 않게 한다.
    ProAccessController.instance.addListener(_onProAccessChanged);
    _loadBanner();
  }

  void _onProAccessChanged() {
    if (!mounted) return;
    if (ProAccessController.instance.value.hasProAccess) {
      setState(() {
        _bannerAd?.dispose();
        _bannerAd = null;
        _loadingBanner?.dispose();
        _loadingBanner = null;
      });
      return;
    }
    setState(() {});
    _loadBanner();
  }

  Future<void> _loadBanner() async {
    final service = AdService.instance;
    if (ProAccessController.instance.value.hasProAccess) return;
    if (!service.adsAvailable || _loading || _bannerAd != null || _loadingBanner != null) {
      return;
    }
    _loading = true;
    try {
      await service.initialize();
      if (!mounted) {
        _loading = false;
        return;
      }
      final banner = BannerAd(
        adUnitId: kAdMobBannerUnitId,
        size: AdSize.banner,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            _loading = false;
            if (!mounted) {
              ad.dispose();
              return;
            }
            setState(() {
              _loadingBanner = null;
              _bannerAd = ad as BannerAd;
            });
          },
          onAdFailedToLoad: (ad, error) {
            _loading = false;
            debugPrint('Banner ad load failed: ${error.code} ${error.message}');
            ad.dispose();
            _loadingBanner = null;
          },
        ),
      );
      _loadingBanner = banner;
      await banner.load();
    } catch (error) {
      _loading = false;
      debugPrint('Banner ad load error: $error');
      _loadingBanner?.dispose();
      _loadingBanner = null;
    }
  }

  @override
  void dispose() {
    ProAccessController.instance.removeListener(_onProAccessChanged);
    _bannerAd?.dispose();
    final loading = _loadingBanner;
    if (loading != null && !identical(loading, _bannerAd)) loading.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _bannerAd;
    if (ProAccessController.instance.value.hasProAccess) return const SizedBox.shrink();
    if (ad == null) return const SizedBox.shrink();
    return Center(
      child: SizedBox(
        width: ad.size.width.toDouble(),
        height: ad.size.height.toDouble(),
        child: AdWidget(ad: ad),
      ),
    );
  }
}
