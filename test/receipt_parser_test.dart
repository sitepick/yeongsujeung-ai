import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/receipt_parser.dart';

void main() {
  group('parseUsedOn', () {
    test('날짜 구분자가 점/하이픈/한글인 경우를 모두 읽는다', () {
      expect(parseUsedOn('영수증\n2026.12.18 15:30'), '2026-12-18');
      expect(parseUsedOn('거래일 2026-01-05'), '2026-01-05');
      expect(parseUsedOn('2026년 3월 7일'), '2026-03-07');
    });

    test('날짜가 없으면 null', () {
      expect(parseUsedOn('영수증\n합계 15,000원'), isNull);
    });
  });

  group('parseAmount', () {
    test('합계 키워드 주변 금액을 선택한다', () {
      const text = '''
      김밥천국
      사업자번호 123-45-67890
      TEL 051-123-4567
      김밥 4,000
      라면 4,500
      합계 8,500원
      승인번호 12345678
      ''';
      expect(parseAmount(text), 8500);
    });

    test('결제금액/총액/승인금액/받을금액 키워드를 인식한다', () {
      expect(parseAmount('과세물품가액 9,000\n부가세 900\n결제금액 9,900'), 9900);
      expect(parseAmount('총액 12,000'), 12000);
      expect(parseAmount('승인금액 : 23,500'), 23500);
      expect(parseAmount('받을금액 7,800'), 7800);
    });

    test('키워드만 있는 줄이면 다음 줄 금액을 읽는다', () {
      expect(parseAmount('합계\n15,000 원'), 15000);
    });

    test('사업자번호·전화번호·카드번호·승인번호는 금액에서 제외한다', () {
      const text = '''
      영수증
      사업자번호 123-45-67890
      TEL 010-1234-5678
      카드번호 1234-5678-1234-5678
      승인번호 98765432
      2026-12-18 15:30
      커피 4,500원
      ''';
      expect(parseAmount(text), 4500);
    });

    test('키워드가 없으면 원 표시 숫자, 그다음 쉼표 금액, 그다음 합리적 범위를 쓴다', () {
      expect(parseAmount('아메리카노 4,500원\n케이크 6,000원'), 6000);
      expect(parseAmount('아메리카노 4,500\n케이크 6,000'), 6000);
      expect(parseAmount('아메리카노 4500'), 4500);
    });

    test('금액 후보가 없으면 null', () {
      expect(parseAmount('영수증\n감사합니다'), isNull);
    });
  });

  group('parseMerchant', () {
    test('영수증/고객용/매출전표/신용승인/TEL/날짜 줄을 건너뛴다', () {
      const text = '''
      영수증 (고객용)
      2026-12-18 15:30
      매출전표
      신용승인
      TEL 051-123-4567
      사업자번호 123-45-67890
      부산 김밥천국
      김밥 4,000
      합계 8,500
      ''';
      expect(parseMerchant(text), '부산 김밥천국');
    });

    test('기호/숫자만 있는 줄은 상호명으로 쓰지 않는다', () {
      const text = '''
      --------------------
      * 2026.12.18 *
      ㈜좋은마트
      ''';
      expect(parseMerchant(text), '㈜좋은마트');
    });

    test('후보가 없으면 null', () {
      expect(parseMerchant('영수증\nTEL 051-123-4567'), isNull);
    });
  });

  group('reconstructReceiptText', () {
    test('2단 레이아웃의 좌우 라인을 같은 가로줄로 합쳐 복원한다', () {
      final boxes = [
        OcrLineBox('판매금액 16,364원', 10, 200, 180, 228),
        OcrLineBox('부가세 1,636원', 210, 202, 320, 230),
        OcrLineBox('알콩달콩순두부', 10, 80, 170, 110),
        OcrLineBox('Tel:051 831 6664', 220, 82, 400, 108),
        OcrLineBox('합계: 18,000원', 10, 240, 200, 270),
      ];
      expect(
        reconstructReceiptText(boxes),
        '알콩달콩순두부 Tel:051 831 6664\n판매금액 16,364원 부가세 1,636원\n합계: 18,000원',
      );
    });

    test('줄이 없으면 빈 문자열을 돌려준다', () {
      expect(reconstructReceiptText([]), '');
      expect(reconstructReceiptText([OcrLineBox('   ', 0, 0, 10, 10)]), '');
    });
  });

  group('실기기 실패 사례 재현', () {
    final boxes = [
      OcrLineBox('알콩달콩순두부', 120, 140, 360, 176),
      OcrLineBox('Tel:051 831 6664', 580, 142, 860, 174),
      OcrLineBox('사업자NO: 453-09-01088', 120, 300, 480, 330),
      OcrLineBox('판매금액 16,364원', 120, 520, 380, 550),
      OcrLineBox('부가세 1,636원', 520, 522, 740, 552),
      OcrLineBox('합계: 18,000원', 120, 600, 420, 632),
      OcrLineBox('(KB20***960) IC신용승인 마댕점용]', 120, 760, 700, 790),
    ];

    test('2단 좌표에서 상호·금액·분류를 정확히 읽는다', () {
      final text = reconstructReceiptText(boxes);
      expect(parseMerchant(text), '알콩달콩순두부');
      expect(parseAmount(text), 18000);
      expect(suggestCategory(text), 'food');
    });

    test('카드 전표 노이즈 줄은 상호명으로 쓰지 않는다', () {
      expect(parseMerchant('(KB20***960) IC신용승인 마댕점용]'), isNull);
    });
  });

  group('parseMerchant 앵커·전화번호 정리', () {
    test('사업자NO 줄 바로 위 줄을 상호명으로 우선 선택한다', () {
      const text = '2026-12-18 15:30\n매출전표\n알콩달콩순두부\n사업자NO: 453-09-01088\n판매금액 16,364원\n합계: 18,000원';
      expect(parseMerchant(text), '알콩달콩순두부');
    });

    test('상호명 뒤에 붙은 Tel·전화번호를 잘라낸다', () {
      expect(parseMerchant('알콩달콩순두부 Tel:051 831 6664\n사업자NO: 453-09-01088'), '알콩달콩순두부');
      expect(parseMerchant('알콩달콩순두부 051-831-6664\n사업자NO: 453-09-01088'), '알콩달콩순두부');
      expect(parseMerchant('알콩달콩순두부\nTEL 02-123-4567\n사업자번호 453-09-01088'), '알콩달콩순두부');
    });
  });

  group('parseAmount 합계·소계 구분', () {
    test('판매금액·부가세보다 합계 금액을 우선 선택한다', () {
      const text = '알콩달콩순두부\n판매금액 16,364원 부가세 1,636원\n합계: 18,000원';
      expect(parseAmount(text), 18000);
    });

    test('합계가 없을 때만 판매금액·부가세 소계를 후순위로 본다', () {
      expect(parseAmount('판매금액 16,364원\n부가세 1,636원'), 16364);
    });

    test('쉼표 없는 소액 조각이 명확한 금액보다 우선되지 않는다', () {
      expect(parseAmount('알콩달콩순두부\n364\n18,000원'), 18000);
      expect(parseAmount('알콩달콩순두부\n364원\n18,000원'), 18000);
      expect(parseAmount('합계 18,000원\nIC신용승인 (KB20***960) 364'), 18000);
    });
  });

  group('suggestCategory', () {
    test('키워드로 지출 종류를 추천한다', () {
      expect(suggestCategory('SK주유소 휘발유'), 'transport');
      expect(suggestCategory('공영주차장'), 'transport');
      expect(suggestCategory('김밥천국 식당'), 'food');
      expect(suggestCategory('GS25 편의점'), 'snack');
      expect(suggestCategory('문구점'), 'supplies');
    });

    test('한국 영수증 실무 키워드로 세부 추천한다', () {
      expect(suggestCategory('GS칼텍스 셀프주유소 경유'), 'transport');
      expect(suggestCategory('전기차 급속충전 요금'), 'transport');
      expect(suggestCategory('하이패스 통행료'), 'transport');
      expect(suggestCategory('주차타워 2시간'), 'transport');
      expect(suggestCategory('배달의민족 치킨'), 'food');
      expect(suggestCategory('스타벅스 카페 아메리카노'), 'snack');
      expect(suggestCategory('CU 편의점 도시락'), 'snack');
      expect(suggestCategory('이마트24 생수 과자'), 'snack');
      expect(suggestCategory('다이소 생활용품'), 'living');
      expect(suggestCategory('전기 자재 철물'), 'supplies');
    });

    test('한국 음식점 상호·메뉴 단어를 식대로 분류한다', () {
      expect(suggestCategory('알콩달콩순두부'), 'food');
      expect(suggestCategory('부산 해장국'), 'food');
      expect(suggestCategory('원조 감자탕'), 'food');
      expect(suggestCategory('동래 칼국수'), 'food');
      expect(suggestCategory('중화반점'), 'food');
      expect(suggestCategory('홍콩반점'), 'food');
      expect(suggestCategory('족발보쌈'), 'food');
      expect(suggestCategory('한우곱창'), 'food');
      expect(suggestCategory('샤브샤브'), 'food');
      expect(suggestCategory('김치찌개'), 'food');
      expect(suggestCategory('돼지국밥'), 'food');
      expect(suggestCategory('시원한냉면'), 'food');
      expect(suggestCategory('옛날짬뽕'), 'food');
      expect(suggestCategory('시골밥상 백반정식'), 'food');
    });

    test('편의점 브랜드와 커피·카페는 간식으로 분류한다', () {
      expect(suggestCategory('CU 녹산공단점'), 'snack');
      expect(suggestCategory('GS25'), 'snack');
      expect(suggestCategory('세븐일레븐 부산점'), 'snack');
      expect(suggestCategory('이마트24'), 'snack');
      expect(suggestCategory('미니스톱'), 'snack');
      expect(suggestCategory('ICE아메리카노 HOT카페라떼'), 'snack');
      expect(suggestCategory('컴포즈커피 녹산공단점'), 'snack');
      expect(suggestCategory('에스프레소 라떼'), 'snack');
    });
  });

  group('실사례 5종 (2026-12-19 실기기 영수증)', () {
    test('1. 알콩달콩순두부: 승인NO를 금액으로 잡지 않고 26/12/01을 2026-12-01로 읽는다', () {
      const text = '''
(KB20***960) IC신용승인 [가맹점용]
하나체크카드 26/12/01 12:56:44 일시불
9440-8190-****-560* 전자매입전표
판매금액: 16, 364원 부가세: 1, 636원
합계 : 18, 000원
승인N0: 22104987 매입사명: 하나카드*
알콩달콩순두부 Tel:051 831 6664
사업자NO: 453-09-01088 안양희
가맹점NO: 00995367877 JT-350 01.16
부산 강서구 녹산산단335로 24-8 113호
쉽고편한 YESKEY 금융인증''';
      expect(parseUsedOn(text), '2026-12-01');
      expect(parseAmount(text), 18000);
      expect(parseMerchant(text), '알콩달콩순두부');
      expect(suggestCategory(text), 'food');
    });

    test('1-2. 승인NO·가맹점NO·전표NO·거래번호·단말기·사업자NO의 7자리 이상 숫자는 금액에서 제외한다', () {
      expect(parseAmount('합계 : 18, 000원\n승인NO: 22104987 매입사명: 하나카드*'), 18000);
      expect(parseAmount('합계 : 18, 000원\n승인N0: 22104987'), 18000);
      expect(parseAmount('승인번호 22104987\n합계금액 10,500'), 10500);
      expect(parseAmount('가맹점NO 00995367877\n합계 18,000원'), 18000);
      expect(parseAmount('전표NO: 22104987\n합계 18,000원'), 18000);
      expect(parseAmount('거래번호 12345678\n합계 18,000원'), 18000);
      expect(parseAmount('단말기 98765432\n합계 18,000원'), 18000);
      expect(parseAmount('사업자NO 4530901088\n합계 18,000원'), 18000);
      // '승인금액' 전체 키워드는 허용한다.
      expect(parseAmount('승인금액 22104987'), 22104987);
      expect(parseAmount('승인금액 : 23,500'), 23500);
    });

    test('2. 토모니라멘: 쉼표 주변 공백을 붙여 10,500을 읽고 [매장명] 접두사를 뗀다', () {
      const text = '''
[영수증]
[매장명] 토모니라멘
[사업자] 175-43-01256
[주 소] 부산 강서구 녹산산단335로 24-8 (송정동)
1층 116호
[대표자] 곽소미  [TEL] 010-5807-9544
[발행일] 2026-12-03 11:50:28  교환번호 0008
[영수증] 20261203-02-0006
상 품 명    단 가  수 량    금 액
키라이(매운)돈코츠
000020    10, 500   1    10, 500
합 계 금 액    10, 500
*** 신용승인정보(고객용) [1] ***
카 드 종 류: 하나체크카드
카 드 번 호: 9440-81**-****-****
할 부 개 월: 일시불
판 매 금 액: 9, 546
부   가   세: 954
승 인 금 액: 10, 500
승 인 번 호: 13186086
승 인 일 시: 2026-12-03 11:50:28
가 맹 점 번 호: 00917280308
고 객 서 명 란 : 무서명거래''';
      expect(parseUsedOn(text), '2026-12-03');
      expect(parseAmount(text), 10500);
      expect(parseMerchant(text), '토모니라멘');
      expect(suggestCategory(text), 'food');
    });

    test('2-2. [매장명]·매장명:·상호:·상호명: 접두사를 제거한다', () {
      expect(parseMerchant('[매장명] 토모니라멘\n사업자번호 175-43-01256'), '토모니라멘');
      expect(parseMerchant('매장명: 토모니라멘\n사업자번호 175-43-01256'), '토모니라멘');
      expect(parseMerchant('상호: 토모니라멘\n사업자번호 175-43-01256'), '토모니라멘');
      expect(parseMerchant('상호명: 토모니라멘\n사업자번호 175-43-01256'), '토모니라멘');
      expect(parseAmount('합계금액 10 , 500'), 10500);
      expect(parseAmount('총구매액 3, 600'), 3600);
    });

    test('3. CU 녹산공단점: 총구매액·총결제금액을 읽고 대표자 이름 대신 사업자등록번호 윗줄을 상호로 쓴다', () {
      const text = '''
CU Again
******* 최근영수증발행인쇄 *******
CU 녹산공단점
사업자등록번호:6181940111
부산광역시 강서구 녹산산단335로 24-8, 101호(송정동)
송부근 TEL:0518322272
정부 방침으로 교환/환불 시 영수증 지참하셔야 합니다.(결제카드 지참)
30일 내 구매 점포 방문
*식품선도유지상품 및 일부품목제외
32419  2026-12-01(화)  POS-01
스벅)더블샷캔200ml   2   3, 600
총 구 매 액        2   3, 600
과세물품가액         3, 273
부 가 세           327
*결 제 금 액        3, 600
신 용 카 드         3, 600
********** 신용카드 **********
카드번호: 9440-8190-****-560*
카드회사: 024   하나SK체크
할부개월: 00   승인번호: 15106881
결제금액:         3, 600''';
      expect(parseUsedOn(text), '2026-12-01');
      expect(parseAmount(text), 3600);
      expect(parseMerchant(text), 'CU 녹산공단점');
      expect(suggestCategory(text), 'snack');
      // 대표자 인명이 Tel 왼쪽에 와도 상호명으로 쓰지 않는다.
      expect(parseMerchant('송부근 TEL:0518322272'), isNull);
      expect(parseMerchant('안양희 Tel: 051-831-6664'), isNull);
      expect(parseMerchant('곽소미 TEL 010-5807-9544'), isNull);
    });

    test('4. 마일로 녹산점: 사업자번호가 함께 있는 첫 줄에서 상호를 꺼내고 ▶ 옵션 줄을 건너뛴다', () {
      const text = '''
[영수증]
마일로 녹산점 / 279-05-02797 / 정세윤
부산 강서구 녹산산단335로 24-8 (송정동) 103호
051-111-2222 / 20261216-02-0005
2026-12-16 12:11:20
상 품 명   단 가 수 량   금 액
ICE아메리카노(T)   2,000   1   2,000
▶커피 변경없음     0   1   0
HOT카페라떼(T)   3,500   1   3,500
합 계 금 액          5,500
부가세 과세물품가액   5,001
부   가   세           499
*** 신용승인정보(고객용)[1] ***
카드종류: 하나체크
카드번호: 9440-81**-****-****
할부개월: 일시불
판매금액: 5,001
부가세: 499
승인금액: 5,500
승인번호: 13676089
승인일시: 2026-12-16 12:11:19
가맹점 번호: 00915993217''';
      expect(parseUsedOn(text), '2026-12-16');
      expect(parseAmount(text), 5500);
      expect(parseMerchant(text), '마일로 녹산점');
      expect(suggestCategory(text), 'snack');
      // ▶·►·▷·*로 시작하거나 수량/옵션 패턴인 줄은 상호명 후보에서 제외한다.
      expect(parseMerchant('▶커피 변경없음 0 1 0'), isNull);
      expect(parseMerchant('►사이즈업 0 1'), isNull);
      expect(parseMerchant('* 옵션 추가 1 1'), isNull);
    });

    test('5. 90도 누운 영수증: 세로로 긴 줄이 과반수면 좌표를 회전해 가로줄로 복원한다', () {
      // 영수증을 바로 세웠을 때의 줄과 좌표 (left, top, right, bottom)
      const upright = <List<Object>>[
        ['컴포즈커피 녹산공단점', 40.0, 20.0, 420.0, 60.0],
        ['주문 NO:22', 40.0, 80.0, 240.0, 106.0],
        ['사업자번호 : 1717800295', 40.0, 120.0, 420.0, 146.0],
        ['주소 : 부산 강서구 녹산산단335로 24-8 104호', 40.0, 160.0, 640.0, 186.0],
        ['전화번호 : 051-972-2923', 40.0, 200.0, 420.0, 226.0],
        ['거래일시 : 2026-12-07 12:28:16', 40.0, 240.0, 520.0, 266.0],
        ['공급가액 :', 40.0, 280.0, 240.0, 306.0],
        ['2,636', 560.0, 280.0, 680.0, 306.0],
        ['부가세 :', 40.0, 320.0, 200.0, 346.0],
        ['264', 590.0, 320.0, 680.0, 346.0],
        ['청구금액 :', 40.0, 360.0, 260.0, 386.0],
        ['2,900', 560.0, 360.0, 680.0, 386.0],
        ['신용카드 :', 40.0, 400.0, 300.0, 436.0],
        ['2,900', 560.0, 400.0, 680.0, 436.0],
        ['승인번호 : 36332075', 40.0, 460.0, 400.0, 486.0],
        ['정상적으로 계산되었습니다. 영수증을 지참해 주시기 바랍니다.', 40.0, 700.0, 700.0, 726.0],
      ];
      const uprightWidth = 760.0;
      const uprightHeight = 760.0;

      // 사진 속에서 시계 반대 방향으로 90도 누운 상태: 세로로 긴 줄이 된다.
      final sidewaysCcw = upright.map((row) {
        final l = row[1] as double;
        final t = row[2] as double;
        final r = row[3] as double;
        final b = row[4] as double;
        return OcrLineBox(row[0] as String, t, uprightWidth - r, b, uprightWidth - l);
      }).toList();

      // 시계 방향으로 90도 누운 상태.
      final sidewaysCw = upright.map((row) {
        final l = row[1] as double;
        final t = row[2] as double;
        final r = row[3] as double;
        final b = row[4] as double;
        return OcrLineBox(row[0] as String, uprightHeight - b, l, uprightHeight - t, r);
      }).toList();

      // 세로로 긴 줄이 과반수인지 확인한다.
      expect(
        sidewaysCcw.where((box) => box.height > box.width * 1.3).length,
        greaterThan(sidewaysCcw.length ~/ 2),
      );

      for (final boxes in [sidewaysCcw, sidewaysCw]) {
        final reconstructed = reconstructReceiptText(boxes);
        expect(reconstructed.split('\n').first, '컴포즈커피 녹산공단점');
        expect(reconstructed, contains('청구금액 : 2,900'));
        expect(parseUsedOn(reconstructed), '2026-12-07');
        expect(parseAmount(reconstructed), 2900);
        expect(parseMerchant(reconstructed), '컴포즈커피 녹산공단점');
        expect(suggestCategory(reconstructed), 'snack');
      }
    });
  });

  group('고정 8종 분류 추천', () {
    test('건강·의약 / 주거·공과금 / 생활용품 / 업무·소모품을 구분한다', () {
      expect(suggestCategory('OO약국 감기약'), 'health');
      expect(suggestCategory('김내과의원 진료비'), 'health');
      expect(suggestCategory('한국전력공사 전기요금'), 'housing');
      expect(suggestCategory('도시가스 요금'), 'housing');
      expect(suggestCategory('아파트 관리비'), 'housing');
      expect(suggestCategory('다이소 생활용품'), 'living');
      expect(suggestCategory('크리닝 세탁'), 'living');
      expect(suggestCategory('문구점 노트'), 'supplies');
      expect(suggestCategory('철물 공구'), 'supplies');
      expect(suggestCategory('전기 재료 케이블'), 'supplies');
      expect(suggestCategory('스타벅스 카페'), 'snack');
      expect(suggestCategory('알콩달콩순두부'), 'food');
      expect(suggestCategory('알수없는가맹점'), 'other');
    });
  });

  group('parseItem 품목 추출', () {
    test('품명·단가·수량·금액 줄에서 품명만 모아 쉼표로 잇는다', () {
      const text = '''
마일로 녹산점
상 품 명   단 가 수 량   금 액
ICE아메리카노(T)   2,000   1   2,000
▶커피 변경없음     0   1   0
HOT카페라떼(T)   3,500   1   3,500
합 계 금 액          5,500
''';
      expect(parseItem(text), 'ICE아메리카노(T), HOT카페라떼(T)');
    });

    test('품목 코드 줄은 바로 위 줄을 품명으로 본다', () {
      const text = '''
토모니라멘
상 품 명    단 가  수 량    금 액
키라이(매운)돈코츠
000020    10, 500   1    10, 500
합 계 금 액    10, 500
''';
      expect(parseItem(text), '키라이(매운)돈코츠');
    });

    test('금액·합계·상호 줄만 있으면 null', () {
      expect(parseItem('빠른판독매장\n2026-12-01\n9,000원'), isNull);
      expect(parseItem(''), isNull);
    });
  });
}
