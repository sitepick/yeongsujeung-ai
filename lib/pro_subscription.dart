/// 「영수증 지갑 Pro」 월 구독과 지정 이메일 VIP 무료 이용 상태를 관리한다.
///
/// - 구독 상품 ID: [proMonthlyProductId] (`receipt_wallet_pro_monthly`).
/// - `isPro`: Google Play 결제로 구독한 상태(기기 로컬 캐시 + 구매 스트림으로 동기화).
/// - `isVip`: Supabase `vip_users` 에 본인 이메일이 있어 무료로 Pro 기능을 쓰는 상태.
/// - `hasProAccess == isPro || isVip` 이면 광고를 모두 숨기고 `AI 정밀 판독`을 광고 없이 실행한다.
///
/// 안전 규칙
/// - Play Console 에 상품이 등록되지 않았거나 스토어가 응답하지 않아도 예외를 던지지 않고
///   "출시 후 Google Play에서 결제할 수 있습니다" 안내로 넘어간다.
/// - VIP 이메일 목록은 앱에 하드코딩하지 않고 Supabase(RLS: 본인 이메일 1건만 조회)에서만 읽는다.
/// - 실제 릴리스에서 무료로 Pro/ VIP 를 켜는 버튼은 두지 않는다(테스트용 값은 위젯 테스트에서만 주입).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Google Play 에 등록할 월 구독 상품 ID.
const String proMonthlyProductId = 'receipt_wallet_pro_monthly';

/// 기기에 캐시하는 Pro 구독 상태 키.
const String proSubscriptionPrefsKey = 'pro_subscription_is_pro_v1';

/// VIP 조회 결과 캐시(이메일 + 값) 키.
const String vipEmailCacheKey = 'vip_email_cache_v1';

/// 현재 사용자의 Pro/VIP 이용 상태.
@immutable
class ProAccessState {
  const ProAccessState({this.isPro = false, this.isVip = false});

  /// Google Play 월 구독 결제가 확인된 상태.
  final bool isPro;

  /// 지정 이메일 VIP 무료 이용 상태.
  final bool isVip;

  /// 광고 제거·광고 없는 AI 정밀 판독을 쓸 수 있는지.
  bool get hasProAccess => isPro || isVip;

  ProAccessState copyWith({bool? isPro, bool? isVip}) =>
      ProAccessState(isPro: isPro ?? this.isPro, isVip: isVip ?? this.isVip);

  @override
  bool operator ==(Object other) =>
      other is ProAccessState && other.isPro == isPro && other.isVip == isVip;

  @override
  int get hashCode => Object.hash(isPro, isVip);
}

/// 이 상태에서 광고를 보여도 되는지. Pro·VIP 는 모든 광고를 끈다.
bool adsAllowedFor(ProAccessState state) => !state.hasProAccess;

/// VIP 이메일 조회 함수(테스트에서 대체).
typedef VipLookup = Future<bool> Function(String email);

/// VIP 여부 RPC 조회 함수(테스트에서 대체).
typedef VipRpcLookup = Future<bool> Function();

/// Pro/VIP 상태 저장소·조회기. 앱 전체가 [ProAccessController.instance] 하나를 쓴다.
class ProAccessController extends ValueNotifier<ProAccessState> {
  ProAccessController._() : super(const ProAccessState());

  static final ProAccessController instance = ProAccessController._();

  bool _initialized = false;
  StreamSubscription<AuthState>? _authSub;

  /// 위젯 테스트에서 Supabase 없이 VIP 판정을 흉내 낼 때 사용한다.
  @visibleForTesting
  VipLookup? vipLookupOverride;

  /// 위젯 테스트에서 서버 RPC(`is_vip_user`) 조회를 흉내 낼 때 사용한다.
  @visibleForTesting
  VipRpcLookup? vipRpcOverride;

  /// 테스트에서 로그인 세션 상태를 흉내 낼 때 사용한다(값이 있으면 Supabase 대신 사용).
  @visibleForTesting
  ({bool signedIn, String? email})? sessionOverride;

  /// [initialize] 를 이미 했는지.
  bool get initialized => _initialized;

  /// 앱 시작 시 1회: 기기 캐시(구독 여부)를 읽고, 이메일이 연결돼 있으면 VIP 여부를 확인한다.
  Future<void> initialize({SharedPreferences? prefs, bool force = false}) async {
    if (_initialized && !force) return;
    _initialized = true;
    final store = await _prefs(prefs);
    if (store != null) {
      value = ProAccessState(
        isPro: store.getBool(proSubscriptionPrefsKey) ?? false,
        isVip: value.isVip,
      );
    }
    _listenAuth();
    await refreshVip(prefs: store);
  }

  SharedPreferences? _store;

  Future<SharedPreferences?> _prefs(SharedPreferences? prefs) async {
    if (prefs != null) return prefs;
    if (_store != null) return _store;
    try {
      _store = await SharedPreferences.getInstance();
      return _store;
    } catch (error) {
      debugPrint('ProAccess prefs error: $error');
      return null;
    }
  }

