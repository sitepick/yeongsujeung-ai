# 개발 상태표

기준: 제공받은 `yeongsujeung_ai_full_project.zip`의 소스 코드 확인 기준. Android 빌드와 실제 서버 연결은 수행되지 않았습니다.

| 항목 | 상태 | 비고 |
|---|---|---|
| Flutter 기본 앱 | 기초 구현 | `lib/main.dart` |
| 이메일 로그인/회원가입 | 구현 | Supabase 연결 필요 |
| 개인/회사 지출 선택 | 구현 | 회사 전용 입력 조건 포함 |
| 영수증 촬영/갤러리 | 구현 | image_picker |
| 한국어 OCR | 구현 | Google ML Kit |
| 날짜/금액/상호명 추출 | 개선 완료 | `lib/receipt_parser.dart` 규칙 기반 파서, 단위 테스트 12건 통과 |
| 지출 종류 추천 | 구현 | 고정 8종(식비·간식·카페·교통·생활용품·건강·의약·주거·공과금·업무·소모품·기타), 화면은 8개 고정 칩 선택 |
| 품목 표시 | 구현 | `사용 용도` → `품목`, 여러 품목은 첫 품목 + `등`(EN ` etc.`, JA ` など`), 옛 `[직접분류]` 접두어 하위 호환 |
| 다국어(한·영·일) | 구현 | `lib/app_strings.dart` 중앙 사전, 첫 실행 기기 언어 자동 판정(그 외 English), 설정 맨 위 `언어 / Language` 바텀시트 즉시 전환·저장 |
| DB 마이그레이션(8종) | 적용 완료 | `supabase/migrations/20261219_8_categories_apply.sql` / `..._rollback.sql`, `supabase/schema.sql` 갱신 |
| 사용자 확인 후 저장 | 구현 | 실제 DB 연결 테스트 필요 |
| 사진 클라우드 저장 | 구현 | Storage 연결 테스트 필요 |
| 사용자별 RLS | SQL 작성 | 실제 정책 테스트 필요 |
| 통계 | 기초 구현 | 현재 전체 누적 기준 등 제한 |
| 외부 LLM AI | 구현 | `supabase/functions/analyze-receipt` (Gemini 3.5 Flash-Lite) 배포·실호출 검증 완료 |
| AI 정밀 판독 UI | 구현 | `AI 정밀 판독` 버튼 + 결과 자동 채움 |
| AI 정밀 판독 광고 시청 후 판독 | 구현 | `AI 정밀 판독` 누르면 확인 창 → 보상형 광고 1회 완주 시 선택한 1~5장을 바로 Gemini 정밀 판독(횟수 충전·차감 없음) |
| 1~5장 일괄 선택·판독·저장 | 구현 | `pickMultiImage(limit: 5)`, 2장 이상이면 카드 목록, 빠른 판독 무료·AI 정밀 판독은 광고 완주 후 선택분 전체 판독, `N건 전체 저장` |
| AdMob 광고 | 구현 | 보상형·배너: 릴리즈 빌드만 실제 AdMob ID, 디버그·프로파일 빌드는 Google 공식 테스트 ID 자동 분기(`kReleaseMode` + `manifestPlaceholders`) |
| 내역 수정/삭제 | 구현 | 상세 화면에서 수정·삭제, 품목·사용 장소는 비워도 저장 가능 |
| 영수증 이미지 조회/삭제 | 구현 | 상세 화면 미리보기·전체 화면 확대, 삭제 시 Storage 사진 정리 |
| 기간 필터 | 구현 | 내역 화면 이번 달 / 지난달 / 전체 / 직접 선택 |
| Excel 내보내기 | 구현 | 내역 화면 `엑셀 저장`(.xlsx 공유) |
| APK 빌드 | 완료 | GitHub Actions `.github/workflows/build-apk.yml`에서 디버그 APK 자동 빌드·아티팩트 업로드 성공 |
| APK 실기기 설치 | 미검증 | 디버그 APK 설치 후 로그인/촬영/저장/재로그인 확인 필요 |

## 해결한 기술 점검 사항
1. `ReceiptEntryPage`의 날짜·금액·상호명·용도·장소·비고 입력창을 모두 `TextEditingController`로 전환했습니다. OCR 판독 직후 화면 값이 즉시 갱신되고 저장 후 초기화됩니다.
2. 금액 파서를 사업자번호·전화번호·카드번호·승인번호·날짜를 제외하고, `합계`·`결제금액`·`총액`·`승인금액`·`받을금액` 등 금액 키워드 주변을 우선 선택하도록 개선했습니다.
3. 상호명 파서가 `영수증`·`고객용`·`매출전표`·`신용승인`·`TEL`·날짜/기호 줄을 건너뛰고 상호명 후보를 고르도록 개선했습니다.
4. `analyze-receipt/index.ts`는 Gemini API(`x-goog-api-key` 헤더)를 호출하며, 2026-12 현재 `gemini-2.5-flash`가 신규 키에 제공되지 않아 `gemini-3.5-flash-lite` → `gemini-flash-latest` 순서로 재시도합니다.
5. SQL 정책은 재실행 시 중복 정책 오류가 발생할 수 있으므로 실행 이력을 확인해야 합니다.
6. AdMob ID는 빌드 모드에 따라 자동 분기합니다. `lib/ad_service.dart`는 `kReleaseMode`일 때만 실제 광고 단위 ID를 사용하고, `AndroidManifest.xml`의 `${admobApplicationId}`는 `android/app/build.gradle.kts`의 `manifestPlaceholders`로 debug/profile=Google 테스트 App ID, release=실제 AdMob App ID로 채웁니다.

## APK 빌드 가능 조건
- Flutter SDK 설치
- Android SDK 및 빌드 도구 설치
- `flutter pub get` 성공
- `flutter analyze` 오류 해결
- Supabase URL 및 공개 키 설정
- 실기기에서 로그인/사진 업로드/저장 테스트

위 조건을 충족한 뒤 APK 빌드 및 설치 검증을 진행합니다.
