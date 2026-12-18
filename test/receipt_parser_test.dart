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
      expect(suggestCategory(text), 'meal');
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
      expect(suggestCategory('SK주유소 휘발유'), 'fuel');
      expect(suggestCategory('공영주차장'), 'parking');
      expect(suggestCategory('김밥천국 식당'), 'meal');
      expect(suggestCategory('GS25 편의점'), 'snack');
      expect(suggestCategory('문구점'), 'other');
    });

    test('한국 영수증 실무 키워드로 세부 추천한다', () {
      expect(suggestCategory('GS칼텍스 셀프주유소 경유'), 'fuel');
      expect(suggestCategory('전기차 급속충전 요금'), 'fuel');
      expect(suggestCategory('하이패스 통행료'), 'fuel');
      expect(suggestCategory('주차타워 2시간'), 'parking');
      expect(suggestCategory('배달의민족 치킨'), 'meal');
      expect(suggestCategory('스타벅스 카페 아메리카노'), 'meal');
      expect(suggestCategory('CU 편의점 도시락'), 'snack');
      expect(suggestCategory('이마트24 생수 과자'), 'snack');
      expect(suggestCategory('다이소 생활용품'), 'other');
      expect(suggestCategory('전기 자재 철물'), 'other');
    });

    test('한국 음식점 상호·메뉴 단어를 식대로 분류한다', () {
      expect(suggestCategory('알콩달콩순두부'), 'meal');
      expect(suggestCategory('부산 해장국'), 'meal');
      expect(suggestCategory('원조 감자탕'), 'meal');
      expect(suggestCategory('동래 칼국수'), 'meal');
      expect(suggestCategory('중화반점'), 'meal');
      expect(suggestCategory('홍콩반점'), 'meal');
      expect(suggestCategory('족발보쌈'), 'meal');
      expect(suggestCategory('한우곱창'), 'meal');
      expect(suggestCategory('샤브샤브'), 'meal');
      expect(suggestCategory('김치찌개'), 'meal');
      expect(suggestCategory('돼지국밥'), 'meal');
      expect(suggestCategory('시원한냉면'), 'meal');
      expect(suggestCategory('옛날짬뽕'), 'meal');
      expect(suggestCategory('시골밥상 백반정식'), 'meal');
    });
  });
}