  /// 로그아웃·계정 전환이 일어나면 VIP 상태를 즉시 초기화하고 다시 조회한다.
  void _listenAuth() {
    if (_authSub != null) return;
    try {
      _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((state) {
        if (state.event == AuthChangeEvent.signedOut) {
          value = value.copyWith(isVip: false);
        }
        unawaited(refreshVip());
      });
    } catch (error) {
      // Supabase 초기화 전(테스트 등)에는 조용히 넘어간다.
      debugPrint('ProAccess auth listen skipped: $error');
    }
  }

  /// 현재 로그인 사용자의 이메일로 VIP 여부를 확인한다.
  /// 익명 사용자는 VIP 가 아니며, 조회 실패·오프라인은 캐시값으로 폴백한다.
  Future<void> refreshVip({SharedPreferences? prefs, String? emailOverride}) async {
    final store = await _prefs(prefs);
    final lookup = vipLookupOverride;
    if (emailOverride != null || lookup != null) {
      // 테스트·명시적 이메일 조회: 이메일 기준으로 판정한다.
      final normalized = (emailOverride ?? '').trim().toLowerCase();
      if (normalized.isEmpty) {
        value = value.copyWith(isVip: false);
        return;
      }
      await _applyVipLookup(store, normalized, () async {
        if (lookup != null) return lookup(normalized);
        return _lookupVipFromSupabase(normalized);
      });
      return;
    }

    final session = sessionOverride ?? _currentSession();
    if (!session.signedIn) {
      value = value.copyWith(isVip: false);
      return;
    }
    final normalized = (session.email ?? '').trim().toLowerCase();
    final rpc = vipRpcOverride;
    await _applyVipLookup(store, normalized, () async {
      if (rpc != null) return rpc();
      return _lookupVipFromSupabase(normalized);
    });
  }

  /// Supabase 현재 세션(로그인 여부·이메일). Supabase 초기화 전(테스트)이면 로그아웃으로 본다.
  ({bool signedIn, String? email}) _currentSession() {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      return (signedIn: user != null, email: user?.email);
    } catch (_) {
      return (signedIn: false, email: null);
    }
  }

  Future<void> _applyVipLookup(
    SharedPreferences? store,
    String normalizedEmail,
    Future<bool> Function() lookup,
  ) async {
    final cached = _readVipCache(store);
    try {
      final isVip = await lookup();
      value = value.copyWith(isVip: isVip);
      if (normalizedEmail.isNotEmpty) {
        await _writeVipCache(store, normalizedEmail, isVip);
      }
    } catch (error) {
      debugPrint('VIP lookup failed: $error');
      // 조회 실패 시 같은 이메일의 캐시가 있으면 그 값을 쓰고, 없으면 false.
      value = value.copyWith(
        isVip: normalizedEmail.isNotEmpty && cached.$1 == normalizedEmail && cached.$2,
      );
    }
  }

  /// Supabase 본인 VIP 여부를 확인한다.
  /// 1순위: `public.is_vip_user()` RPC — 서버가 auth.uid() 로 auth.users 의 이메일을 확인하므로
  ///   익명 로그인 → 이메일 연결 직후 JWT 가 갱신되지 않아 email 클레임이 없어도 정확하다.
  /// 2순위(폴백): 본인 이메일 행 직접 조회 — RPC 가 아직 없거나 실패했을 때를 대비한다.
  ///   (RLS 도 auth.uid() 기반이라 이메일 클레임이 없어도 동작한다.)
  Future<bool> _lookupVipFromSupabase(String email) async {
    final client = Supabase.instance.client;
    try {
      final result = await client.rpc('is_vip_user');
      if (result is bool) return result;
    } catch (error) {
      debugPrint('VIP rpc failed: $error');
      if (email.isEmpty) rethrow;
    }
    if (email.isEmpty) return false;
    final rows = await client.from('vip_users').select('email').eq('email', email).limit(1);
    return (rows as List).isNotEmpty;
  }

  (String, bool) _readVipCache(SharedPreferences? store) {
    final raw = store?.getString(vipEmailCacheKey);
    if (raw == null || raw.isEmpty) return ('', false);
    final parts = raw.split('|');
    if (parts.length != 2) return ('', false);
    return (parts[0], parts[1] == '1');
  }

  Future<void> _writeVipCache(SharedPreferences? store, String email, bool isVip) async {
    if (store == null) return;
    try {
      await store.setString(vipEmailCacheKey, '$email|${isVip ? '1' : '0'}');
    } catch (error) {
      debugPrint('VIP cache write error: $error');
    }
  }

  /// 구독 결제가 확인됐을 때(구매·복원) 기기에 저장한다.
  Future<void> setPro(bool isPro, {SharedPreferences? prefs}) async {
    value = value.copyWith(isPro: isPro);
    final store = await _prefs(prefs);
    try {
      await store?.setBool(proSubscriptionPrefsKey, isPro);
    } catch (error) {
      debugPrint('ProAccess save error: $error');
    }
  }

  /// 위젯·단위 테스트에서 상태를 고정한다.
  @visibleForTesting
  void resetForTest({bool isPro = false, bool isVip = false}) {
    _initialized = false;
    vipLookupOverride = null;
    vipRpcOverride = null;
    sessionOverride = null;
    value = ProAccessState(isPro: isPro, isVip: isVip);
  }
}

