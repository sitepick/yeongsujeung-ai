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
- 식대 / 간식 / 주유 / 주차 / 기타 규칙 기반 추천
- 판독 결과를 사용자가 수정한 뒤 저장
- 회사 지출에만 실제 사용 장소와 비고 입력
- 영수증 인쇄 상호명(merchant_name)과 실제 사용 장소(place)를 별도 저장
- Supabase DB 및 비공개 Storage 설계
- 홈 / 내역 / 통계 / 설정 화면의 기초 구현

## 아직 구현 또는 검증되지 않은 항목
- 실제 Supabase 프로젝트 연결 및 RLS/Storage 정책 검증
- Android 실기기 빌드와 설치 검증
- 카드전표/일반 영수증별 OCR 정확도 검증 및 파서 개선
- 외부 LLM 기반 AI 구조화/분류 API 연결
- 내역 상세 수정·삭제, 사진 미리보기·삭제
- 월별/기간별 필터와 개인·회사 구분 통계 개선
- Excel(.xlsx) 내보내기
- 중복 영수증 감지
- 개인정보 처리방침, 계정/데이터 삭제 기능, Play Store 출시 준비

현재 AI라는 표현은 실제로는 기기 내 OCR + 규칙 기반 추천을 뜻합니다. 외부 LLM API 연결은 아직 없습니다.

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
- `purpose`: 사용 용도
- `place`: 회사 지출의 실제 업무 현장/거래처
- `memo`: 회사 지출 비고
- `category`: meal / snack / fuel / parking / other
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
- `analyze-receipt` Edge Function은 템플릿이며 실제 AI 공급자 호출을 하지 않습니다.
- 현재 프로젝트의 앱 버전은 개발 초기 버전 `0.1.0+1`입니다.

## APK 관련
이 패키지는 Flutter 소스 프로젝트입니다. APK가 포함되어 있지 않습니다.

GitHub Actions의 `.github/workflows/build-apk.yml` 워크플로가 `main` 푸시 또는 수동 실행(`workflow_dispatch`) 시 Android 프로젝트 골격을 생성하고, 권한/minSdk를 패치한 뒤 `flutter analyze`, `flutter test`, `flutter build apk --debug`를 실행하고 `receipt-ai-debug-apk` 아티팩트로 APK를 업로드합니다.
- 저장소 Secrets에 `SUPABASE_URL`, `SUPABASE_ANON_KEY`(공개용 publishable/anon 키)를 등록하면 APK에 연결 정보가 포함됩니다. `service_role` 키는 절대 넣지 않습니다.
- 실기기 설치 후 로그인·촬영·저장·재로그인 복원 검증은 아직 필요합니다.
