/// 앱에서 지원하는 3개 언어(한국어·English·日本語)와 중앙 문구 사전.
///
/// - [AppLanguage]: 언어 코드, 표시 이름, Flutter [Locale].
/// - [AppLanguageController]: 첫 실행 기기 언어 자동 판정 + `shared_preferences` 저장.
/// - [AppStrings]: 언어별 문구 사전(ko/en/ja)과 `{name}` 자리표시자 치환.
/// - [AppLanguageScope]: 위젯 트리에 현재 언어를 알려 주는 InheritedNotifier.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 지원 언어 3종. 이외의 기기 언어는 English로 폴백한다.
enum AppLanguage {
  ko('ko', '한국어'),
  en('en', 'English'),
  ja('ja', '日本語');

  const AppLanguage(this.code, this.nativeLabel);

  /// 저장·판정에 쓰는 언어 코드(`ko`/`en`/`ja`).
  final String code;

  /// 언어 선택 목록에 보여 줄 이름(각 언어의 자기 이름).
  final String nativeLabel;

  /// Flutter [Locale].
  Locale get locale => switch (this) {
    AppLanguage.ko => const Locale('ko', 'KR'),
    AppLanguage.en => const Locale('en', 'US'),
    AppLanguage.ja => const Locale('ja', 'JP'),
  };

  /// 지원 목록에 넘기는 Locale 목록.
  static List<Locale> get supportedLocales =>
      [for (final language in AppLanguage.values) language.locale];

  /// 저장된 코드나 기기 언어 코드를 지원 언어로 바꾼다. 지원하지 않으면 null.
  static AppLanguage? tryParse(String? code) {
    final normalized = (code ?? '').trim().toLowerCase();
    for (final language in AppLanguage.values) {
      if (language.code == normalized) return language;
    }
    return null;
  }

  /// 기기 언어 코드 판정: `ko`→한국어, `en`→English, `ja`→日本語, 그 외 모두 English.
  /// `ko-KR`, `ja_JP`처럼 지역 코드가 붙어 있으면 앞의 언어 부분만 본다.
  static AppLanguage fromDeviceLanguageCode(String? languageCode) {
    final normalized = (languageCode ?? '').trim().toLowerCase();
    final primary = normalized.split(RegExp(r'[-_]')).first;
    return switch (primary) {
      'ko' => AppLanguage.ko,
      'ja' => AppLanguage.ja,
      _ => AppLanguage.en,
    };
  }
}

/// 저장된 언어 설정 키.
const String appLanguagePrefsKey = 'app_language';

/// 첫 실행 언어를 결정한다.
/// 저장된 설정이 있으면 그것을 쓰고, 없으면 기기 언어를 판정한다(기타 언어는 English).
AppLanguage resolveInitialLanguage({
  AppLanguage? savedLanguage,
  required Locale deviceLocale,
}) {
  return savedLanguage ?? AppLanguage.fromDeviceLanguageCode(deviceLocale.languageCode);
}

/// 현재 앱 언어를 들고 있으며 바뀐 값을 앱 전체에 알린다.
class AppLanguageController extends ValueNotifier<AppLanguage> {
  AppLanguageController._() : super(AppLanguage.ko);

  static final AppLanguageController instance = AppLanguageController._();

  bool _loaded = false;

  /// 앱 시작 시 한 번 언어 설정을 불러온다.
  ///
  /// [deviceLocale]·[prefs]는 단위 테스트에서 주입한다.
  Future<void> load({
    Locale? deviceLocale,
    SharedPreferences? prefs,
    bool force = false,
  }) async {
    if (_loaded && !force) return;
    AppLanguage? saved;
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      saved = AppLanguage.tryParse(store.getString(appLanguagePrefsKey));
    } catch (error) {
      debugPrint('언어 설정 불러오기 오류: $error');
    }
    final locale = deviceLocale ?? PlatformDispatcher.instance.locale;
    value = resolveInitialLanguage(savedLanguage: saved, deviceLocale: locale);
    _loaded = true;
  }

  /// 언어를 바꾸고 저장한다. 앱은 이 값을 듣고 즉시 다시 그려진다.
  Future<void> setLanguage(AppLanguage language, {SharedPreferences? prefs}) async {
    if (value != language) value = language;
    _loaded = true;
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      await store.setString(appLanguagePrefsKey, language.code);
    } catch (error) {
      debugPrint('언어 설정 저장 오류: $error');
    }
  }

  /// 테스트 사이에 상태를 초기화한다.
  @visibleForTesting
  void resetForTest({AppLanguage language = AppLanguage.ko, bool loaded = false}) {
    value = language;
    _loaded = loaded;
  }
}

/// 위젯 트리에 현재 언어를 전달한다. 값이 바뀌면 이 위젯을 구독한 위젯이 다시 그려진다.
class AppLanguageScope extends InheritedNotifier<ValueNotifier<AppLanguage>> {
  const AppLanguageScope({
    super.key,
    required ValueNotifier<AppLanguage> super.notifier,
    required super.child,
  });

  static AppStrings of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppLanguageScope>();
    final language = scope?.notifier?.value ?? AppLanguageController.instance.value;
    return AppStrings(language);
  }
}

