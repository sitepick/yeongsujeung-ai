# Supabase 연결 안내 (초보자용)

## 1. Supabase 프로젝트 만들기
1. Supabase 대시보드에서 새 프로젝트를 생성합니다.
2. 프로젝트 이름과 데이터베이스 비밀번호를 설정합니다.
3. 프로젝트 생성이 끝날 때까지 기다립니다.

## 2. 데이터베이스 테이블 만들기
1. Supabase 프로젝트의 SQL Editor를 엽니다.
2. 이 프로젝트의 `supabase/schema.sql` 파일 내용을 엽니다.
3. SQL 전체를 복사해 SQL Editor에 붙여넣고 실행합니다.
4. Table Editor에서 `profiles`, `receipts`, `expenses` 테이블이 생성됐는지 확인합니다.
5. Storage 메뉴에서 `receipts` 버킷이 생성됐는지 확인합니다. 이 버킷은 비공개여야 합니다.

주의: schema.sql의 CREATE POLICY 문은 동일 정책이 이미 존재할 때 재실행 오류가 날 수 있습니다. 신규 프로젝트에서 최초 1회 실행하는 것을 기준으로 합니다.

## 3. 이메일 로그인과 익명(기기 자동) 로그인 켜기
1. Authentication 메뉴를 엽니다.
2. Providers에서 Email이 활성화되어 있는지 확인합니다.
   - 이메일 확인(Confirm email)이 켜져 있으면 회원가입 후 인증 메일 확인이 필요할 수 있습니다.
3. Authentication 설정에서 **Allow anonymous sign-ins**(익명 로그인 허용)를 켭니다.
   - 앱은 첫 화면 로그인 없이 익명 계정으로 바로 시작합니다. 이 설정이 꺼져 있으면 앱 첫 화면에 "기기 자동 연결 기능이 서버에서 꺼져 있습니다" 안내가 나옵니다.
4. 익명 계정에 이메일을 연결하거나 기존 계정을 불러오려면 Email 로그인이 켜져 있어야 합니다.

## 4. 앱에 넣을 연결 정보 확인
Supabase 프로젝트의 API 설정에서 다음 두 항목을 확인합니다.
- Project URL
- 공개용 anon key 또는 publishable key

이 두 값만 앱 실행 인자로 전달합니다. `service_role` 키는 절대로 앱에 넣지 않습니다.

## 5. Android 앱 실행
Flutter와 Android SDK가 설치된 컴퓨터에서 프로젝트 폴더를 엽니다.

```bash
flutter pub get
flutter analyze
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_OR_PUBLISHABLE_KEY
```

## 6. 실기기 검증 순서
1. 앱 실행 시 로그인 화면 없이 바로 홈 화면으로 진입 (기기 자동 연결 = 익명 로그인)
2. 개인 지출 영수증 촬영
3. 날짜/금액/상호명 자동 인식 결과 확인 및 수정
4. 사용 용도 입력 후 저장
5. 회사 지출 영수증 등록
6. 사용 장소에는 실제 현장/거래처를 입력하고, 비고는 선택 입력
7. 저장 후 내역 화면에서 개인/회사 데이터 구분 확인
8. 설정 > 클라우드 백업에서 이메일 연결하기(또는 기존 계정 불러오기) 후 이메일 인증이 필요하면 인증 완료
9. 로그아웃 후 다시 로그인해 데이터가 유지되는지 확인
10. Supabase Storage에서 사용자 ID 폴더 아래 영수증 파일이 저장됐는지 확인

## 7. 오류가 나면
- 앱 화면의 오류 문구를 그대로 기록합니다.
- Flutter 터미널 로그의 첫 번째 실제 오류와 stack trace를 확인합니다.
- Supabase Dashboard의 Logs에서 Auth / API / Storage 오류를 확인합니다.
- `service_role` 키나 데이터베이스 비밀번호는 채팅에 올리지 않습니다.
