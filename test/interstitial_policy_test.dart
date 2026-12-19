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
      expect(receiptSavesPerInterstitial, 3);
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

  group('추천 2: 영수증 저장 3회마다', () {
    test('단건 저장은 3번째 성공에서만 true이고 6번째에도 쿨타임이 지났으면 true다', () {
      final policy = InterstitialPolicy();
      final t0 = base;
      expect(policy.registerReceiptSaves(1, t0), isFalse); // 1회
      expect(policy.registerReceiptSaves(1, t0), isFalse); // 2회
      expect(policy.completedSaves, 2);
      expect(policy.registerReceiptSaves(1, t0), isTrue); // 3회 → 3의 배수
      expect(policy.completedSaves, 3);

      policy.markShown(t0);
      final t1 = t0.add(const Duration(seconds: 30));
      expect(policy.registerReceiptSaves(1, t1), isFalse); // 4회
      expect(policy.registerReceiptSaves(1, t1), isFalse); // 5회
      // 6회째지만 아직 쿨타임(3분) 전이면 노출하지 않는다.
      expect(policy.registerReceiptSaves(1, t1), isFalse);
      expect(policy.completedSaves, 6);
      // 쿨타임이 지난 뒤 7회째는 3의 배수가 아니므로 그냥 넘어간다.
      expect(policy.registerReceiptSaves(1, t0.add(const Duration(seconds: 200))), isFalse);
      // 9회째에 쿨타임도 지났으면 true.
      expect(policy.registerReceiptSaves(1, t0.add(const Duration(seconds: 200))), isFalse); // 8회
      expect(policy.registerReceiptSaves(1, t0.add(const Duration(seconds: 200))), isTrue); // 9회
    });

    test('일괄 저장으로 3의 배수를 넘어가도 한 번만 허용한다', () {
      final policy = InterstitialPolicy();
      expect(policy.registerReceiptSaves(2, base), isFalse); // 2회
      expect(policy.registerReceiptSaves(4, base), isTrue); // 6회 → 3의 배수 구간을 새로 넘음
      expect(policy.registerReceiptSaves(1, base), isFalse); // 7회
      expect(policy.registerReceiptSaves(3, base), isTrue); // 10회 → 9를 넘음
      expect(policy.registerReceiptSaves(0, base), isFalse);
      expect(policy.registerReceiptSaves(-5, base), isFalse);
    });

    test('영수증 저장과 엑셀 저장은 같은 3분 쿨타임을 공유한다', () {
      final policy = InterstitialPolicy();
      expect(policy.registerReceiptSaves(3, base), isTrue);
      policy.markShown(base);
      // 영수증 저장 직후 엑셀 저장은 3분 안이라 막힌다.
      expect(policy.registerExcelExport(base.add(const Duration(seconds: 90))), isFalse);
      expect(policy.registerExcelExport(base.add(const Duration(seconds: 180))), isTrue);
      // 반대 순서도 마찬가지다.
      policy.markShown(base);
      expect(policy.registerReceiptSaves(3, base.add(const Duration(seconds: 10))), isFalse);
    });
  });

  group('AdService 전면 광고 트리거(광고 흐름이 저장·엑셀을 막지 않는다)', () {
    test('광고가 하나도 노출되지 않아도(오프라인·미설정) 저장·엑셀 트리거는 조용히 통과한다', () async {
      AdService.resetInterstitialForTest();
      AdService.showInterstitialOverride = () async => false;
      // 실제 노출이 없으면 쿨타임이 소모되지 않아 계속 시도하지만, 예외 없이 끝나야 한다.
      for (var i = 0; i < 5; i++) {
        await AdService.instance.onReceiptSaved();
      }
      await AdService.instance.onExcelExported();
      expect(AdService.interstitialPolicy.completedSaves, 5);
    });

    test('영수증 저장 3회째에 한 번 노출되고, 쿨타임 안에는 다시 노출하지 않는다', () async {
      AdService.resetInterstitialForTest();
      var shown = 0;
      AdService.showInterstitialOverride = () async {
        shown++;
        return true;
      };

      await AdService.instance.onReceiptSaved();
      await AdService.instance.onReceiptSaved();
      expect(shown, 0);
      await AdService.instance.onReceiptSaved();
      expect(shown, 1);

      // 쿨타임 안의 엑셀 저장·6회째 저장은 노출하지 않는다.
      await AdService.instance.onExcelExported();
      await AdService.instance.onReceiptSaved();
      await AdService.instance.onReceiptSaved();
      await AdService.instance.onReceiptSaved();
      expect(shown, 1);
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
