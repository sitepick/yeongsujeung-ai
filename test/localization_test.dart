import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/app_strings.dart';
import 'package:receipt_ai/error_messages.dart';
import 'package:receipt_ai/expense_format.dart';
import 'package:receipt_ai/receipt_batch.dart';
import 'package:receipt_ai/receipt_ai_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  tearDown(() {
    AppLanguageController.instance.resetForTest();
  });

  group('첫 실행 언어 판정', () {
    test('기기 언어 ko/en/ja를 각각 한국어/English/日本語로 고르고 그 외는 English', () {
      expect(AppLanguage.fromDeviceLanguageCode('ko'), AppLanguage.ko);
      expect(AppLanguage.fromDeviceLanguageCode('en'), AppLanguage.en);
      expect(AppLanguage.fromDeviceLanguageCode('ja'), AppLanguage.ja);
      expect(AppLanguage.fromDeviceLanguageCode('ko-KR'), AppLanguage.ko);
      expect(AppLanguage.fromDeviceLanguageCode('EN'), AppLanguage.en);
      expect(AppLanguage.fromDeviceLanguageCode('fr'), AppLanguage.en);
      expect(AppLanguage.fromDeviceLanguageCode('zh'), AppLanguage.en);
      expect(AppLanguage.fromDeviceLanguageCode('de'), AppLanguage.en);
      expect(AppLanguage.fromDeviceLanguageCode(''), AppLanguage.en);
      expect(AppLanguage.fromDeviceLanguageCode(null), AppLanguage.en);
    });

    test('저장된 언어 설정이 있으면 기기 언어보다 우선한다', () {
      expect(
        resolveInitialLanguage(savedLanguage: AppLanguage.ja, deviceLocale: const Locale('ko')),
        AppLanguage.ja,
      );
      expect(
        resolveInitialLanguage(savedLanguage: null, deviceLocale: const Locale('ja')),
        AppLanguage.ja,
      );
      expect(
        resolveInitialLanguage(savedLanguage: null, deviceLocale: const Locale('fr')),
        AppLanguage.en,
      );
    });

    test('지원 Locale은 한국어·English·日本語 3개뿐이다', () {
      expect(AppLanguage.supportedLocales, const [
        Locale('ko', 'KR'),
        Locale('en', 'US'),
        Locale('ja', 'JP'),
      ]);
      expect(AppLanguage.values.map((language) => language.nativeLabel).toList(), [
        '한국어',
        'English',
        '日本語',
      ]);
      expect(AppStrings.english['languageSettingTitle'], '언어 / Language');
    });
  });

  group('AppLanguageController 저장·불러오기', () {
    test('저장된 값이 없으면 기기 언어로 정하고(기타 언어 English), setUp에서 저장한다', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final controller = AppLanguageController.instance;
      controller.resetForTest();

      await controller.load(deviceLocale: const Locale('fr', 'FR'), prefs: prefs, force: true);
      expect(controller.value, AppLanguage.en);

      await controller.setLanguage(AppLanguage.ja, prefs: prefs);
      expect(controller.value, AppLanguage.ja);
      expect(prefs.getString(appLanguagePrefsKey), 'ja');

      // 다음 실행: 저장된 설정을 그대로 쓴다.
      controller.resetForTest();
      await controller.load(deviceLocale: const Locale('ko'), prefs: prefs);
      expect(controller.value, AppLanguage.ja);
    });

    test('저장된 값이 손상됐으면 기기 언어로 다시 판정한다', () async {
      SharedPreferences.setMockInitialValues({appLanguagePrefsKey: 'xx-unknown'});
      final prefs = await SharedPreferences.getInstance();
      final controller = AppLanguageController.instance;
      controller.resetForTest();
      await controller.load(deviceLocale: const Locale('ko'), prefs: prefs, force: true);
      expect(controller.value, AppLanguage.ko);
    });
  });

  group('중앙 사전 ko/en/ja', () {
    test('세 언어 사전의 키 집합이 모두 같고 빈 문구가 없다', () {
      expect(AppStrings.tablesHaveSameKeys, isTrue);
      for (final language in AppLanguage.values) {
        final table = AppStrings.tableFor(language);
        expect(table.keys.toSet(), AppStrings.tableFor(AppLanguage.ko).keys.toSet());
        for (final entry in table.entries) {
          expect(entry.value.trim(), isNotEmpty, reason: '${language.code}:${entry.key}');
        }
      }
    });

    test('3개 언어 핵심 UI 문구가 서로 다르게 번역돼 있다', () {
      expect(AppStrings.korean['appTitle'], '영수증 지갑');
      expect(AppStrings.english['appTitle'], 'Receipt Wallet');
      expect(AppStrings.japanese['appTitle'], 'レシート財布');

      expect(AppStrings.korean['fieldItem'], '품목');
      expect(AppStrings.english['fieldItem'], 'Item');
      expect(AppStrings.japanese['fieldItem'], '品目');

      expect(AppStrings.korean['fieldItemEntry'], '품목 (직접 입력)');
      expect(AppStrings.english['fieldItemEntry'], 'Item (enter manually)');
      expect(AppStrings.japanese['fieldItemEntry'], '品目（手動入力）');

      expect(AppStrings.korean['itemEtcSuffix'], ' 등');
      expect(AppStrings.english['itemEtcSuffix'], ' etc.');
      expect(AppStrings.japanese['itemEtcSuffix'], ' など');

      expect(AppStrings.korean.yearLabel(2026), '2026년');
      expect(AppStrings.english.yearLabel(2026), '2026');
      expect(AppStrings.japanese.yearLabel(2026), '2026年');

      expect(AppStrings.korean.statsTotalHeading(2026, 0), '2026년 전체 총지출');
      expect(AppStrings.english.statsTotalHeading(2026, 3), 'Total expenses · 2026 · Month 3');
      expect(AppStrings.japanese.statsTotalHeading(2026, 3), '2026年 3月の合計支出');
    });

    test('문구 치환은 {name} 자리표시자를 바꾼다', () {
      expect(AppStrings.korean.tr('batchSelected', {'n': 3}), '총 3장 선택됨');
      expect(AppStrings.english.tr('batchSelected', {'n': 3}), '3 photos selected');
      expect(AppStrings.japanese.tr('batchSelected', {'n': 3}), '3枚選択済み');
    });
  });

  group('에러·검증 메시지 3개 언어', () {
    test('인증 오류를 언어별로 안내한다', () {
      expect(localizeAuthError('Invalid login credentials', language: AppLanguage.en),
          'Incorrect email or password.');
      expect(localizeAuthError('Invalid login credentials', language: AppLanguage.ja),
          'メールアドレスまたはパスワードが正しくありません。');
      expect(localizeAuthError('Something odd', language: AppLanguage.en),
          'Something went wrong while signing in. Please try again shortly.');
      expect(localizeAuthError('Something odd', language: AppLanguage.ja),
          'ログイン処理中にエラーが発生しました。しばらくしてからもう一度お試しください。');
    });

    test('일반 오류를 언어별로 안내한다', () {
      expect(localizeGeneralError('SocketException', language: AppLanguage.en),
          'Check your network connection.');
      expect(localizeGeneralError('JWT expired', language: AppLanguage.ja),
          'ログインの有効期限が切れました。もう一度ログインしてください。');
      expect(localizeGeneralError('weird', fallback: 'Oops', language: AppLanguage.en), 'Oops');
    });

    test('입력 검사와 AI 서비스 오류 문구를 언어별로 돌려준다', () {
      expect(validateExpenseFields(usedOn: 'bad', amount: 100, language: AppLanguage.en),
          'Enter a valid date. (e.g. 2026-12-18)');
      expect(validateExpenseFields(usedOn: '2026-12-18', amount: 0, language: AppLanguage.ja),
          '金額を確認してください。');

      expect(
        ReceiptAiService.messageFromFunctionException(
          const FunctionException(status: 404, details: 'Function not found'),
          language: AppLanguage.en,
        ),
        'AI detailed scan is not ready yet. Please try again shortly.',
      );
      expect(
        ReceiptAiService.messageFromFunctionException(
          const FunctionException(status: 429, details: {'code': 'too_many_requests'}),
          language: AppLanguage.ja,
        ),
        'AI読み取りリクエストが多すぎます。しばらくしてからもう一度お試しください。',
      );
    });

    test('배지·품목 등 상태 문구를 언어별로 돌려준다', () {
      expect(BatchReceiptStatus.pending.label(AppLanguage.ko), '대기');
      expect(BatchReceiptStatus.pending.label(AppLanguage.en), 'Waiting');
      expect(BatchReceiptStatus.scanning.label(AppLanguage.ja), '読み取り中');
      expect(BatchReceiptStatus.success.label(AppLanguage.en), 'Done');
      expect(categoryLabel('housing', AppLanguage.en), 'Housing & Utilities');
      expect(categoryLabel('supplies', AppLanguage.ja), '業務・消耗品');
    });
  });

  group('저장 문구 통일·용돈 라벨', () {
    test('저장 버튼·일괄 저장은 클라우드 단어 없이 저장/Save/保存으로 통일된다', () {
      expect(AppStrings.korean['saveToCloud'], '저장');
      expect(AppStrings.english['saveToCloud'], 'Save');
      expect(AppStrings.japanese['saveToCloud'], '保存');
      expect(AppStrings.korean.tr('batchSaveAll', {'n': 3}), '3건 저장');
      expect(AppStrings.english.tr('batchSaveAll', {'n': 3}), 'Save 3');
      expect(AppStrings.japanese.tr('batchSaveAll', {'n': 3}), '3件を保存');
      for (final language in AppLanguage.values) {
        final table = AppStrings.tableFor(language);
        for (final key in ['saveToCloud', 'batchSaveAll', 'cloudSaveTitle']) {
          final value = table[key]!;
          expect(value, isNot(contains('클라우드')), reason: '${language.code}:$key=$value');
          expect(value.toLowerCase(), isNot(contains('cloud')), reason: '${language.code}:$key=$value');
          expect(value, isNot(contains('クラウド')), reason: '${language.code}:$key=$value');
        }
      }
    });

    test('lib 소스에 클라우드 저장 버튼·다이얼로그 문구가 남아 있지 않다', () {
      final offenders = <String>[];
      const banned = [
        '클라우드 저장',
        '클라우드에 저장',
        'Cloud storage',
        'save to cloud',
        'クラウドに保存',
        'クラウド保存',
      ];
      for (final entity in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!entity.path.endsWith('.dart')) continue;
        final text = entity.readAsStringSync();
        for (final phrase in banned) {
          if (text.contains(phrase)) offenders.add('${entity.path}: $phrase');
        }
      }
      expect(offenders, isEmpty);
    });

    test('용돈 체크박스·용돈 제외 배지 라벨이 3개 언어로 있다', () {
      expect(AppStrings.korean['allowanceCheckboxLabel'], '용돈');
      expect(AppStrings.english['allowanceCheckboxLabel'], 'Allowance');
      expect(AppStrings.japanese['allowanceCheckboxLabel'], 'おこづかい');
      expect(AppStrings.korean['allowanceExcludedBadge'], '용돈 제외');
      expect(AppStrings.english['allowanceExcludedBadge'], 'Not allowance');
      expect(AppStrings.japanese['allowanceExcludedBadge'], 'おこづかい対象外');
    });

    test('월별 용돈·기간 직접 지정 라벨과 검증 문구가 3개 언어로 있다', () {
      expect(AppStrings.korean['allowanceModeMonthly'], '월별 설정');
      expect(AppStrings.english['allowanceModeMonthly'], 'Monthly');
      expect(AppStrings.japanese['allowanceModeMonthly'], '月別設定');
      expect(AppStrings.korean['allowanceModeCustomPeriod'], '기간 직접 지정');
      expect(AppStrings.english['allowanceModeCustomPeriod'], 'Custom period');
      expect(AppStrings.japanese['allowanceModeCustomPeriod'], '期間を指定');
      expect(AppStrings.korean['startDateLabel'], '시작일');
      expect(AppStrings.english['startDateLabel'], 'Start date');
      expect(AppStrings.japanese['startDateLabel'], '開始日');
      expect(AppStrings.korean['endDateLabel'], '종료일');
      expect(AppStrings.english['endDateLabel'], 'End date');
      expect(AppStrings.japanese['endDateLabel'], '終了日');
      expect(AppStrings.korean['customPeriodAllowanceLabel'], '이 기간 용돈');
      expect(AppStrings.english['customPeriodAllowanceLabel'], 'Allowance for this period');
      expect(AppStrings.japanese['customPeriodAllowanceLabel'], 'この期間のおこづかい');
      expect(AppStrings.korean['resetToDefaultAllowance'], '기본값으로 복귀');
      expect(AppStrings.english['resetToDefaultAllowance'], 'Reset to default');
      expect(AppStrings.japanese['resetToDefaultAllowance'], '基本値に戻す');
      expect(AppStrings.korean['customPeriodEndBeforeStart'], '종료일은 시작일 이후여야 합니다.');
      expect(AppStrings.english['customPeriodEndBeforeStart'], 'End date must be on or after the start date.');
      expect(AppStrings.japanese['customPeriodEndBeforeStart'], '終了日は開始日以降にしてください。');
      for (final key in [
        'allowanceSettingsTitle',
        'allowanceModeMonthly',
        'allowanceModeCustomPeriod',
        'startDateLabel',
        'endDateLabel',
        'selectDateHint',
        'customPeriodAllowanceLabel',
        'customPeriodAllowanceHint',
        'customPeriodEndBeforeStart',
        'customPeriodIncomplete',
        'resetToDefaultAllowance',
        'defaultAllowanceLabel',
        'monthlyModeDescription',
        'customPeriodModeDescription',
        'allowanceUsedSummaryPeriod',
      ]) {
        for (final language in AppLanguage.values) {
          expect(AppStrings.tableFor(language)[key]?.trim(), isNotEmpty, reason: '${language.code}:$key');
        }
      }
    });
  });
}
