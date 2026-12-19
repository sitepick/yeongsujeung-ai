# 영수증 AI 프로젝트

## 프로젝트 목적
개인 소비자와 개인사업자가 영수증을 촬영하고, 개인/회사 지출로 구분하여 지출 내역과 영수증 사진을 계정별 클라우드에 보관하는 Android 앱입니다.

## 현재 소스에 구현된 기능
- Flutter 기반 Android 앱 골격
- 이메일 회원가입 및 로그인 (Supabase Auth)
- 개인 지출 / 회사 지출 구분
- 카메라 촬영 및 갤러리 사진 선택
- Google ML Kit 한국어 OCR
- 날짜·금액·상호명 규칙 기반 1차 추출
- 고정 8종 지출 종류(식비 / 간식·카페 / 교통 / 생활용품 / 건강·의약 / 주거·공과금 / 업무·소모품 / 기타) 규칙 기반 추천 · 화면에서 8개 고정 칩으로만 선택(자유 입력 없음)
- 품목(선택 입력, 여러 품목은 맨 앞 1개 + `등` 표기) · 통계·합계·엑셀 집계는 지출 종류 기준
- 한국어 · English · 日本語 3개 언어 지원(첫 실행 시 기기 언어 자동 판정, 그 외 English 폴백, 설정 맨 위 `언어 / Language` 바텀시트에서 즉시 전환·저장)
- 사진 선택 시 온디바이스 `빠른 판독`(무료) 자동 실행 + `AI 정밀 판독` 버튼(Gemini 정밀 판독)
- AI 정밀 판독: 버튼을 누르면 확인 창이 뜨고, 보상형 광고를 끝까지 1회 시청하면 현재 선택한 영수증(1~5장)을 바로 Gemini로 정밀 판독(횟수 충전·차감 없음)
- 사진을 한 번에 **1~5장** 골라 일괄 판독·일괄 저장: 2장 이상이면 카드 목록으로 바뀌고, 무료 빠른 판독은 광고 없이, AI 정밀 판독은 광고 1회 완주 후 선택한 사진 전체를 판독
- AdMob 보상형 광고 + 내비게이션 바 위 배너 광고(릴리즈 빌드는 실제 AdMob ID, 디버그·프로파일 빌드는 Google 공식 테스트 ID 자동 분기)
- 판독 결과를 사용자가 수정한 뒤 저장(품목·사용 장소는 선택 입력이라 비워도 저장 가능, 사용 월/일·금액은 필수)
- 회사 지출에만 실제 사용 장소와 비고 입력
- 지출 내역 기간 필터(이번 달 / 지난달 / 전체 / 직접 선택), 저장한 날짜가 이번 달이 아니면 내역 탭의 '전체' 또는 해당 월에서 확인하라는 안내
- 내역·최근 지출에서 수정 아이콘을 눌러 상세(수정·삭제·영수증 사진 전체 보기)로 이동, 엑셀(.xlsx) 저장
- 영수증 인쇄 상호명(merchant_name)과 실제 사용 장소(place)를 별도 저장
- Supabase DB 및 비공개 Storage 설계
- 홈 / 내역 / 통계 / 설정 화면의 기초 구현

## 아직 구현 또는 검증되지 않은 항목
- 실제 Supabase 프로젝트 연결 및 RLS/Storage 정책 검증
- Android 실기기 빌드와 설치 검증
- 카드전표/일반 영수증별 OCR 정확도 검증 및 파서 개선
- 기간별 통계·개인·회사 구분 통계 개선
- 중복 영수증 감지
- 개인정보 처리방침, 계정/데이터 삭제 기능, Play Store 출시 준비

`빠른 판독`은 기기 내 ML Kit OCR + 규칙 기반 추천(무료, 광고 없음)이고, `AI 정밀 판독`은 확인 창에서 보상형 광고를 끝까지 시청하면 선택한 영수증 사진(1~5장)을 Supabase Edge Function(`analyze-receipt`)을 통해 Gemini API로 바로 정밀 판독합니다. 판독 전에 광고를 닫거나 불러오지 못하면 판독하지 않고 안내합니다.

## 개발 환경
- Flutter SDK (프로젝트 환경: Dart >=3.3.0 <4.0.0)
- Android Studio 또는 Android SDK
- Supabase 프로젝트
- Android 실기기 또는 에뮬레이터

## 로컬 실행
1. Flutter SDK와 Android SDK 설치
2. 프로젝트 폴더에서 `flutter pub get`
3. Supabase SQL Editor에서 `supabase/schema.sql` 실행 (신규 프로젝트에서 1회)
4. Supabase Authentication에서 이메일 로그인을 활성화
5. 앱 실행:

```bash
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_OR_PUBLISHABLE_KEY
```

앱에는 공개용 anon/publishable key만 사용합니다. `service_role` 키는 앱 코드, APK, Git 저장소, 채팅에 넣지 마세요.

