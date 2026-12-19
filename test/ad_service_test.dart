import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/ad_service.dart';

void main() {
  group('AdMob 광고 단위 ID 빌드 모드 분기', () {
    test('테스트(디버그) 환경에서는 실제 ID가 아니라 Google 공식 테스트 ID를 사용한다', () {
      // flutter test는 디버그(JIT) 모드로 실행되므로 kReleaseMode는 항상 false다.
      expect(kReleaseMode, isFalse);

      expect(kAdMobBannerUnitId, kAdMobTestBannerUnitId);
      expect(kAdMobRewardedUnitId, kAdMobTestRewardedUnitId);
      expect(kAdMobInterstitialUnitId, kAdMobTestInterstitialUnitId);
      expect(kAdMobBannerUnitId, 'ca-app-pub-3940256099942544/6300978111');
      expect(kAdMobRewardedUnitId, 'ca-app-pub-3940256099942544/5224354917');
      expect(kAdMobInterstitialUnitId, 'ca-app-pub-3940256099942544/1033173712');

      // 테스트 빌드에서는 실제 AdMob 게시자 ID가 절대 쓰이지 않아야 한다.
      expect(kAdMobBannerUnitId, isNot(contains('1498809733418152')));
      expect(kAdMobRewardedUnitId, isNot(contains('1498809733418152')));
      expect(kAdMobInterstitialUnitId, isNot(contains('1498809733418152')));
    });

    test('릴리즈 빌드용 실제 광고 단위 ID가 AdMob 콘솔의 배너·보상형·전면 ID와 일치한다', () {
      expect(kAdMobReleaseBannerUnitId, 'ca-app-pub-1498809733418152/1364965125');
      expect(kAdMobReleaseRewardedUnitId, 'ca-app-pub-1498809733418152/6255852237');
      expect(kAdMobReleaseInterstitialUnitId, 'ca-app-pub-1498809733418152/3436236871');
      expect(
        kAdMobBannerUnitId,
        kReleaseMode ? kAdMobReleaseBannerUnitId : kAdMobTestBannerUnitId,
      );
      expect(
        kAdMobRewardedUnitId,
        kReleaseMode ? kAdMobReleaseRewardedUnitId : kAdMobTestRewardedUnitId,
      );
      expect(
        kAdMobInterstitialUnitId,
        kReleaseMode ? kAdMobReleaseInterstitialUnitId : kAdMobTestInterstitialUnitId,
      );
    });
  });
}