/// 한국어·English·日本語 문구 사전.
class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  static const AppStrings korean = AppStrings(AppLanguage.ko);
  static const AppStrings english = AppStrings(AppLanguage.en);
  static const AppStrings japanese = AppStrings(AppLanguage.ja);

  /// 위젯 트리에서 현재 언어의 사전을 가져온다.
  static AppStrings of(BuildContext context) => AppLanguageScope.of(context);

  static const Map<String, String> _ko = {
    // 공통
    'appTitle': '영수증 지갑',
    'cancel': '취소',
    'delete': '삭제',
    'close': '닫기',
    'retry': '다시 시도',
    'saving': '저장 중...',
    'processing': '처리 중...',
    'confirm': '확인',

    // 시작·연결
    'setupNoticeBody':
        '앱의 클라우드 연결 설정이 아직 완료되지 않았습니다.\n\n앱을 최신 버전으로 다시 설치하거나 관리자에게 문의해 주세요.',
    'autoConnecting': '기기 자동 연결을 준비하는 중입니다...',
    'autoConnectFailed': '기기 자동 연결에 실패했습니다. 잠시 후 다시 시도해 주세요.',

    // 로그인
    'login': '로그인',
    'signup': '회원가입',
    'emailLabel': '이메일',
    'emailHint': '예: name@naver.com',
    'passwordLabel': '비밀번호',
    'passwordHelper': '6자 이상 입력',
    'signUpButton': '가입하기',
    'backToLogin': '로그인으로 돌아가기',
    'emailInvalid': '이메일 주소를 정확히 입력해 주세요. (예: name@naver.com)',
    'passwordTooShort': '비밀번호는 6자 이상으로 입력해 주세요.',
    'signupEmailSent': '가입 확인 메일을 보냈습니다. 메일함에서 인증 링크를 눌러 주세요.',
    'signupComplete': '회원가입이 완료되었습니다.',

    // 모드
    'modePersonal': '개인',
    'modeCompany': '회사',
    'personalModeTitle': '개인 지출 관리',
    'companyModeTitle': '회사 지출 관리',
    'modeSelectQuestion': '어떤 지출을 관리할까요?',
    'modeSelectDescription':
        '개인 지출과 회사 지출은 따로 보관됩니다. 화면 위의 모드 버튼으로 언제든지 바꿀 수 있습니다.',
    'personalModeDesc': '개인 카드·현금 지출을 기록하고 통계로 확인합니다.',
    'companyModeDesc': '회사 지출을 사용 장소·비고와 함께 기록하고 통계로 확인합니다.',
    'switchedToMode': '{mode} 모드로 전환했습니다.',
    'switchModeTooltip': '다른 모드로 전환',
    'modeButtonLabel': '{mode} 모드',
    'modeSelectScreen': '모드 선택 화면',
    'logout': '로그아웃',
    'logoutFailed': '로그아웃에 실패했습니다. 잠시 후 다시 시도해 주세요.',
    'logoutConfirmTitle': '로그아웃할까요?',
    'logoutConfirmMessage':
        '로그아웃하면 기기의 고정 지출·용돈 설정은 그대로 남고, 클라우드 영수증 내역은 다시 로그인하면 불러올 수 있어요.',
    'navHome': '홈',
    'navExpenses': '내역',
    'navEntry': '등록',
    'navStats': '통계',
    'navSettings': '설정',
    'dashboardThisMonthExpense': '이번 달 {mode} 지출',
    'dashboardThisMonthCount': '이번 달 건수',
    'countUnit': '{n}건',
    'dashboardRecent': '최근 지출',
    'dashboardEmpty': '아직 저장된 지출이 없습니다.',
    'loadExpensesFailed': '지출 내역을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.',

    // 등록·판독
    'scanKindFast': '빠른 판독',
    'scanKindAi': 'AI 정밀 판독',
    'photoSheetTitle': '영수증 사진 가져오기',
    'takePhoto': '영수증 촬영',
    'loadPhotos': '사진 불러오기',
    'loadPhotosSubtitle': '한 번에 1~5장까지 선택할 수 있습니다',
    'photoLoadFailed': '사진을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'cameraOpenFailed': '카메라를 열지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'photoDisplayFailed': '사진을 표시하지 못했습니다.',
    'fullScreenHint': '전체 보기',
    'receiptPhotoTitle': '영수증 사진',
    'editDeleteTooltip': '눌러서 수정·삭제',
    'entryTitle': '{mode} 지출 등록',
    'batchHint': '사진 불러오기는 한 번에 1~5장까지 고를 수 있습니다. 2장 이상이면 일괄 등록으로 바뀝니다.',
    'aiScanCompleteCheck': 'AI 정밀 판독 완료 · 저장 전 내용을 확인하고 수정하세요.',
    'fastScanCompleteCheck': '빠른 판독 완료 · 저장 전 내용을 확인하고 수정하세요.',
    'fieldUsedOnEntry': '사용 월 / 일 (AI 판독 · 수정 가능)',
    'fieldAmountEntry': '금액 (AI 판독 · 수정 가능)',
    'fieldMerchantEntry': '영수증 상호명 (AI 판독)',
    'fieldCategoryEntry': '지출 종류 (AI 판독 · 수정 가능)',
    'fieldItemEntry': '품목 (직접 입력)',
    'fieldPlaceEntry': '사용 장소 (직접 입력)',
    'fieldMemoEntry': '비고 (직접 입력)',
    'fieldUsedOn': '사용 월 / 일',
    'fieldAmount': '금액',
    'fieldMerchant': '영수증 상호명',
    'fieldCategory': '지출 종류',
    'fieldItem': '품목',
    'fieldPlace': '사용 장소',
    'fieldMemo': '비고',
    'hintDate': '예: 2026-12-18',
    'hintItem': '선택 입력 · 예: 점심 식사, 건전지',
    'hintPlace': '선택 입력 · 예: OO공장 전기실 / OO거래처',
    'hintMemo': '선택 입력',
    'saveToCloud': '저장',
    'categoryFootnote':
        '지출 종류는 영수증 문구를 바탕으로 한 1차 판독입니다. 최종 분류는 저장 전에 직접 확인할 수 있습니다.',
    'batchTitle': '{mode} 지출 일괄 등록',
    'batchSelected': '총 {n}장 선택됨',
    'addPhotos': '사진 추가',
    'scanProgress': '{kind} 중... ({i} / {total})',
    'batchSaveAll': '{n}건 저장',
    'batchFootnote':
        '빠른 판독은 무료이고, AI 정밀 판독은 짧은 광고를 끝까지 본 뒤 선택한 사진 전체(최대 5장)를 정밀 판독합니다.',
    'photoNumber': '{n}번 사진',
    'removePhotoTooltip': '이 사진 빼기',
    'statusPending': '대기',
    'statusScanning': '판독 중',
    'statusSuccess': '성공',
    'statusFailure': '실패',
    'fastScanButton': '빠른 판독',
    'aiScanButton': 'AI 정밀 판독',
    'fastScanSubtitle': '무료 기본 스캐너',
    'aiScanSubtitle': '광고 보고 최대 5장 판독',
    'aiScanSubtitlePro': '광고 없이 바로 판독',
    'aiDialogTitle': 'AI 정밀 판독',
    'aiDialogMessageOne': '짧은 광고를 끝까지 보면 선택한 1장을 AI가 정밀 판독합니다.',
    'aiDialogMessageMany': '짧은 광고를 끝까지 보면 선택한 {n}장(최대 {max}장)을 AI가 정밀 판독합니다.',
    'watchAdAndScan': '광고 보고 판독하기',
    'adNotCompleted': '광고를 끝까지 시청해야 AI 정밀 판독이 진행됩니다.',
    'adUnavailable':
        '광고를 불러오지 못해 지금 AI 정밀 판독을 할 수 없습니다. 잠시 후 다시 시도하거나 무료 빠른 판독을 이용해 주세요.',
    'pickPhotoFirst': '먼저 영수증 사진을 촬영하거나 불러와 주세요.',
    'aiFilled': 'AI 정밀 판독 결과를 채웠습니다. 저장 전에 내용을 확인해 주세요.',
    'aiFailed': 'AI 정밀 판독에 실패했습니다. 잠시 후 다시 시도해 주세요.',
    'noTextFound': '영수증에서 글자를 찾지 못했습니다. 내용을 직접 입력해 주세요.',
    'ocrFailed': '영수증 글자를 읽지 못했습니다. 사진을 다시 찍거나 직접 입력해 주세요.',
    'batchNoText': '글자를 찾지 못했습니다. 내용을 직접 입력해 주세요.',
    'batchOcrFailed': '글자를 읽지 못했습니다. 내용을 직접 입력해 주세요.',
    'batchFastSummary': '{ok}장 판독 완료 · {failed}장 실패. 실패한 사진은 직접 입력해 저장할 수 있습니다.',
    'batchAiComplete': 'AI 정밀 판독 완료 · {n}장을 판독했습니다.',
    'batchAiMixed': 'AI 정밀 판독 {ok}장 성공 · {failed}장 실패(실패한 사진은 다시 시도할 수 있습니다).',
    'batchMaxPhotos': '사진은 한 번에 최대 5장까지입니다. 먼저 사진을 하나 지워 주세요.',
    'userNotConnected': '기기 자동 연결이 되어 있지 않아 저장할 수 없습니다. 잠시 후 다시 시도해 주세요.',
    'savedReceipt': '영수증과 지출 정보가 저장되었습니다.',
    'savedOutOfMonthSuffix':
        " 저장한 날짜가 이번 달이 아니므로 내역 탭 → '전체' 또는 해당 월에서 확인할 수 있습니다.",
    'batchSaved': '{n}건의 지출 내역을 저장했습니다.',
    'batchSavedOutOfMonthSuffix':
        " 저장한 날짜가 이번 달이 아닌 내역은 내역 탭 → '전체' 또는 해당 월에서 확인할 수 있습니다.",
    'saveFailed': '저장에 실패했습니다. 잠시 후 다시 시도해 주세요.',
    'batchPartialSaved':
        '{saved}건을 저장했습니다. {failed} 사진은 저장하지 못했습니다. 내용을 확인하고 다시 저장해 주세요.',
    'photoNumberReason': '{n}번 사진: {reason}',
    'photoNumberShort': '{n}번',

    // 내역
    'periodThisMonth': '이번 달',
    'periodLastMonth': '지난달',
    'periodAll': '전체',
    'periodCustom': '직접 선택',
    'listSummary': '{mode} · 조회 기간: {range}',
    'refresh': '새로고침',
    'sortNewest': '정렬: 최신순',
    'sortOldest': '정렬: 오래된순',
    'excelSave': '엑셀 저장',
    'noExpensesToExport': '선택한 기간에 내보낼 지출 내역이 없습니다.',
    'exportFileNameAll': '지출내역_전체.xlsx',
    'exportFileNameRange': '지출내역_{start}_{end}.xlsx',
    'exportShareText': '지출 내역 엑셀 파일',
    'exportShareTitle': '지출 내역 공유',
    'exportSuccess': '엑셀 파일을 만들었습니다. 공유 화면에서 저장하거나 보낼 수 있습니다.',
    'exportFailed': '엑셀 파일을 만들지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'noExpensesInPeriod': '선택한 기간에 지출 내역이 없습니다.',
    'placeLine': '\n사용 장소: {place}',
    'totalSummary': '합계: ₩{amount} · {n}건',
    'datePickerStartHelp': '조회 시작일 선택',
    'datePickerEndHelp': '조회 종료일 선택',
    'datePickerNext': '다음',

    // 상세
    'detailTitle': '지출 상세',
    'noReceiptPhoto': '연결된 영수증 사진이 없습니다.',
    'receiptPhotoLoadFailed': '영수증 사진을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'receiptPhotoLoadFailedShort': '영수증 사진을 불러오지 못했습니다.',
    'receiptPhotoLoading': '영수증 사진을 불러오는 중입니다...',
    'editSaved': '지출 내역을 수정했습니다.',
    'editFailed': '지출 내역을 수정하지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'deleteDialogTitle': '지출 내역 삭제',
    'deleteDialogContent': '이 지출 내역과 영수증을 삭제할까요?',
    'deleteReceiptCleanupFailed': '지출 내역을 삭제했습니다. 연결된 영수증 기록은 정리하지 못했습니다.',
    'deletedExpense': '지출 내역과 영수증을 삭제했습니다.',
    'deleteFailed': '지출 내역을 삭제하지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'saveEdit': '수정 저장',

    // 통계
    'statsTitle': '지출 통계',
    'statsOnlyMode': '{mode} 지출만 집계됩니다.',
    'statsYear': '연도',
    'statsMonth': '월',
    'statsAll': '전체',
    'statsYearOption': '{y}년',
    'statsMonthOption': '{m}월',
    'statsTotalHeading': '{period} 총지출',
    'statsModeExpense': '{mode} 지출',
    'statsCountTitle': '내역 건수',
    'statsByCategory': '지출 종류별',
    'statsLoadFailed': '지출 통계를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.',

    // 설정
    'settingsTitle': '설정',
    'languageSettingTitle': '언어 / Language',
    'cloudBackupTitle': '클라우드 백업 (계정 연결)',
    'anonymousStatus':
        '현재 기기 자동 연결 중 (선택 사항: 이메일을 연결하면 폰을 바꿔도 복원할 수 있습니다)',
    'pendingEmail': '연결 확인 중인 이메일: {email}',
    'emailConfirmHint': '메일함에서 인증 링크를 누르면 영수증 지갑 앱으로 돌아와 인증이 완료됩니다.',
    'linkEmail': '이메일 연결하기',
    'linkEmailTitle': '이메일 연결하기',
    'linkEmailDescription':
        '지금 사용하는 기기 내역을 이메일 계정에 연결합니다. 이메일과 비밀번호(6자 이상)를 입력해 주세요.',
    'linkAction': '연결하기',
    'linkEmailSent': '이메일 연결 요청을 보냈습니다. 메일함에서 인증 링크를 눌러 주세요.',
    'linkEmailDone': '이메일 연결이 완료되었습니다. 이제 다른 기기에서도 로그인해 내역을 불러올 수 있습니다.',
    'linkEmailFailed': '이메일을 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'loadExisting': '기존 계정 불러오기',
    'loadExistingDesc':
        '이전에 사용하던 이메일 계정으로 로그인하면 그 계정에 저장된 내역을 불러옵니다.',
    'loadAction': '불러오기',
    'loadExistingDone': '기존 계정으로 연결되었습니다. 저장된 내역을 불러옵니다.',
    'loadExistingFailed': '기존 계정을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'emailConnected': '이메일 연결됨',
    'noEmailInfo': '이메일 정보 없음',
    'emailStatusVerified': '인증 완료',
    'emailStatusPending': '인증 대기 중',
    'emailVerifiedDone': '이메일 인증이 완료되었어요!',
    'cloudSaveTitle': '내 계정에 저장',
    'cloudSaveSubtitle': '내 계정에만 저장되고 로그인하면 어느 기기에서든 불러옵니다',
    'protectionTitle': '계정 데이터 보호',
    'protectionSubtitle': '계정마다 따로 보관되어 다른 사람은 내 데이터를 볼 수 없습니다',
    'appVersionTitle': '앱 버전',
    'appVersionSubtitle': '개발용 0.1.0',

    // 오류 안내
    'defaultAuthError': '로그인 처리 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.',
    'defaultGeneralError': '요청을 처리하는 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.',
    'errAuthAnonymousDisabled': '기기 자동 연결 기능이 서버에서 꺼져 있습니다. 관리자에게 문의해 주세요.',
    'errAuthInvalidCredentials': '이메일 또는 비밀번호가 올바르지 않습니다.',
    'errAuthInvalidEmail': '올바른 이메일 형식이 아닙니다. (@도메인까지 입력해 주세요)',
    'errAuthEmailNotConfirmed': '이메일 인증이 아직 완료되지 않았습니다. 메일함을 확인해 주세요.',
    'errAuthAlreadyRegistered': '이미 가입된 이메일입니다. 로그인해 주세요.',
    'errAuthPasswordShort': '비밀번호는 6자 이상으로 입력해 주세요.',
    'errAuthRateLimit': '요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.',
    'errNetwork': '네트워크 연결을 확인해 주세요.',
    'errCameraPermission': '카메라 권한이 없습니다. 기기 설정에서 카메라 권한을 허용해 주세요.',
    'errPhotoPermission': '사진 접근 권한이 없습니다. 기기 설정에서 사진 접근 권한을 허용해 주세요.',
    'errNoCamera': '이 기기에서 사용할 수 있는 카메라를 찾지 못했습니다.',
    'errSessionExpired': '로그인이 만료되었습니다. 다시 로그인해 주세요.',
    'errNoPermission': '이 데이터에 접근할 권한이 없습니다.',
    'errDuplicate': '이미 저장된 데이터입니다.',
    'errServerConfig': '서버 저장소 설정을 확인해 주세요. 관리자에게 문의해 주세요.',
    'errInvalidDate': '날짜 형식이 올바르지 않습니다. (예: 2026-12-18)',

    // 입력 검사·저장
    'validateDate': '사용 날짜를 정확히 입력해 주세요. (예: 2026-12-18)',
    'validateAmount': '금액을 확인해 주세요.',
    'batchLimitNotice': '한 번에 최대 5장까지 처리합니다. 앞 5장만 불러왔습니다.',
    'saveEmptyPhoto':
        '영수증 사진 파일이 비어 있어 업로드하지 않았습니다. 사진을 다시 찍거나 다시 불러와 주세요.',

    // AI 서비스
    'aiEmptyPhoto': '영수증 사진이 비어 있습니다. 사진을 다시 찍어 주세요.',
    'aiConnectionFailed': 'AI 정밀 판독 서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'aiResultParseFailed': 'AI 판독 결과를 읽지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'aiNotReady': 'AI 정밀 판독 기능이 아직 준비되지 않았습니다. 잠시 후 다시 시도해 주세요.',
    'aiPermissionFailed': 'AI 정밀 판독 권한을 확인하지 못했습니다. 앱을 다시 실행한 뒤 시도해 주세요.',
    'aiTooMany': 'AI 판독 요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.',

    // AI 서버 오류 코드(Edge Function error.code)
    'serverError_method_not_allowed': '허용되지 않는 요청 방식입니다.',
    'serverError_server_not_configured': 'AI 판독 서버 설정이 완료되지 않았습니다. 관리자에게 문의해 주세요.',
    'serverError_invalid_request': '요청 형식이 올바르지 않습니다.',
    'serverError_invalid_body': '요청 본문을 읽지 못했습니다.',
    'serverError_missing_image': '영수증 이미지가 없습니다. 사진을 다시 찍어 주세요.',
    'serverError_image_too_large': '영수증 이미지가 너무 큽니다. 사진을 다시 찍어 주세요.',
    'serverError_unsupported_mime': '지원하지 않는 이미지 형식입니다. JPEG 또는 PNG 사진을 보내 주세요.',
    'serverError_image_unreadable': '영수증 이미지를 판독할 수 없습니다. 사진을 다시 찍어 주세요.',
    'serverError_server_config_problem': 'AI 판독 서비스 설정에 문제가 있습니다. 관리자에게 문의해 주세요.',
    'serverError_too_many_requests': 'AI 판독 요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.',
    'serverError_server_busy': 'AI 판독 서버가 혼잡합니다. 잠시 후 다시 시도해 주세요.',
    'serverError_server_unreachable': 'AI 판독 서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'serverError_scan_error': 'AI 정밀 판독 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.',
    'serverError_result_unreadable': 'AI 판독 결과를 읽지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'serverError_no_text': '영수증을 판독하지 못했습니다. 사진을 밝게 다시 찍어 주세요.',
    'serverError_result_invalid': 'AI 판독 결과를 정리하지 못했습니다. 잠시 후 다시 시도해 주세요.',

    // 품목·분류·구분
    'itemEmpty': '품목 미입력',
    'itemEtcSuffix': ' 등',
    'expenseTypePersonal': '개인',
    'expenseTypeCompany': '회사',
    'category_food': '식비',
    'category_snack': '간식·카페',
    'category_transport': '교통',
    'category_living': '생활용품',
    'category_health': '건강·의약',
    'category_housing': '주거·공과금',
    'category_supplies': '업무·소모품',
    'category_other': '기타',
    'category_unknown': '미분류',

    // 엑셀
    'exportSheetName': '지출내역',
    'exportHeaderDate': '사용일',
    'exportHeaderType': '지출 구분(개인/회사)',
    'exportHeaderCategory': '지출 종류',
    'exportHeaderMerchant': '상호명',
    'exportHeaderItem': '품목',
    'exportHeaderPlace': '사용 장소',
    'exportHeaderMemo': '비고',
    'exportHeaderAmount': '금액(원)',
    'exportTotal': '합계',
    'exportTotalCount': '총 {n}건',
    'exportBuildFailed': '엑셀 파일을 만들지 못했습니다.',

    // 홈 대시보드 (파스텔 캔디 B안)
    'homeTakePhotoButton': '영수증 촬영하기',
    'homeStatReceipts': '영수증 건수',
    'homeStatDailyAvg': '일평균',
    'homeStatTopCategory': '최다 지출 분야',

    // 개인 모드 전용: 고정 지출 & 월 용돈
    'saveAction': '저장',
    'editAction': '수정',
    'budgetEntryTitle': '고정 지출 & 월 용돈',
    'budgetEntrySubtitle': '고정 지출과 월 용돈을 관리합니다 (개인 모드 전용)',
    'budgetPageTitle': '고정 지출 & 월 용돈',
    'remainingAllowanceLabel': '남은 용돈',
    'budgetHeroManageLabel': '고정 지출 · 월 용돈 관리',
    'allowanceCheckboxLabel': '용돈',
    'allowanceExcludedBadge': '용돈 제외',
    'allowanceInputLabel': '월 용돈',
    'allowanceHint': '예: 300,000',
    'allowanceNotSetHint': "월 용돈을 설정하면 '용돈' 체크된 이번 달 지출이 자동으로 차감됩니다.",
    'allowanceUsedSummary': '사용률 {percent}% · 이번 달 용돈 지출 ₩{spent}',
    'allowanceOverAmount': '초과 금액 ₩{amount}',
    'monthlyIncomeLabel': '월 수입 (선택)',
    'monthlyIncomeHint': '예: 3,000,000',
    'monthlyBalanceLabel': '남는 여유 금액',
    'fixedExpenseTotalLabel': '고정 지출 총액',
    'fixedExpenseTitle': '고정 지출',
    'fixedExpenseAdd': '항목 추가',
    'fixedExpenseEmpty': "아직 등록된 고정 지출이 없습니다. '항목 추가'로 시작해 보세요.",
    'fixedExpenseSingleMode': '단일 금액',
    'fixedExpenseSingleModeShort': '단일 금액',
    'fixedExpenseDetailCount': '세부 항목 {n}개',
    'fixedExpenseNoNote': '메모 없음',
    'fixedExpenseAddItem': '세부 항목 추가',
    'fixedExpenseAddGroupTitle': '고정 지출 추가',
    'fixedExpenseEditGroupTitle': '고정 지출 수정',
    'fixedExpenseAddItemTitle': '세부 항목 추가',
    'fixedExpenseEditItemTitle': '세부 항목 수정',
    'fixedExpenseNameLabel': '항목 이름',
    'fixedExpenseNameHint': '예: 보험료',
    'fixedExpenseAmountLabel': '금액',
    'fixedExpenseAmountHint': '예: 50,000',
    'fixedExpenseNoteLabel': '메모 / 납부수단 (선택)',
    'fixedExpenseNoteHint': '예: 자동이체',
    'fixedExpenseModeSingle': '단일 금액',
    'fixedExpenseModeDetail': '세부 항목으로 나누기',
    'fixedExpenseDetailModeHint': '세부 항목(작은 항목)을 여러 개 추가하면 큰 항목 합계가 자동 계산됩니다.',
    'fixedExpenseItemNameHint': '예: 휴대폰 요금',
    'fixedExpenseItemNoteHint': '예: 카드 자동납부',
    'fixedExpenseNameRequired': '항목 이름을 입력해 주세요.',
    'fixedExpenseAmountRequired': '0보다 큰 금액을 입력해 주세요.',
    'fixedExpenseDeleteTitle': '고정 지출 삭제',
    'fixedExpenseDeleteConfirm': "'{name}' 항목을 삭제할까요?",
    'fixedExpenseDeleteItemConfirm': "'{name}' 세부 항목을 삭제할까요?",
    'allowanceSettingsTitle': '용돈 설정',
    'allowanceModeMonthly': '월별 설정',
    'allowanceModeCustomPeriod': '기간 직접 지정',
    'prevMonthTooltip': '이전 달',
    'nextMonthTooltip': '다음 달',
    'yearMonthLabel': '{year}년 {month}월',
    'monthAllowanceOverrideHint': '이 달만 따로 설정',
    'monthAllowanceDefaultHint': '기본 월 용돈 사용 중',
    'defaultAllowanceLabel': '기본 월 용돈',
    'defaultAllowanceHint': '설정하지 않은 달에 적용',
    'defaultAllowanceHintValue': '기본: ₩{amount}',
    'resetToDefaultAllowance': '기본값으로 복귀',
    'monthlyAllowanceChipsTitle': '설정한 달',
    'monthlyModeDescription': '달을 옮겨 가며 그 달의 용돈을 따로 설정할 수 있어요. 비워 두거나 기본값으로 되돌리면 기본 월 용돈을 사용합니다.',
    'customPeriodModeDescription': '시작일부터 종료일까지의 개인·용돈 지출을 이 기간 용돈에서 차감합니다.',
    'startDateLabel': '시작일',
    'endDateLabel': '종료일',
    'selectDateHint': '날짜 선택',
    'customPeriodRangeLabel': '선택한 기간',
    'customPeriodAllowanceLabel': '이 기간 용돈',
    'customPeriodAllowanceHint': '비워 두면 시작일이 속한 달의 용돈을 사용합니다.',
    'customPeriodEndBeforeStart': '종료일은 시작일 이후여야 합니다.',
    'customPeriodIncomplete': '시작일과 종료일을 모두 선택해 주세요.',
    'allowanceUsedSummaryMonth': '사용률 {percent}% · {month} 용돈 지출 ₩{spent}',
    'allowanceUsedSummaryPeriod': '사용률 {percent}% · 기간 용돈 지출 ₩{spent}',
    'customPeriodFallbackAllowanceNote': '기간 용돈을 비워 두어 {month} 용돈을 사용합니다.',

    // 영수증 지갑 Pro (월 구독) · VIP 무료 이용
    'proTitle': '영수증 지갑 Pro',
    'proSubtitleFree': '광고 없이 쓰기 · 월 ₩3,000',
    'proSubtitleActive': '구독 중 · 광고 없이 이용',
    'proPriceFallback': '월 ₩3,000',
    'proStorePriceLabel': '스토어 가격',
    'proVipBadge': 'VIP 무료 이용 중',
    'proBenefitsTitle': 'Pro 혜택',
    'proBenefitNoAds': '모든 광고 제거 · 하단 배너, 엑셀 저장 전면 광고, 보상형 광고',
    'proBenefitAiScan': '광고 시청 없이 AI 정밀 판독 바로 실행 · 1~5장 일괄 포함',
    'proBenefitSave': '광고 없이 영수증 저장과 통계 확인',
    'proSubscribe': '구독하기',
    'proRestore': '구매 복원',
    'proStoreUnavailable': '출시 후 Google Play에서 결제할 수 있습니다.',
    'proSubscribePending': 'Google Play에서 결제를 확인하고 있습니다. 완료되면 광고가 사라집니다.',
    'proSubscribeCanceled': '구독을 취소했습니다. 결제되지 않았습니다.',
    'proSubscribeFailed': '결제를 시작하지 못했습니다. 잠시 후 다시 시도해 주세요.',
    'proAlreadyActive': '지금 광고 없이 이용 중입니다.',
    'proRestoreNone': '복원할 구매가 없습니다.',
    'proRestoreDone': '구매를 복원했습니다. 광고 없이 이용할 수 있습니다.',
    'proVipBenefit': 'VIP 무료 이용자로 등록되어 있어 모든 광고 없이 AI 정밀 판독을 바로 쓸 수 있습니다.',
  };

  static const Map<String, String> _en = {
    // Common
    'appTitle': 'Receipt Wallet',
    'cancel': 'Cancel',
    'delete': 'Delete',
    'close': 'Close',
    'retry': 'Retry',
    'saving': 'Saving...',
    'processing': 'Processing...',
    'confirm': 'OK',

    // Start / connection
    'setupNoticeBody':
        'Cloud connection for this app is not set up yet.\n\nPlease reinstall the latest version or contact the administrator.',
    'autoConnecting': 'Preparing device connection...',
    'autoConnectFailed': 'Could not connect this device automatically. Please try again shortly.',

    // Login
    'login': 'Log in',
    'signup': 'Sign up',
    'emailLabel': 'Email',
    'emailHint': 'e.g. name@example.com',
    'passwordLabel': 'Password',
    'passwordHelper': '6 or more characters',
    'signUpButton': 'Create account',
    'backToLogin': 'Back to log in',
    'emailInvalid': 'Please enter a valid email address. (e.g. name@example.com)',
    'passwordTooShort': 'Password must be at least 6 characters.',
    'signupEmailSent': 'We sent a confirmation email. Tap the verification link in your inbox.',
    'signupComplete': 'Your account has been created.',

    // Mode
    'modePersonal': 'Personal',
    'modeCompany': 'Company',
    'personalModeTitle': 'Personal expenses',
    'companyModeTitle': 'Company expenses',
    'modeSelectQuestion': 'Which expenses would you like to track?',
    'modeSelectDescription':
        'Personal and company expenses are kept separately. You can switch anytime with the mode button at the top.',
    'personalModeDesc': 'Record personal card and cash expenses and review them in statistics.',
    'companyModeDesc':
        'Record company expenses with place and notes, and review them in statistics.',
    'switchedToMode': 'Switched to {mode} mode.',
    'switchModeTooltip': 'Switch mode',
    'modeButtonLabel': '{mode} mode',
    'modeSelectScreen': 'Mode selection',
    'logout': 'Log out',
    'logoutFailed': 'Failed to log out. Please try again shortly.',
    'logoutConfirmTitle': 'Log out?',
    'logoutConfirmMessage':
        'Your fixed expenses and allowance settings on this device stay as they are. Cloud receipts can be loaded again when you log back in.',
    'navHome': 'Home',
    'navExpenses': 'History',
    'navEntry': 'Add',
    'navStats': 'Stats',
    'navSettings': 'Settings',
    'dashboardThisMonthExpense': "This month's {mode} expenses",
    'dashboardThisMonthCount': 'Entries this month',
    'countUnit': '{n}',
    'dashboardRecent': 'Recent expenses',
    'dashboardEmpty': 'No expenses saved yet.',
    'loadExpensesFailed': 'Could not load expenses. Please try again shortly.',

    // Entry / scan
    'scanKindFast': 'Quick scan',
    'scanKindAi': 'AI detailed scan',
    'photoSheetTitle': 'Get a receipt photo',
    'takePhoto': 'Take a photo',
    'loadPhotos': 'Choose photos',
    'loadPhotosSubtitle': 'Choose 1–5 photos at once',
    'photoLoadFailed': 'Could not load the photo. Please try again shortly.',
    'cameraOpenFailed': 'Could not open the camera. Please try again shortly.',
    'photoDisplayFailed': 'Could not display the photo.',
    'fullScreenHint': 'View full screen',
    'receiptPhotoTitle': 'Receipt photo',
    'editDeleteTooltip': 'Tap to edit or delete',
    'entryTitle': '{mode} expense entry',
    'batchHint':
        'You can choose 1–5 photos at once. Two or more switch to batch entry.',
    'aiScanCompleteCheck': 'AI detailed scan complete · Review and edit before saving.',
    'fastScanCompleteCheck': 'Quick scan complete · Review and edit before saving.',
    'fieldUsedOnEntry': 'Date (AI scan · editable)',
    'fieldAmountEntry': 'Amount (AI scan · editable)',
    'fieldMerchantEntry': 'Merchant name (AI scan)',
    'fieldCategoryEntry': 'Category (AI scan · editable)',
    'fieldItemEntry': 'Item (enter manually)',
    'fieldPlaceEntry': 'Place (enter manually)',
    'fieldMemoEntry': 'Notes (enter manually)',
    'fieldUsedOn': 'Date',
    'fieldAmount': 'Amount',
    'fieldMerchant': 'Merchant name',
    'fieldCategory': 'Category',
    'fieldItem': 'Item',
    'fieldPlace': 'Place',
    'fieldMemo': 'Notes',
    'hintDate': 'e.g. 2026-12-18',
    'hintItem': 'Optional · e.g. Lunch, batteries',
    'hintPlace': 'Optional · e.g. Plant A electrical room / Client B',
    'hintMemo': 'Optional',
    'saveToCloud': 'Save',
    'categoryFootnote':
        'Categories are a first-pass guess from the receipt text. You can confirm the final category before saving.',
    'batchTitle': '{mode} batch entry',
    'batchSelected': '{n} photos selected',
    'addPhotos': 'Add photos',
    'scanProgress': '{kind} in progress... ({i} / {total})',
    'batchSaveAll': 'Save {n}',
    'batchFootnote':
        'Quick scan is free. AI detailed scan plays a short ad to the end, then scans all selected photos (up to 5).',
    'photoNumber': 'Photo {n}',
    'removePhotoTooltip': 'Remove this photo',
    'statusPending': 'Waiting',
    'statusScanning': 'Scanning',
    'statusSuccess': 'Done',
    'statusFailure': 'Failed',
    'fastScanButton': 'Quick scan',
    'aiScanButton': 'AI detailed scan',
    'fastScanSubtitle': 'Free basic scanner',
    'aiScanSubtitle': 'Watch an ad · up to 5 photos',
    'aiScanSubtitlePro': 'No ads · instant scan',
    'aiDialogTitle': 'AI detailed scan',
    'aiDialogMessageOne':
        'Watch a short ad to the end and AI will scan the selected photo.',
    'aiDialogMessageMany':
        'Watch a short ad to the end and AI will scan the selected {n} photos (up to {max}).',
    'watchAdAndScan': 'Watch ad and scan',
    'adNotCompleted': 'You must watch the ad to the end for AI detailed scan to start.',
    'adUnavailable':
        'Could not load the ad, so AI detailed scan is unavailable right now. Try again shortly or use the free quick scan.',
    'pickPhotoFirst': 'Take or choose a receipt photo first.',
    'aiFilled': 'Filled in the AI detailed scan results. Please review before saving.',
    'aiFailed': 'AI detailed scan failed. Please try again shortly.',
    'noTextFound': 'No text found on the receipt. Please enter the details manually.',
    'ocrFailed': 'Could not read the receipt text. Retake the photo or enter details manually.',
    'batchNoText': 'No text found. Please enter the details manually.',
    'batchOcrFailed': 'Could not read the text. Please enter the details manually.',
    'batchFastSummary':
        'Scanned {ok} · failed {failed}. You can still enter failed photos manually and save.',
    'batchAiComplete': 'AI detailed scan complete · scanned {n} photos.',
    'batchAiMixed':
        'AI detailed scan: {ok} succeeded · {failed} failed (you can retry failed photos).',
    'batchMaxPhotos': 'You can add up to 5 photos at a time. Remove a photo first.',
    'userNotConnected':
        'This device is not connected, so the expense cannot be saved. Please try again shortly.',
    'savedReceipt': 'The receipt and expense were saved.',
    'savedOutOfMonthSuffix':
        ' The saved date is not this month; check the History tab under "All" or the matching month.',
    'batchSaved': 'Saved {n} expenses.',
    'batchSavedOutOfMonthSuffix':
        ' Entries saved outside this month can be found in the History tab under "All" or the matching month.',
    'saveFailed': 'Failed to save. Please try again shortly.',
    'batchPartialSaved':
        'Saved {saved}. Could not save {failed}. Please review and try saving again.',
    'photoNumberReason': 'Photo {n}: {reason}',
    'photoNumberShort': 'Photo {n}',

    // History
    'periodThisMonth': 'This month',
    'periodLastMonth': 'Last month',
    'periodAll': 'All',
    'periodCustom': 'Custom',
    'listSummary': '{mode} · Period: {range}',
    'refresh': 'Refresh',
    'sortNewest': 'Sort: Newest',
    'sortOldest': 'Sort: Oldest',
    'excelSave': 'Save Excel',
    'noExpensesToExport': 'No expenses to export for the selected period.',
    'exportFileNameAll': 'expenses_all.xlsx',
    'exportFileNameRange': 'expenses_{start}_{end}.xlsx',
    'exportShareText': 'Expense spreadsheet',
    'exportShareTitle': 'Share expense history',
    'exportSuccess': 'Excel file created. Save or send it from the share screen.',
    'exportFailed': 'Could not create the Excel file. Please try again shortly.',
    'noExpensesInPeriod': 'No expenses in the selected period.',
    'placeLine': '\nPlace: {place}',
    'totalSummary': 'Total: ₩{amount} · {n} items',
    'datePickerStartHelp': 'Select start date',
    'datePickerEndHelp': 'Select end date',
    'datePickerNext': 'Next',

    // Detail
    'detailTitle': 'Expense details',
    'noReceiptPhoto': 'No receipt photo linked.',
    'receiptPhotoLoadFailed': 'Could not load the receipt photo. Please try again shortly.',
    'receiptPhotoLoadFailedShort': 'Could not load the receipt photo.',
    'receiptPhotoLoading': 'Loading receipt photo...',
    'editSaved': 'Expense updated.',
    'editFailed': 'Could not update the expense. Please try again shortly.',
    'deleteDialogTitle': 'Delete expense',
    'deleteDialogContent': 'Delete this expense and its receipt?',
    'deleteReceiptCleanupFailed':
        'Expense deleted. The linked receipt record could not be cleaned up.',
    'deletedExpense': 'Deleted the expense and receipt.',
    'deleteFailed': 'Could not delete the expense. Please try again shortly.',
    'saveEdit': 'Save changes',

    // Stats
    'statsTitle': 'Expense statistics',
    'statsOnlyMode': 'Includes {mode} expenses only.',
    'statsYear': 'Year',
    'statsMonth': 'Month',
    'statsAll': 'All',
    'statsYearOption': '{y}',
    'statsMonthOption': '{m}',
    'statsTotalHeading': 'Total expenses · {period}',
    'statsModeExpense': '{mode} expenses',
    'statsCountTitle': 'Entries',
    'statsByCategory': 'By category',
    'statsLoadFailed': 'Could not load statistics. Please try again shortly.',

    // Settings
    'settingsTitle': 'Settings',
    'languageSettingTitle': '언어 / Language',
    'cloudBackupTitle': 'Cloud backup (account link)',
    'anonymousStatus':
        'Automatically connected on this device (optional: link an email to restore on a new phone)',
    'pendingEmail': 'Email awaiting confirmation: {email}',
    'emailConfirmHint': 'Tap the verification link in your inbox to return to the Receipt Wallet app and finish verification.',
    'linkEmail': 'Link email',
    'linkEmailTitle': 'Link email',
    'linkEmailDescription':
        'Link the expenses on this device to an email account. Enter your email and a password (6+ characters).',
    'linkAction': 'Link',
    'linkEmailSent': 'Email link request sent. Tap the verification link in your inbox.',
    'linkEmailDone': 'Email linked. You can now log in on other devices to load your expenses.',
    'linkEmailFailed': 'Could not link the email. Please try again shortly.',
    'loadExisting': 'Load existing account',
    'loadExistingDesc':
        'Log in with the email account you used before to load its saved expenses.',
    'loadAction': 'Load',
    'loadExistingDone': 'Connected to the existing account. Loading saved expenses.',
    'loadExistingFailed': 'Could not load the existing account. Please try again shortly.',
    'emailConnected': 'Email linked',
    'noEmailInfo': 'No email information',
    'emailStatusVerified': 'Verified',
    'emailStatusPending': 'Verification pending',
    'emailVerifiedDone': 'Your email is verified!',
    'cloudSaveTitle': 'Saved to my account',
    'cloudSaveSubtitle':
        'Stored only in your account; log in to load it on any device',
    'protectionTitle': 'Account data protection',
    'protectionSubtitle':
        'Kept separately per account, so others cannot see your data',
    'appVersionTitle': 'App version',
    'appVersionSubtitle': 'Dev build 0.1.0',

    // Error messages
    'defaultAuthError': 'Something went wrong while signing in. Please try again shortly.',
    'defaultGeneralError': 'Something went wrong. Please try again shortly.',
    'errAuthAnonymousDisabled':
        'Device auto-connect is disabled on the server. Please contact the administrator.',
    'errAuthInvalidCredentials': 'Incorrect email or password.',
    'errAuthInvalidEmail': 'Please enter a valid email address (including the @domain).',
    'errAuthEmailNotConfirmed':
        'Email verification is not complete yet. Please check your inbox.',
    'errAuthAlreadyRegistered': 'This email is already registered. Please log in.',
    'errAuthPasswordShort': 'Password must be at least 6 characters.',
    'errAuthRateLimit': 'Too many requests. Please try again shortly.',
    'errNetwork': 'Check your network connection.',
    'errCameraPermission':
        'Camera permission is missing. Allow camera access in device settings.',
    'errPhotoPermission':
        'Photo access permission is missing. Allow photo access in device settings.',
    'errNoCamera': 'No usable camera found on this device.',
    'errSessionExpired': 'Your session has expired. Please log in again.',
    'errNoPermission': 'You do not have permission to access this data.',
    'errDuplicate': 'This data is already saved.',
    'errServerConfig':
        'Check the server storage settings. Please contact the administrator.',
    'errInvalidDate': 'Invalid date format. (e.g. 2026-12-18)',

    // Validation / save
    'validateDate': 'Enter a valid date. (e.g. 2026-12-18)',
    'validateAmount': 'Check the amount.',
    'batchLimitNotice': 'Up to 5 photos are processed at once. Only the first 5 were loaded.',
    'saveEmptyPhoto':
        'The receipt photo file is empty and was not uploaded. Take or choose the photo again.',

    // AI service
    'aiEmptyPhoto': 'The receipt photo is empty. Please take the photo again.',
    'aiConnectionFailed':
        'Could not connect to the AI detailed scan server. Please try again shortly.',
    'aiResultParseFailed': 'Could not read the AI scan result. Please try again shortly.',
    'aiNotReady': 'AI detailed scan is not ready yet. Please try again shortly.',
    'aiPermissionFailed':
        'Could not verify permission for AI detailed scan. Restart the app and try again.',
    'aiTooMany': 'Too many AI scan requests. Please try again shortly.',

    // AI server error codes
    'serverError_method_not_allowed': 'This request method is not allowed.',
    'serverError_server_not_configured':
        'The AI scan server is not configured. Please contact the administrator.',
    'serverError_invalid_request': 'The request format is invalid.',
    'serverError_invalid_body': 'Could not read the request body.',
    'serverError_missing_image': 'No receipt image was provided. Please take the photo again.',
    'serverError_image_too_large': 'The receipt image is too large. Please take the photo again.',
    'serverError_unsupported_mime':
        'Unsupported image format. Please send a JPEG or PNG photo.',
    'serverError_image_unreadable':
        'Could not scan the receipt image. Please take the photo again.',
    'serverError_server_config_problem':
        'There is a problem with the AI scan service configuration. Please contact the administrator.',
    'serverError_too_many_requests':
        'Too many AI scan requests. Please try again shortly.',
    'serverError_server_busy': 'The AI scan server is busy. Please try again shortly.',
    'serverError_server_unreachable':
        'Could not connect to the AI scan server. Please try again shortly.',
    'serverError_scan_error':
        'An error occurred during AI detailed scan. Please try again shortly.',
    'serverError_result_unreadable':
        'Could not read the AI scan result. Please try again shortly.',
    'serverError_no_text':
        'Could not scan the receipt. Please retake the photo in brighter light.',
    'serverError_result_invalid':
        'Could not process the AI scan result. Please try again shortly.',

    // Item / category / type
    'itemEmpty': 'No item',
    'itemEtcSuffix': ' etc.',
    'expenseTypePersonal': 'Personal',
    'expenseTypeCompany': 'Company',
    'category_food': 'Food',
    'category_snack': 'Snacks & Cafe',
    'category_transport': 'Transport',
    'category_living': 'Living',
    'category_health': 'Health',
    'category_housing': 'Housing & Utilities',
    'category_supplies': 'Work Supplies',
    'category_other': 'Other',
    'category_unknown': 'Uncategorized',

    // Excel
    'exportSheetName': 'Expense History',
    'exportHeaderDate': 'Date',
    'exportHeaderType': 'Type (Personal/Company)',
    'exportHeaderCategory': 'Category',
    'exportHeaderMerchant': 'Merchant',
    'exportHeaderItem': 'Item',
    'exportHeaderPlace': 'Place',
    'exportHeaderMemo': 'Notes',
    'exportHeaderAmount': 'Amount (KRW)',
    'exportTotal': 'Total',
    'exportTotalCount': '{n} items total',
    'exportBuildFailed': 'Could not create the Excel file.',

    // Home dashboard (Pastel Candy B design)
    'homeTakePhotoButton': 'Take a receipt photo',
    'homeStatReceipts': 'Receipts',
    'homeStatDailyAvg': 'Daily avg',
    'homeStatTopCategory': 'Top category',

    // Personal mode only: fixed costs & monthly allowance
    'saveAction': 'Save',
    'editAction': 'Edit',
    'budgetEntryTitle': 'Fixed costs & monthly allowance',
    'budgetEntrySubtitle': 'Manage fixed costs and your monthly allowance (personal mode only)',
    'budgetPageTitle': 'Fixed costs & monthly allowance',
    'remainingAllowanceLabel': 'Allowance left',
    'budgetHeroManageLabel': 'Fixed costs & allowance',
    'allowanceCheckboxLabel': 'Allowance',
    'allowanceExcludedBadge': 'Not allowance',
    'allowanceInputLabel': 'Monthly allowance',
    'allowanceHint': 'e.g. 300,000',
    'allowanceNotSetHint': 'Set a monthly allowance and this month\'s allowance spending is subtracted automatically.',
    'allowanceUsedSummary': '{percent}% used · allowance spent this month ₩{spent}',
    'allowanceOverAmount': 'Over by ₩{amount}',
    'monthlyIncomeLabel': 'Monthly income (optional)',
    'monthlyIncomeHint': 'e.g. 3,000,000',
    'monthlyBalanceLabel': 'Left after fixed costs & allowance',
    'fixedExpenseTotalLabel': 'Total fixed costs',
    'fixedExpenseTitle': 'Fixed costs',
    'fixedExpenseAdd': 'Add item',
    'fixedExpenseEmpty': 'No fixed costs yet. Tap "Add item" to start.',
    'fixedExpenseSingleMode': 'Single amount',
    'fixedExpenseSingleModeShort': 'Single amount',
    'fixedExpenseDetailCount': '{n} sub-items',
    'fixedExpenseNoNote': 'No note',
    'fixedExpenseAddItem': 'Add sub-item',
    'fixedExpenseAddGroupTitle': 'Add fixed cost',
    'fixedExpenseEditGroupTitle': 'Edit fixed cost',
    'fixedExpenseAddItemTitle': 'Add sub-item',
    'fixedExpenseEditItemTitle': 'Edit sub-item',
    'fixedExpenseNameLabel': 'Name',
    'fixedExpenseNameHint': 'e.g. Insurance',
    'fixedExpenseAmountLabel': 'Amount',
    'fixedExpenseAmountHint': 'e.g. 50,000',
    'fixedExpenseNoteLabel': 'Note / payment method (optional)',
    'fixedExpenseNoteHint': 'e.g. Auto-pay',
    'fixedExpenseModeSingle': 'Single amount',
    'fixedExpenseModeDetail': 'Split into sub-items',
    'fixedExpenseDetailModeHint': 'Add sub-items and the group total is calculated automatically.',
    'fixedExpenseItemNameHint': 'e.g. Phone bill',
    'fixedExpenseItemNoteHint': 'e.g. Card auto-pay',
    'fixedExpenseNameRequired': 'Enter a name.',
    'fixedExpenseAmountRequired': 'Enter an amount greater than 0.',
    'fixedExpenseDeleteTitle': 'Delete fixed cost',
    'fixedExpenseDeleteConfirm': 'Delete "{name}"?',
    'fixedExpenseDeleteItemConfirm': 'Delete sub-item "{name}"?',
    'allowanceSettingsTitle': 'Allowance settings',
    'allowanceModeMonthly': 'Monthly',
    'allowanceModeCustomPeriod': 'Custom period',
    'prevMonthTooltip': 'Previous month',
    'nextMonthTooltip': 'Next month',
    'yearMonthLabel': '{year}-{month}',
    'monthAllowanceOverrideHint': 'Custom amount for this month',
    'monthAllowanceDefaultHint': 'Using default monthly allowance',
    'defaultAllowanceLabel': 'Default monthly allowance',
    'defaultAllowanceHint': 'Applies to months without a custom amount',
    'defaultAllowanceHintValue': 'Default: ₩{amount}',
    'resetToDefaultAllowance': 'Reset to default',
    'monthlyAllowanceChipsTitle': 'Months set separately',
    'monthlyModeDescription': 'Move between months to set a separate allowance for each. Leave empty or reset to use the default monthly allowance.',
    'customPeriodModeDescription': 'Personal allowance spending from the start date to the end date is subtracted from this period\'s allowance.',
    'startDateLabel': 'Start date',
    'endDateLabel': 'End date',
    'selectDateHint': 'Select date',
    'customPeriodRangeLabel': 'Selected period',
    'customPeriodAllowanceLabel': 'Allowance for this period',
    'customPeriodAllowanceHint': 'Leave empty to use the allowance of the month containing the start date.',
    'customPeriodEndBeforeStart': 'End date must be on or after the start date.',
    'customPeriodIncomplete': 'Select both a start date and an end date.',
    'allowanceUsedSummaryMonth': '{percent}% used · allowance for {month} ₩{spent}',
    'allowanceUsedSummaryPeriod': '{percent}% used · allowance spent in period ₩{spent}',
    'customPeriodFallbackAllowanceNote': 'Period allowance is empty; using the allowance for {month}.',

    // Receipt Wallet Pro (monthly) · VIP free access
    'proTitle': 'Receipt Wallet Pro',
    'proSubtitleFree': r'No ads · $2.99 / month',
    'proSubtitleActive': 'Subscribed · ad-free',
    'proPriceFallback': r'$2.99 / month',
    'proStorePriceLabel': 'Store price',
    'proVipBadge': 'VIP Free Access',
    'proBenefitsTitle': 'Pro benefits',
    'proBenefitNoAds': 'All ads removed · bottom banner, Excel interstitial, rewarded ads',
    'proBenefitAiScan': 'AI detailed scan runs instantly without watching an ad · 1–5 photos included',
    'proBenefitSave': 'Save receipts and check statistics with no ads',
    'proSubscribe': 'Subscribe',
    'proRestore': 'Restore purchase',
    'proStoreUnavailable': 'You can pay on Google Play once the app is released.',
    'proSubscribePending': 'Google Play is confirming the payment. Ads disappear once it completes.',
    'proSubscribeCanceled': 'Subscription canceled. You were not charged.',
    'proSubscribeFailed': 'Could not start the payment. Please try again shortly.',
    'proAlreadyActive': 'You are already using the app without ads.',
    'proRestoreNone': 'No purchase to restore.',
    'proRestoreDone': 'Purchase restored. You can use the app without ads.',
    'proVipBenefit': 'You are registered as a VIP free user, so AI detailed scan works instantly without any ads.',
  };

  static const Map<String, String> _ja = {
    // 共通
    'appTitle': 'レシート財布',
    'cancel': 'キャンセル',
    'delete': '削除',
    'close': '閉じる',
    'retry': '再試行',
    'saving': '保存中...',
    'processing': '処理中...',
    'confirm': '確認',

    // 開始・接続
    'setupNoticeBody':
        'アプリのクラウド接続設定がまだ完了していません。\n\n最新バージョンを再インストールするか、管理者にお問い合わせください。',
    'autoConnecting': '端末の自動接続を準備しています...',
    'autoConnectFailed': '端末の自動接続に失敗しました。しばらくしてからもう一度お試しください。',

    // ログイン
    'login': 'ログイン',
    'signup': '会員登録',
    'emailLabel': 'メールアドレス',
    'emailHint': '例: name@example.com',
    'passwordLabel': 'パスワード',
    'passwordHelper': '6文字以上で入力',
    'signUpButton': '登録する',
    'backToLogin': 'ログインに戻る',
    'emailInvalid': '正しいメールアドレスを入力してください。（例: name@example.com）',
    'passwordTooShort': 'パスワードは6文字以上で入力してください。',
    'signupEmailSent': '確認メールを送信しました。受信箱の認証リンクを押してください。',
    'signupComplete': '会員登録が完了しました。',

    // モード
    'modePersonal': '個人',
    'modeCompany': '会社',
    'personalModeTitle': '個人の支出管理',
    'companyModeTitle': '会社の支出管理',
    'modeSelectQuestion': 'どの支出を管理しますか？',
    'modeSelectDescription':
        '個人の支出と会社の支出は別々に保存されます。画面上部のモードボタンでいつでも切り替えられます。',
    'personalModeDesc': '個人のカード・現金支出を記録し、統計で確認します。',
    'companyModeDesc': '会社の支出を使用場所・備考と一緒に記録し、統計で確認します。',
    'switchedToMode': '{mode}モードに切り替えました。',
    'switchModeTooltip': 'モードを切り替え',
    'modeButtonLabel': '{mode}モード',
    'modeSelectScreen': 'モード選択画面',
    'logout': 'ログアウト',
    'logoutFailed': 'ログアウトに失敗しました。しばらくしてからもう一度お試しください。',
    'logoutConfirmTitle': 'ログアウトしますか？',
    'logoutConfirmMessage':
        'ログアウトしても、この端末の固定費・お小遣い設定はそのまま残ります。クラウドのレシート履歴は、再度ログインすると読み込めます。',
    'navHome': 'ホーム',
    'navExpenses': '履歴',
    'navEntry': '登録',
    'navStats': '統計',
    'navSettings': '設定',
    'dashboardThisMonthExpense': '今月の{mode}支出',
    'dashboardThisMonthCount': '今月の件数',
    'countUnit': '{n}件',
    'dashboardRecent': '最近の支出',
    'dashboardEmpty': '保存された支出はまだありません。',
    'loadExpensesFailed': '支出履歴を読み込めませんでした。しばらくしてからもう一度お試しください。',

    // 登録・読み取り
    'scanKindFast': 'クイック読み取り',
    'scanKindAi': 'AI精密読み取り',
    'photoSheetTitle': 'レシート写真を取得',
    'takePhoto': 'レシートを撮影',
    'loadPhotos': '写真を選ぶ',
    'loadPhotosSubtitle': '一度に1〜5枚まで選択できます',
    'photoLoadFailed': '写真を読み込めませんでした。しばらくしてからもう一度お試しください。',
    'cameraOpenFailed': 'カメラを開けませんでした。しばらくしてからもう一度お試しください。',
    'photoDisplayFailed': '写真を表示できませんでした。',
    'fullScreenHint': '全体表示',
    'receiptPhotoTitle': 'レシート写真',
    'editDeleteTooltip': 'タップして編集・削除',
    'entryTitle': '{mode}の支出登録',
    'batchHint': '写真は一度に1〜5枚まで選べます。2枚以上で一括登録に切り替わります。',
    'aiScanCompleteCheck': 'AI精密読み取り完了 · 保存前に内容を確認・修正してください。',
    'fastScanCompleteCheck': 'クイック読み取り完了 · 保存前に内容を確認・修正してください。',
    'fieldUsedOnEntry': '使用日（AI読み取り・編集可）',
    'fieldAmountEntry': '金額（AI読み取り・編集可）',
    'fieldMerchantEntry': '店舗名（AI読み取り）',
    'fieldCategoryEntry': '支出種類（AI読み取り・編集可）',
    'fieldItemEntry': '品目（手動入力）',
    'fieldPlaceEntry': '使用場所（手動入力）',
    'fieldMemoEntry': '備考（手動入力）',
    'fieldUsedOn': '使用日',
    'fieldAmount': '金額',
    'fieldMerchant': '店舗名',
    'fieldCategory': '支出種類',
    'fieldItem': '品目',
    'fieldPlace': '使用場所',
    'fieldMemo': '備考',
    'hintDate': '例: 2026-12-18',
    'hintItem': '入力任意 · 例: 昼食、乾電池',
    'hintPlace': '入力任意 · 例: ○○工場 電気室 / ○○取引先',
    'hintMemo': '入力任意',
    'saveToCloud': '保存',
    'categoryFootnote':
        '支出種類はレシートの文言に基づく一次判定です。最終分類は保存前に確認できます。',
    'batchTitle': '{mode}の支出一括登録',
    'batchSelected': '{n}枚選択済み',
    'addPhotos': '写真を追加',
    'scanProgress': '{kind}中...（{i} / {total}）',
    'batchSaveAll': '{n}件を保存',
    'batchFootnote':
        'クイック読み取りは無料です。AI精密読み取りは短い広告を最後まで見ると、選択した写真すべて（最大5枚）を精密に読み取ります。',
    'photoNumber': '{n}枚目の写真',
    'removePhotoTooltip': 'この写真を削除',
    'statusPending': '待機',
    'statusScanning': '読み取り中',
    'statusSuccess': '成功',
    'statusFailure': '失敗',
    'fastScanButton': 'クイック読み取り',
    'aiScanButton': 'AI精密読み取り',
    'fastScanSubtitle': '無料の基本スキャナー',
    'aiScanSubtitle': '広告視聴で最大5枚読み取り',
    'aiScanSubtitlePro': '広告なしですぐ読み取り',
    'aiDialogTitle': 'AI精密読み取り',
    'aiDialogMessageOne': '短い広告を最後まで見ると、選択した1枚をAIが精密に読み取ります。',
    'aiDialogMessageMany': '短い広告を最後まで見ると、選択した{n}枚（最大{max}枚）をAIが精密に読み取ります。',
    'watchAdAndScan': '広告を見て読み取る',
    'adNotCompleted': '広告を最後まで視聴するとAI精密読み取りが始まります。',
    'adUnavailable':
        '広告を読み込めないため、今はAI精密読み取りができません。しばらくしてから再試行するか、無料のクイック読み取りをご利用ください。',
    'pickPhotoFirst': '先にレシートの写真を撮影するか選んでください。',
    'aiFilled': 'AI精密読み取りの結果を入力しました。保存前に内容を確認してください。',
    'aiFailed': 'AI精密読み取りに失敗しました。しばらくしてからもう一度お試しください。',
    'noTextFound': 'レシートから文字が見つかりませんでした。内容を手動で入力してください。',
    'ocrFailed': 'レシートの文字を読み取れませんでした。撮り直すか、手動で入力してください。',
    'batchNoText': '文字が見つかりませんでした。内容を手動で入力してください。',
    'batchOcrFailed': '文字を読み取れませんでした。内容を手動で入力してください。',
    'batchFastSummary':
        '{ok}枚読み取り完了 · {failed}枚失敗。失敗した写真は手動入力で保存できます。',
    'batchAiComplete': 'AI精密読み取り完了 · {n}枚を読み取りました。',
    'batchAiMixed':
        'AI精密読み取り {ok}枚成功 · {failed}枚失敗（失敗した写真は再試行できます）。',
    'batchMaxPhotos': '写真は一度に最大5枚までです。先に1枚削除してください。',
    'userNotConnected':
        '端末が自動接続されていないため保存できません。しばらくしてからもう一度お試しください。',
    'savedReceipt': 'レシートと支出情報を保存しました。',
    'savedOutOfMonthSuffix':
        ' 保存した日付が今月ではないため、履歴タブ →「すべて」または該当月で確認できます。',
    'batchSaved': '{n}件の支出を保存しました。',
    'batchSavedOutOfMonthSuffix':
        ' 今月以外の日付で保存した支出は、履歴タブ →「すべて」または該当月で確認できます。',
    'saveFailed': '保存に失敗しました。しばらくしてからもう一度お試しください。',
    'batchPartialSaved':
        '{saved}件保存しました。{failed}は保存できませんでした。内容を確認してもう一度保存してください。',
    'photoNumberReason': '{n}枚目の写真: {reason}',
    'photoNumberShort': '{n}枚目',

    // 履歴
    'periodThisMonth': '今月',
    'periodLastMonth': '先月',
    'periodAll': 'すべて',
    'periodCustom': '期間指定',
    'listSummary': '{mode} · 表示期間: {range}',
    'refresh': '更新',
    'sortNewest': '並び順: 新しい順',
    'sortOldest': '並び順: 古い順',
    'excelSave': 'Excel保存',
    'noExpensesToExport': '選択した期間にエクスポートする支出がありません。',
    'exportFileNameAll': '支出履歴_すべて.xlsx',
    'exportFileNameRange': '支出履歴_{start}_{end}.xlsx',
    'exportShareText': '支出履歴のExcelファイル',
    'exportShareTitle': '支出履歴を共有',
    'exportSuccess': 'Excelファイルを作成しました。共有画面から保存または送信できます。',
    'exportFailed': 'Excelファイルを作成できませんでした。しばらくしてからもう一度お試しください。',
    'noExpensesInPeriod': '選択した期間に支出履歴がありません。',
    'placeLine': '\n使用場所: {place}',
    'totalSummary': '合計: ₩{amount} · {n}件',
    'datePickerStartHelp': '開始日を選択',
    'datePickerEndHelp': '終了日を選択',
    'datePickerNext': '次へ',

    // 詳細
    'detailTitle': '支出の詳細',
    'noReceiptPhoto': 'リンクされたレシート写真はありません。',
    'receiptPhotoLoadFailed': 'レシート写真を読み込めませんでした。しばらくしてからもう一度お試しください。',
    'receiptPhotoLoadFailedShort': 'レシート写真を読み込めませんでした。',
    'receiptPhotoLoading': 'レシート写真を読み込んでいます...',
    'editSaved': '支出を更新しました。',
    'editFailed': '支出を更新できませんでした。しばらくしてからもう一度お試しください。',
    'deleteDialogTitle': '支出を削除',
    'deleteDialogContent': 'この支出とレシートを削除しますか？',
    'deleteReceiptCleanupFailed': '支出を削除しました。リンクされたレシート記録を整理できませんでした。',
    'deletedExpense': '支出とレシートを削除しました。',
    'deleteFailed': '支出を削除できませんでした。しばらくしてからもう一度お試しください。',
    'saveEdit': '変更を保存',

    // 統計
    'statsTitle': '支出統計',
    'statsOnlyMode': '{mode}の支出のみ集計されます。',
    'statsYear': '年',
    'statsMonth': '月',
    'statsAll': 'すべて',
    'statsYearOption': '{y}年',
    'statsMonthOption': '{m}月',
    'statsTotalHeading': '{period}の合計支出',
    'statsModeExpense': '{mode}支出',
    'statsCountTitle': '件数',
    'statsByCategory': '支出種類別',
    'statsLoadFailed': '支出統計を読み込めませんでした。しばらくしてからもう一度お試しください。',

    // 設定
    'settingsTitle': '設定',
    'languageSettingTitle': '언어 / Language',
    'cloudBackupTitle': 'クラウドバックアップ（アカウント連携）',
    'anonymousStatus':
        'この端末に自動接続中（任意：メールを連携すると機種変更後も復元できます）',
    'pendingEmail': '確認待ちのメール: {email}',
    'emailConfirmHint': '受信箱の認証リンクを押すと、レシート財布アプリに戻って認証が完了します。',
    'linkEmail': 'メールを連携',
    'linkEmailTitle': 'メールを連携',
    'linkEmailDescription':
        '現在の端末の履歴をメールアカウントに連携します。メールアドレスとパスワード（6文字以上）を入力してください。',
    'linkAction': '連携する',
    'linkEmailSent': 'メール連携リクエストを送信しました。受信箱の認証リンクを押してください。',
    'linkEmailDone': 'メール連携が完了しました。ほかの端末でもログインして履歴を読み込めます。',
    'linkEmailFailed': 'メールを連携できませんでした。しばらくしてからもう一度お試しください。',
    'loadExisting': '既存アカウントを読み込む',
    'loadExistingDesc':
        '以前使っていたメールアカウントでログインすると、そのアカウントに保存された履歴を読み込みます。',
    'loadAction': '読み込む',
    'loadExistingDone': '既存アカウントに接続しました。保存された履歴を読み込みます。',
    'loadExistingFailed': '既存アカウントを読み込めませんでした。しばらくしてからもう一度お試しください。',
    'emailConnected': 'メール連携済み',
    'noEmailInfo': 'メール情報なし',
    'emailStatusVerified': '認証済み',
    'emailStatusPending': '認証待ち',
    'emailVerifiedDone': 'メール認証が完了しました！',
    'cloudSaveTitle': 'アカウントに保存',
    'cloudSaveSubtitle': '自分のアカウントにのみ保存され、ログインすればどの端末でも読み込めます',
    'protectionTitle': 'アカウントデータの保護',
    'protectionSubtitle': 'アカウントごとに分けて保管され、他人はあなたのデータを見られません',
    'appVersionTitle': 'アプリバージョン',
    'appVersionSubtitle': '開発用 0.1.0',

    // エラー案内
    'defaultAuthError': 'ログイン処理中にエラーが発生しました。しばらくしてからもう一度お試しください。',
    'defaultGeneralError': '処理中にエラーが発生しました。しばらくしてからもう一度お試しください。',
    'errAuthAnonymousDisabled':
        '端末の自動接続機能がサーバーで無効になっています。管理者にお問い合わせください。',
    'errAuthInvalidCredentials': 'メールアドレスまたはパスワードが正しくありません。',
    'errAuthInvalidEmail': '正しいメールアドレス形式ではありません。（@ドメインまで入力してください）',
    'errAuthEmailNotConfirmed': 'メール認証がまだ完了していません。受信箱を確認してください。',
    'errAuthAlreadyRegistered': 'すでに登録されているメールアドレスです。ログインしてください。',
    'errAuthPasswordShort': 'パスワードは6文字以上で入力してください。',
    'errAuthRateLimit': 'リクエストが多すぎます。しばらくしてからもう一度お試しください。',
    'errNetwork': 'ネットワーク接続を確認してください。',
    'errCameraPermission': 'カメラの権限がありません。端末設定でカメラ権限を許可してください。',
    'errPhotoPermission': '写真へのアクセス権限がありません。端末設定で写真へのアクセス権限を許可してください。',
    'errNoCamera': 'この端末で使用できるカメラが見つかりませんでした。',
    'errSessionExpired': 'ログインの有効期限が切れました。もう一度ログインしてください。',
    'errNoPermission': 'このデータにアクセスする権限がありません。',
    'errDuplicate': 'すでに保存されているデータです。',
    'errServerConfig': 'サーバーの保存設定を確認してください。管理者にお問い合わせください。',
    'errInvalidDate': '日付の形式が正しくありません。（例: 2026-12-18）',

    // 入力チェック・保存
    'validateDate': '使用日を正しく入力してください。（例: 2026-12-18）',
    'validateAmount': '金額を確認してください。',
    'batchLimitNotice': '一度に処理できるのは最大5枚です。前の5枚だけ読み込みました。',
    'saveEmptyPhoto':
        'レシート写真のファイルが空のためアップロードしませんでした。撮り直すか、もう一度読み込んでください。',

    // AIサービス
    'aiEmptyPhoto': 'レシート写真が空です。撮り直してください。',
    'aiConnectionFailed': 'AI精密読み取りサーバーに接続できませんでした。しばらくしてからもう一度お試しください。',
    'aiResultParseFailed': 'AI読み取り結果を読み込めませんでした。しばらくしてからもう一度お試しください。',
    'aiNotReady': 'AI精密読み取り機能はまだ準備できていません。しばらくしてからもう一度お試しください。',
    'aiPermissionFailed': 'AI精密読み取りの権限を確認できませんでした。アプリを再起動してからお試しください。',
    'aiTooMany': 'AI読み取りリクエストが多すぎます。しばらくしてからもう一度お試しください。',

    // AIサーバーエラーコード
    'serverError_method_not_allowed': '許可されていないリクエスト方式です。',
    'serverError_server_not_configured': 'AI読み取りサーバーの設定が完了していません。管理者にお問い合わせください。',
    'serverError_invalid_request': 'リクエストの形式が正しくありません。',
    'serverError_invalid_body': 'リクエスト本文を読み込めませんでした。',
    'serverError_missing_image': 'レシート画像がありません。撮り直してください。',
    'serverError_image_too_large': 'レシート画像が大きすぎます。撮り直してください。',
    'serverError_unsupported_mime': '対応していない画像形式です。JPEGまたはPNGの写真を送ってください。',
    'serverError_image_unreadable': 'レシート画像を読み取れません。撮り直してください。',
    'serverError_server_config_problem': 'AI読み取りサービスの設定に問題があります。管理者にお問い合わせください。',
    'serverError_too_many_requests': 'AI読み取りリクエストが多すぎます。しばらくしてからもう一度お試しください。',
    'serverError_server_busy': 'AI読み取りサーバーが混雑しています。しばらくしてからもう一度お試しください。',
    'serverError_server_unreachable': 'AI読み取りサーバーに接続できませんでした。しばらくしてからもう一度お試しください。',
    'serverError_scan_error': 'AI精密読み取り中にエラーが発生しました。しばらくしてからもう一度お試しください。',
    'serverError_result_unreadable': 'AI読み取り結果を読み込めませんでした。しばらくしてからもう一度お試しください。',
    'serverError_no_text': 'レシートを読み取れませんでした。明るい場所で撮り直してください。',
    'serverError_result_invalid': 'AI読み取り結果を整理できませんでした。しばらくしてからもう一度お試しください。',

    // 品目・分類・区分
    'itemEmpty': '品目なし',
    'itemEtcSuffix': ' など',
    'expenseTypePersonal': '個人',
    'expenseTypeCompany': '会社',
    'category_food': '食費',
    'category_snack': '間食・カフェ',
    'category_transport': '交通',
    'category_living': '日用品',
    'category_health': '健康・医療',
    'category_housing': '住居・光熱費',
    'category_supplies': '業務・消耗品',
    'category_other': 'その他',
    'category_unknown': '未分類',

    // Excel
    'exportSheetName': '支出履歴',
    'exportHeaderDate': '使用日',
    'exportHeaderType': '区分（個人/会社）',
    'exportHeaderCategory': '支出種類',
    'exportHeaderMerchant': '店舗名',
    'exportHeaderItem': '品目',
    'exportHeaderPlace': '使用場所',
    'exportHeaderMemo': '備考',
    'exportHeaderAmount': '金額（ウォン）',
    'exportTotal': '合計',
    'exportTotalCount': '全{n}件',
    'exportBuildFailed': 'Excelファイルを作成できませんでした。',

    // ホームダッシュボード（パステルキャンディ B案）
    'homeTakePhotoButton': 'レシートを撮影',
    'homeStatReceipts': 'レシート件数',
    'homeStatDailyAvg': '1日平均',
    'homeStatTopCategory': '最多支出分野',

    // 個人モード専用：固定費・月のお小遣い
    'saveAction': '保存',
    'editAction': '編集',
    'budgetEntryTitle': '固定費・月のお小遣い',
    'budgetEntrySubtitle': '固定費と月のお小遣いを管理します（個人モード専用）',
    'budgetPageTitle': '固定費・月のお小遣い',
    'remainingAllowanceLabel': '残りのお小遣い',
    'budgetHeroManageLabel': '固定費・おこづかい管理',
    'allowanceCheckboxLabel': 'おこづかい',
    'allowanceExcludedBadge': 'おこづかい対象外',
    'allowanceInputLabel': '月のお小遣い',
    'allowanceHint': '例: 300,000',
    'allowanceNotSetHint': '月のお小遣いを設定すると、今月のおこづかい支出が自動で差し引かれます。',
    'allowanceUsedSummary': '使用率 {percent}% · 今月のおこづかい支出 ₩{spent}',
    'allowanceOverAmount': '超過額 ₩{amount}',
    'monthlyIncomeLabel': '月収入（任意）',
    'monthlyIncomeHint': '例: 3,000,000',
    'monthlyBalanceLabel': '残るゆとり金額',
    'fixedExpenseTotalLabel': '固定費合計',
    'fixedExpenseTitle': '固定費',
    'fixedExpenseAdd': '項目を追加',
    'fixedExpenseEmpty': 'まだ固定費がありません。「項目を追加」から始めましょう。',
    'fixedExpenseSingleMode': '単一金額',
    'fixedExpenseSingleModeShort': '単一金額',
    'fixedExpenseDetailCount': '細目 {n}件',
    'fixedExpenseNoNote': 'メモなし',
    'fixedExpenseAddItem': '細目を追加',
    'fixedExpenseAddGroupTitle': '固定費を追加',
    'fixedExpenseEditGroupTitle': '固定費を編集',
    'fixedExpenseAddItemTitle': '細目を追加',
    'fixedExpenseEditItemTitle': '細目を編集',
    'fixedExpenseNameLabel': '項目名',
    'fixedExpenseNameHint': '例: 保険料',
    'fixedExpenseAmountLabel': '金額',
    'fixedExpenseAmountHint': '例: 50,000',
    'fixedExpenseNoteLabel': 'メモ・支払方法（任意）',
    'fixedExpenseNoteHint': '例: 自動振込',
    'fixedExpenseModeSingle': '単一金額',
    'fixedExpenseModeDetail': '細目に分ける',
    'fixedExpenseDetailModeHint': '細目を追加すると、親項目の合計が自動計算されます。',
    'fixedExpenseItemNameHint': '例: 携帯料金',
    'fixedExpenseItemNoteHint': '例: カード自動払い',
    'fixedExpenseNameRequired': '項目名を入力してください。',
    'fixedExpenseAmountRequired': '0より大きい金額を入力してください。',
    'fixedExpenseDeleteTitle': '固定費を削除',
    'fixedExpenseDeleteConfirm': '「{name}」を削除しますか？',
    'fixedExpenseDeleteItemConfirm': '細目「{name}」を削除しますか？',
    'allowanceSettingsTitle': 'おこづかい設定',
    'allowanceModeMonthly': '月別設定',
    'allowanceModeCustomPeriod': '期間を指定',
    'prevMonthTooltip': '前の月',
    'nextMonthTooltip': '次の月',
    'yearMonthLabel': '{year}年{month}月',
    'monthAllowanceOverrideHint': 'この月だけ個別設定',
    'monthAllowanceDefaultHint': '基本の月額おこづかいを使用中',
    'defaultAllowanceLabel': '基本の月額おこづかい',
    'defaultAllowanceHint': '未設定の月に適用',
    'defaultAllowanceHintValue': '基本: ₩{amount}',
    'resetToDefaultAllowance': '基本値に戻す',
    'monthlyAllowanceChipsTitle': '設定した月',
    'monthlyModeDescription': '月を移動しながら、その月のおこづかいを個別に設定できます。空欄または基本値に戻すと基本の月額おこづかいを使います。',
    'customPeriodModeDescription': '開始日から終了日までの個人・おこづかい支出を、この期間のおこづかいから差し引きます。',
    'startDateLabel': '開始日',
    'endDateLabel': '終了日',
    'selectDateHint': '日付を選択',
    'customPeriodRangeLabel': '選択した期間',
    'customPeriodAllowanceLabel': 'この期間のおこづかい',
    'customPeriodAllowanceHint': '空欄なら開始日の月のおこづかいを使用します。',
    'customPeriodEndBeforeStart': '終了日は開始日以降にしてください。',
    'customPeriodIncomplete': '開始日と終了日を両方選択してください。',
    'allowanceUsedSummaryMonth': '使用率 {percent}% · {month} のおこづかい支出 ₩{spent}',
    'allowanceUsedSummaryPeriod': '使用率 {percent}% · 期間のおこづかい支出 ₩{spent}',
    'customPeriodFallbackAllowanceNote': '期間のおこづかいが空欄のため {month} のおこづかいを使用します。',

    // レシート財布 Pro（月額）・VIP 無料利用
    'proTitle': 'レシート財布 Pro',
    'proSubtitleFree': '広告なしで使う · 月額 ¥300',
    'proSubtitleActive': '購読中 · 広告なし',
    'proPriceFallback': '月額 ¥300',
    'proStorePriceLabel': 'ストア価格',
    'proVipBadge': 'VIP 無料利用中',
    'proBenefitsTitle': 'Pro の特典',
    'proBenefitNoAds': 'すべての広告を削除 · 下部バナー、Excel保存前の全画面広告、リワード広告',
    'proBenefitAiScan': '広告を見ずにAI精密読み取りをすぐ実行 · 1〜5枚の一括も対象',
    'proBenefitSave': '広告なしでレシート保存と統計を確認',
    'proSubscribe': '購読する',
    'proRestore': '購入を復元',
    'proStoreUnavailable': 'リリース後、Google Play で決済できます。',
    'proSubscribePending': 'Google Play で決済を確認しています。完了すると広告が消えます。',
    'proSubscribeCanceled': '購読をキャンセルしました。決済されていません。',
    'proSubscribeFailed': '決済を開始できませんでした。しばらくしてからもう一度お試しください。',
    'proAlreadyActive': '現在、広告なしで利用中です。',
    'proRestoreNone': '復元する購入がありません。',
    'proRestoreDone': '購入を復元しました。広告なしで利用できます。',
    'proVipBenefit': 'VIP 無料利用者として登録されているため、すべての広告なしでAI精密読み取りをすぐに使えます。',
  };

  static const Map<AppLanguage, Map<String, String>> _tables = {
    AppLanguage.ko: _ko,
    AppLanguage.en: _en,
    AppLanguage.ja: _ja,
  };

  /// 테스트에서 언어별 사전 전체를 확인할 때 쓴다.
  @visibleForTesting
  static Map<String, String> tableFor(AppLanguage language) => _tables[language]!;

  /// 문구를 꺼낸다. `{name}` 자리표시자는 [args]로 바꾼다.
  String tr(String key, [Map<String, Object>? args]) {
    final table = _tables[language] ?? _ko;
    var text = table[key] ?? _ko[key] ?? key;
    if (args != null && args.isNotEmpty) {
      args.forEach((name, value) {
        text = text.replaceAll('{$name}', '$value');
      });
    }
    return text;
  }

  /// `strings['key']` 형태의 짧은 접근자.
  String operator [](String key) => tr(key);

  /// 사전에 키가 있는지 확인한다.
  bool has(String key) => _tables[language]?.containsKey(key) ?? false;

  /// 연도 드롭다운 표시(`2026년` / `2026` / `2026年`).
  String yearLabel(int year) => tr('statsYearOption', {'y': year});

  /// 월 드롭다운 표시(`12월` / `12` / `12月`).
  String monthLabel(int month) => tr('statsMonthOption', {'m': month});

  /// 통계 상단 합계 제목(`2026년 12월 총지출` 등).
  String statsTotalHeading(int year, int month) {
    final period = switch (language) {
      AppLanguage.ko => month == 0 ? '$year년 전체' : '$year년 $month월',
      AppLanguage.en => month == 0 ? '$year · All' : '$year · Month $month',
      AppLanguage.ja => month == 0 ? '$year年 全体' : '$year年 $month月',
    };
    return tr('statsTotalHeading', {'period': period});
  }

  /// 지원 언어 전체의 키가 모두 같은지 확인한다(테스트용).
  @visibleForTesting
  static bool get tablesHaveSameKeys {
    final koKeys = _ko.keys.toSet();
    return _en.keys.toSet().difference(koKeys).isEmpty &&
        koKeys.difference(_en.keys.toSet()).isEmpty &&
        _ja.keys.toSet().difference(koKeys).isEmpty &&
        koKeys.difference(_ja.keys.toSet()).isEmpty;
  }
}
