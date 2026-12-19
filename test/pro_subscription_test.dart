// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/ad_service.dart';
import 'package:receipt_ai/main.dart';
import 'package:receipt_ai/pro_subscription.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ProAccessController.instance.resetForTest();
    AdService.resetInterstitialForTest();
  });

  tearDown(() {
    ProAccessController.instance.resetForTest();
    AdService.resetInterstitialForTest();
  });

  group('Pro·VIP 상태 계산', () {
    test('hasProAccess = isPro || isVip 이고 광고 허용 여부는 그 반대다', () {
      expect(const ProAccessState().hasProAccess, isFalse);
      expect(adsAllowedFor(const ProAccessState()), isTrue);

      expect(const ProAccessState(isPro: true).hasProAccess, isTrue);
      expect(adsAllowedFor(const ProAccessState(isPro: true)), isFalse);

      expect(const ProAccessState(isVip: true).hasProAccess, isTrue);
      expect(adsAllowedFor(const ProAccessState(isVip: true)), isFalse);

      expect(const ProAccessState(isPro: true, isVip: true).hasProAccess, isTrue);
    });

    test('상품 ID는 receipt_wallet_pro_monthly 로 고정된다', () {
      expect(proMonthlyProductId, 'receipt_wallet_pro_monthly');
    });

    test('구독 상태는 기기에 캐시되고 다음 실행에서 복원된다', () async {
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(proSubscriptionPrefsKey), isNull);

      await ProAccessController.instance.setPro(true, prefs: prefs);
      expect(ProAccessController.instance.value.isPro, isTrue);
      expect(prefs.getBool(proSubscriptionPrefsKey), isTrue);

      ProAccessController.instance.resetForTest();
      await ProAccessController.instance.initialize(prefs: prefs);
      expect(ProAccessController.instance.value.isPro, isTrue);
    });

    test('구독을 해지하면 캐시도 false 로 저장된다', () async {
      final prefs = await SharedPreferences.getInstance();
      await ProAccessController.instance.setPro(true, prefs: prefs);
      await ProAccessController.instance.setPro(false, prefs: prefs);
      expect(prefs.getBool(proSubscriptionPrefsKey), isFalse);
      expect(ProAccessController.instance.value.isPro, isFalse);
    });
  });

  group('VIP 이메일 조회', () {
    test('등록된 이메일이면 isVip=true 이고, 조회 결과를 이메일별로 캐시한다', () async {
      final prefs = await SharedPreferences.getInstance();
      ProAccessController.instance.vipLookupOverride = (email) async => email == 'vip@example.com';

      await ProAccessController.instance.refreshVip(prefs: prefs, emailOverride: 'VIP@Example.com ');
      expect(ProAccessController.instance.value.isVip, isTrue);
      expect(prefs.getString(vipEmailCacheKey), 'vip@example.com|1');

      // 다른(등록되지 않은) 이메일로 바꾸면 VIP 가 아니다.
      await ProAccessController.instance.refreshVip(prefs: prefs, emailOverride: 'other@example.com');
      expect(ProAccessController.instance.value.isVip, isFalse);
      expect(prefs.getString(vipEmailCacheKey), 'other@example.com|0');
    });

    test('익명·이메일 미연결이면 조회하지 않고 isVip=false 로 초기화한다', () async {
      final prefs = await SharedPreferences.getInstance();
      var lookups = 0;
      ProAccessController.instance.vipLookupOverride = (_) async {
        lookups++;
        return true;
      };

      await ProAccessController.instance.refreshVip(prefs: prefs, emailOverride: 'vip@example.com');
      expect(ProAccessController.instance.value.isVip, isTrue);
      expect(lookups, 1);

      // 이메일이 없으면(익명/로그아웃) 조회 없이 즉시 해제한다.
      await ProAccessController.instance.refreshVip(prefs: prefs, emailOverride: '');
      expect(ProAccessController.instance.value.isVip, isFalse);
      expect(lookups, 1);
    });

    test('조회 실패·오프라인이면 같은 이메일의 캐시로 폴백하고, 캐시가 없으면 false 다', () async {
      final prefs = await SharedPreferences.getInstance();
      ProAccessController.instance.vipLookupOverride = (_) async => true;
      await ProAccessController.instance.refreshVip(prefs: prefs, emailOverride: 'vip@example.com');
      expect(ProAccessController.instance.value.isVip, isTrue);

      // 오프라인: 같은 이메일이면 캐시값 유지
      ProAccessController.instance.vipLookupOverride = (_) async => throw Exception('offline');
      await ProAccessController.instance.refreshVip(prefs: prefs, emailOverride: 'vip@example.com');
      expect(ProAccessController.instance.value.isVip, isTrue);

      // 다른 이메일은 캐시가 없어 false
      await ProAccessController.instance.refreshVip(prefs: prefs, emailOverride: 'new@example.com');
      expect(ProAccessController.instance.value.isVip, isFalse);
    });

    test('VIP 는 유료 구독 없이도 Pro 기능을 연다', () async {
      ProAccessController.instance.resetForTest(isVip: true);
      expect(ProAccessController.instance.value.isPro, isFalse);
      expect(ProAccessController.instance.value.hasProAccess, isTrue);
    });
  });

  group('VIP 서버 조회(auth.uid 기반 RPC)', () {
    test('이메일이 없어도(익명 토큰) 로그인 세션이 있으면 RPC 로 VIP 를 확인한다', () async {
      final prefs = await SharedPreferences.getInstance();
      ProAccessController.instance.sessionOverride = (signedIn: true, email: null);
      var rpcCalls = 0;
      ProAccessController.instance.vipRpcOverride = () async {
        rpcCalls++;
        return true;
      };

      await ProAccessController.instance.refreshVip(prefs: prefs);
      expect(rpcCalls, 1);
      expect(ProAccessController.instance.value.isVip, isTrue);
      // 이메일을 모르면 캐시는 쓰지 않는다.
      expect(prefs.getString(vipEmailCacheKey), isNull);
    });

    test('이메일 연결 직후 RPC 가 true 면 이메일 기준으로 캐시도 저장한다', () async {
      final prefs = await SharedPreferences.getInstance();
      ProAccessController.instance.sessionOverride = (signedIn: true, email: 'VIP@Example.com ');
      ProAccessController.instance.vipRpcOverride = () async => true;

      await ProAccessController.instance.refreshVip(prefs: prefs);
      expect(ProAccessController.instance.value.isVip, isTrue);
      expect(prefs.getString(vipEmailCacheKey), 'vip@example.com|1');
    });

    test('로그인 세션이 없으면 RPC 를 호출하지 않고 false 다', () async {
      final prefs = await SharedPreferences.getInstance();
      ProAccessController.instance.sessionOverride = (signedIn: false, email: 'vip@example.com');
      var rpcCalls = 0;
      ProAccessController.instance.vipRpcOverride = () async {
        rpcCalls++;
        return true;
      };

      await ProAccessController.instance.refreshVip(prefs: prefs);
      expect(rpcCalls, 0);
      expect(ProAccessController.instance.value.isVip, isFalse);
    });

    test('RPC 조회가 실패하면 같은 이메일의 캐시값으로 폴백한다', () async {
      final prefs = await SharedPreferences.getInstance();
      ProAccessController.instance.sessionOverride = (signedIn: true, email: 'vip@example.com');
      ProAccessController.instance.vipRpcOverride = () async => true;
      await ProAccessController.instance.refreshVip(prefs: prefs);
      expect(ProAccessController.instance.value.isVip, isTrue);

      ProAccessController.instance.vipRpcOverride = () async => throw Exception('offline');
      await ProAccessController.instance.refreshVip(prefs: prefs);
      expect(ProAccessController.instance.value.isVip, isTrue);

      ProAccessController.instance.sessionOverride = (signedIn: true, email: 'new@example.com');
      await ProAccessController.instance.refreshVip(prefs: prefs);
      expect(ProAccessController.instance.value.isVip, isFalse);
    });

    test('앱 시작 initialize() 도 세션 기준 RPC 로 VIP 를 켠다', () async {
      final prefs = await SharedPreferences.getInstance();
      ProAccessController.instance.sessionOverride = (signedIn: true, email: 'vip@example.com');
      ProAccessController.instance.vipRpcOverride = () async => true;

      await ProAccessController.instance.initialize(prefs: prefs);
      expect(ProAccessController.instance.value.isVip, isTrue);
    });
  });

  group('VIP 상태 재조회 시점', () {
    testWidgets('앱이 포그라운드로 돌아오면 VIP 상태를 다시 확인한다', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      ProAccessController.instance.sessionOverride = (signedIn: true, email: 'vip@example.com');
      var rpcCalls = 0;
      ProAccessController.instance.vipRpcOverride = () async {
        rpcCalls++;
        return true;
      };

      await tester.pumpWidget(
        const MaterialApp(home: ProAccessLifecycleObserver(child: Scaffold(body: Text('ok')))),
      );
      expect(ProAccessController.instance.value.isVip, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(rpcCalls, 1);
      expect(ProAccessController.instance.value.isVip, isTrue);
      expect(prefs.getString(vipEmailCacheKey), 'vip@example.com|1');
    });
  });

  group('Pro·VIP 이면 광고를 띄우지 않는다', () {
    test('전면 광고·보상형 광고·엑셀 저장 트리거가 모두 건너뛴다', () async {
      ProAccessController.instance.resetForTest(isPro: true);
      var interstitialCalls = 0;
      AdService.showInterstitialOverride = () async {
        interstitialCalls++;
        return true;
      };
      AdService.showRewardedAdOverride = () async {
        interstitialCalls++;
        return RewardedAdResult.rewarded;
      };

      expect(await AdService.instance.showInterstitial(), isFalse);
      expect(await AdService.instance.showRewardedAd(), RewardedAdResult.unavailable);
      await AdService.instance.onExcelExported();
      expect(interstitialCalls, 0);
      expect(AdService.interstitialPolicy.lastShownAt, isNull);
    });

    test('Pro 가 아니면 기존처럼 엑셀 저장 직후 전면 광고 1회를 노출한다', () async {
      var shown = 0;
      AdService.showInterstitialOverride = () async {
        shown++;
        return true;
      };
      await AdService.instance.onExcelExported();
      expect(shown, 1);
    });

    testWidgets('Pro 이면 하단 배너 위젯이 공간을 차지하지 않는다', (tester) async {
      ProAccessController.instance.resetForTest(isPro: true);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(bottomNavigationBar: SafeArea(top: false, child: AdBannerWidget())),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(AdBannerWidget)).height, 0);
    });
  });

  group('영수증 지갑 Pro 카드', () {
    Future<void> pumpCard(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Padding(padding: EdgeInsets.all(16), child: ProSubscriptionCard()))),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('무료 상태에서는 광고 없이 쓰기 문구와 월 3,000원 가격이 보인다', (tester) async {
      await pumpCard(tester);
      expect(find.byKey(const ValueKey('pro-card')), findsOneWidget);
      expect(find.text('영수증 지갑 Pro'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('pro-card-subtitle'))).data, '광고 없이 쓰기 · 월 ₩3,000');
      expect(find.byKey(const ValueKey('pro-vip-badge')), findsNothing);
    });

    testWidgets('VIP 이면 카드에 VIP 무료 이용 중 배지가 보인다', (tester) async {
      ProAccessController.instance.resetForTest(isVip: true);
      await pumpCard(tester);
      expect(find.byKey(const ValueKey('pro-vip-badge')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('pro-card-subtitle'))).data, 'VIP 무료 이용 중');
      expect(find.text('VIP 무료 이용 중'), findsWidgets);
    });

    testWidgets('카드를 누르면 혜택·가격·구독하기·구매 복원이 있는 시트가 열린다', (tester) async {
      await pumpCard(tester);
      await tester.tap(find.byKey(const ValueKey('pro-card')));
      await tester.pumpAndSettle();

      expect(find.text('Pro 혜택'), findsOneWidget);
      expect(find.textContaining('모든 광고 제거'), findsOneWidget);
      expect(find.textContaining('광고 시청 없이 AI 정밀 판독'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('pro-price'))).data, '월 ₩3,000');
      expect(find.byKey(const ValueKey('pro-subscribe-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('pro-restore-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('pro-active-notice')), findsNothing);
    });

    testWidgets('스토어 미연결(디버그·미출시)에서 구독하기를 누르면 출시 후 결제 안내가 뜨고 크래시가 없다', (tester) async {
      await pumpCard(tester);
      await tester.tap(find.byKey(const ValueKey('pro-card')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pro-subscribe-button')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('pro-notice'))).data,
        '출시 후 Google Play에서 결제할 수 있습니다.',
      );
      // 결제가 되지 않았으므로 여전히 무료 상태다.
      expect(ProAccessController.instance.value.hasProAccess, isFalse);
    });

    testWidgets('구매 복원도 스토어 미연결이면 같은 안내로 안전하게 끝난다', (tester) async {
      await pumpCard(tester);
      await tester.tap(find.byKey(const ValueKey('pro-card')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pro-restore-button')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('pro-notice'))).data,
        '출시 후 Google Play에서 결제할 수 있습니다.',
      );
    });

    testWidgets('VIP 시트에는 VIP 무료 이용 안내가 보이고 구독하기 버튼 대신 이용 중 안내가 나온다', (tester) async {
      ProAccessController.instance.resetForTest(isVip: true);
      await pumpCard(tester);
      await tester.tap(find.byKey(const ValueKey('pro-card')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('pro-vip-badge')), findsWidgets);
      expect(find.byKey(const ValueKey('pro-vip-benefit')), findsOneWidget);
      expect(find.byKey(const ValueKey('pro-subscribe-button')), findsNothing);
      expect(find.byKey(const ValueKey('pro-active-notice')), findsOneWidget);
    });
  });
}