## 다음 개발 순서 (우선순위)
1. Supabase 프로젝트 생성/연결 및 Android 디버그 빌드
2. 실제 스마트폰에서 사진 촬영 → OCR → 판독값 수정 → 클라우드 저장
3. 저장 후 앱 재실행/로그아웃 후 재로그인하여 데이터 유지 확인
4. OCR 날짜·금액·상호명 파서 개선 및 입력 UX 수정
5. 지출 상세 수정/삭제 및 영수증 이미지 조회/삭제
6. 월별 필터·통계 및 Excel 내보내기
7. 실제 AI API 연결 (서버 Edge Function 사용, API 키는 서버 Secret에만 보관)
8. APK 릴리스 빌드, 실기기 테스트, 개인정보/스토어 준비

## 데이터 필드
`expenses`:
- `expense_type`: personal / company
- `used_on`: 사용일 (YYYY-MM-DD)
- `amount`: 금액
- `merchant_name`: 영수증에 인쇄된 상호명
- `purpose`: 품목(선택 입력, 비어 있으면 빈 문자열)
- `place`: 회사 지출의 실제 업무 현장/거래처
- `memo`: 회사 지출 비고
- `category`: food / snack / transport / living / health / housing / supplies / other
- `category_source`: 자동 추천/수기 구분
- `is_confirmed`: 사용자가 확인했는지 여부

`receipts`:
- `image_path`: Storage 객체 경로
- `ocr_text`: OCR 원문
- `ocr_status`: OCR 처리 상태

## 알려진 점검 필요 항목
- 입력창은 `TextEditingController` 기반으로 바뀌어 OCR 판독 결과가 즉시 반영됩니다.
- 날짜·금액·상호명 추출은 `lib/receipt_parser.dart`로 분리했습니다. 사업자번호·전화번호·카드번호·승인번호를 제외하고 금액 키워드(`합계`, `결제금액`, `총액`, `승인금액`, `받을금액` 등)를 우선 선택하며, 상호명은 영수증/고객용/매출전표/신용승인/TEL/날짜 줄을 건너뛰고 고릅니다. 실제 영수증 다양성에 따른 정확도 검증은 계속 필요합니다.
- `schema.sql` 정책 생성문은 동일 SQL을 반복 실행할 때 이미 존재하는 정책 이름으로 오류가 날 수 있습니다. 최초 신규 프로젝트에 실행하거나, 재실행 전 기존 정책을 확인하세요.
- `analyze-receipt` Edge Function은 `GEMINI_API_KEY` Secret을 사용해 Gemini API를 호출합니다(`x-goog-api-key` 헤더). 2026-12 현재 `gemini-2.5-flash`는 신규 키에 제공되지 않아 `gemini-3.5-flash-lite`를 기본으로, 실패 시 `gemini-flash-latest`로 재시도합니다.
- AdMob ID는 빌드 모드에 따라 자동 분기됩니다. `lib/ad_service.dart`의 `kAdMobBannerUnitId`·`kAdMobRewardedUnitId`는 `kReleaseMode`일 때만 실제 광고 단위 ID(`ca-app-pub-1498809733418152/1364965125`, `ca-app-pub-1498809733418152/6255852237`)를 쓰고, 디버그·프로파일 빌드와 `flutter test`에서는 Google 공식 테스트 ID를 씁니다. App ID(`AndroidManifest.xml`의 `${admobApplicationId}`)도 `android/app/build.gradle.kts`의 `manifestPlaceholders`로 debug/profile은 테스트 App ID, release는 실제 App ID(`ca-app-pub-1498809733418152~6210097693`)로 나뉩니다. 디버그 빌드에서 실제 광고를 누르면 부정 클릭으로 AdMob 계정이 정지될 수 있으니 테스트 ID 분기를 되돌리지 마세요.
- 현재 프로젝트의 앱 버전은 개발 초기 버전 `0.1.0+1`입니다.

## APK 관련
이 패키지는 Flutter 소스 프로젝트입니다. APK가 포함되어 있지 않습니다.

GitHub Actions의 `.github/workflows/build-apk.yml` 워크플로가 `main` 푸시 또는 수동 실행(`workflow_dispatch`) 시 Android 프로젝트 골격을 생성하고, 권한/minSdk를 패치한 뒤 `flutter analyze`, `flutter test`, `flutter build apk --debug`를 실행하고 `receipt-ai-debug-apk` 아티팩트로 APK를 업로드합니다.
- 저장소 Secrets에 `SUPABASE_URL`, `SUPABASE_ANON_KEY`(공개용 publishable/anon 키)를 등록하면 APK에 연결 정보가 포함됩니다. `service_role` 키는 절대 넣지 않습니다.
- 덮어쓰기 업데이트용 고정 서명 키: 저장소 Secrets에 `ANDROID_KEYSTORE_BASE64`(PKCS12 키스토어 base64), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`를 등록하면 워크플로가 매 실행마다 같은 키로 debug APK를 서명합니다(CI에서만 `android/keystore/`와 `android/key.properties`를 만들며 저장소에는 커밋하지 않음). 빌드 뒤 `Verify fixed APK signature` 단계에서 인증서 SHA-256을 대조하고, `versionCode`는 `1000 + github.run_number`로 자동 증가합니다. Secrets가 없으면 예전처럼 임시 debug 키로 빌드되며 이 경우 업데이트 시 재설치가 필요합니다.
- 실기기 설치 후 로그인·촬영·저장·재로그인 복원 검증은 아직 필요합니다.