/// 구독 구매 시도 결과.
enum ProPurchaseOutcome {
  /// 결제가 완료되어 Pro 가 켜졌다.
  purchased,

  /// 결제가 확정 대기 중(예: 느린 카드 승인)이다.
  pending,

  /// 사용자가 결제를 취소했다.
  canceled,

  /// 스토어 미연결·상품 미등록·오프라인이라 결제를 시작할 수 없다.
  storeUnavailable,

  /// 결제 처리 중 오류가 났다.
  failed,

  /// 복원할 구매가 없다.
  nothingToRestore,
}

/// Google Play Billing(`in_app_purchase`) 연동. 스토어가 없으면 안전하게 실패만 돌려준다.
class ProPurchaseService {
  ProPurchaseService._();

  static final ProPurchaseService instance = ProPurchaseService._();

  StreamSubscription<List<PurchaseDetails>>? _sub;
  ProductDetails? _monthlyProduct;

  /// 위젯 테스트에서 `flutter test` 환경임을 확인한다(플러그인 호출 금지).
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

  /// 마지막으로 조회한 스토어 상품(가격 표시용). 없으면 null → 앱 기본 표시 가격을 쓴다.
  ProductDetails? get monthlyProduct => _monthlyProduct;

  /// 구매 스트림 구독을 시작한다. 여러 번 불러도 한 번만 연결한다.
  void start() {
    if (isTestEnvironment || _sub != null) return;
    try {
      _sub = InAppPurchase.instance.purchaseStream.listen(
        _onPurchases,
        onError: (Object error) => debugPrint('Purchase stream error: $error'),
      );
    } catch (error) {
      debugPrint('Purchase stream listen skipped: $error');
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (purchase.productID != proMonthlyProductId) continue;
      switch (purchase.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await ProAccessController.instance.setPro(true);
          break;
        case PurchaseStatus.error:
          debugPrint('Purchase error: ${purchase.error}');
          break;
        case PurchaseStatus.canceled:
        case PurchaseStatus.pending:
          break;
      }
      if (purchase.pendingCompletePurchase) {
        try {
          await InAppPurchase.instance.completePurchase(purchase);
        } catch (error) {
          debugPrint('completePurchase error: $error');
        }
      }
    }
  }

  /// 스토어에서 월 구독 상품을 조회한다. 실패하면 null.
  Future<ProductDetails?> queryMonthlyProduct() async {
    if (isTestEnvironment) return null;
    try {
      final response = await InAppPurchase.instance.queryProductDetails({proMonthlyProductId});
      if (response.productDetails.isEmpty) return null;
      _monthlyProduct = response.productDetails.first;
      return _monthlyProduct;
    } catch (error) {
      debugPrint('queryProductDetails failed: $error');
      return null;
    }
  }

  /// 월 구독을 구매한다. 스토어/상품이 없으면 [ProPurchaseOutcome.storeUnavailable].
  Future<ProPurchaseOutcome> buyMonthly() async {
    if (isTestEnvironment) return ProPurchaseOutcome.storeUnavailable;
    try {
      final available = await InAppPurchase.instance.isAvailable();
      if (!available) return ProPurchaseOutcome.storeUnavailable;
      final product = await queryMonthlyProduct();
      if (product == null) return ProPurchaseOutcome.storeUnavailable;
      start();
      final started = await InAppPurchase.instance.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      );
      if (!started) return ProPurchaseOutcome.storeUnavailable;
      // 실제 결제 결과는 purchaseStream 으로 도착한다. 지금 상태는 그대로 두고 pending 으로 안내한다.
      return ProPurchaseOutcome.pending;
    } catch (error) {
      debugPrint('buyMonthly failed: $error');
      return ProPurchaseOutcome.storeUnavailable;
    }
  }

  /// 이전에 구매한 구독을 복원한다. 복원 결과는 purchaseStream 으로 반영된다.
  Future<ProPurchaseOutcome> restore() async {
    if (isTestEnvironment) return ProPurchaseOutcome.storeUnavailable;
    try {
      final available = await InAppPurchase.instance.isAvailable();
      if (!available) return ProPurchaseOutcome.storeUnavailable;
      start();
      await InAppPurchase.instance.restorePurchases();
      return ProPurchaseOutcome.pending;
    } catch (error) {
      debugPrint('restorePurchases failed: $error');
      return ProPurchaseOutcome.storeUnavailable;
    }
  }
}
