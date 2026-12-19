import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/ad_service.dart';
import 'package:receipt_ai/interstitial_policy.dart';

void main() {
  final base = DateTime(2026, 12, 19, 12, 0, 0);

  tearDown(() {
    AdService.resetInterstitialForTest();
  });

  group('전면 광고 쿨타임(최소 3분)', () {
    test('쿨타임 상수는 180초(3분)다', () {
      expect(interstitialCooldown, const Duration(seconds: 180));
    });

    test('한 번도 보여 주지 않았으면 바로 노출할 수 있다', () {
      final policy = InterstitialPolicy();
      expect(policy.canShow(base), isTrue);
      expect(policy.lastShownAt, isNull);
    });

    test('노출 후 179초까지는 막고 180초가 지나면 다시 허용한다', () {
      final policy = InterstitialPolicy();
      policy.markShown(base);
      expect(policy.canShow(base.add(const Duration(seconds: 179))), isFalse);
      expect(policy.canShow(base.add(const Duration(seconds: 180))), isTrue);
      expect(policy.canShow(base.add(const Duration(minutes: 10))), isTrue);
    });

    test('주입한 시계로도 같은 판단을 한다', () {
      var now = base;
      final policy = InterstitialPolicy(clock: () => now);
      expect(policy.canShow(), isTrue);
      policy.markShown();
      now = base.add(const Duration(seconds: 100));
      expect(policy.canShow(), isFalse);
      now = base.add(const Duration(seconds: 181));
      expect(policy.canShow(), isTrue);
    });
  });

  group('추천 1: 엑셀 저장 완료 직후', () {
    test('쿨타임이 지났으면 엑셀 저장 직후 노출을 허용한다', () {
      final policy = InterstitialPolicy();
      expect(policy.registerExcelExport(base), isTrue);
      policy.markShown(base);
      // 3분 안의 엑셀 저장은 막는다.
      expect(policy.registerExcelExport(base.add(const Duration(seconds: 60))), isFalse);
      // 3분이 지난 엑셀 저장은 다시 허용한다.
      expect(policy.registerExcelExport(base.add(const Duration(seconds: 180))), isTrue);
    });
  });

  group('AdService 전면 광고 트리거(광고 흐름이 엑셀 저장을 막지 않는다)', () {
    test('광고가 하나도 노출되지 않아도(오프라인·미설정) 엑셀 트리거는 조용히 통과한다', () async {
      AdService.resetInterstitialForTest();
      AdService.showInterstitialOverride = () async => false;
      await AdService.instance.onExcelExported();
      expect(AdService.interstitialPolicy.lastShownAt, isNull);
    });

    test('엑셀 저장 완료 트리거는 쿨타임이 지났으면 1회 노출한다', () async {
      AdService.resetInterstitialForTest();
      var shown = 0;
      AdService.showInterstitialOverride = () async {
        shown++;
        return true;
      };
      await AdService.instance.onExcelExported();
      expect(shown, 1);
      await AdService.instance.onExcelExported();
      expect(shown, 1);
    });
  });
}
