/// 영수증 OCR 원문에서 날짜·금액·상호명·지출 종류를 규칙 기반으로 추출하는 순수 Dart 파서.
/// Flutter 플러그인에 의존하지 않으므로 단위 테스트(test/receipt_parser_test.dart)로 검증한다.
library;

/// OCR로 인식된 글자 한 줄과 이미지 좌표(픽셀)를 담는 경량 데이터 클래스.
///
/// Google ML Kit이 2단 레이아웃 영수증을 왼쪽 블록/오른쪽 블록으로 나누어 읽어도
/// 좌표를 이용해 같은 가로줄로 다시 묶기 위해 사용한다.
class OcrLineBox {
  const OcrLineBox(this.text, this.left, this.top, this.right, this.bottom);

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get centerY => (top + bottom) / 2;
  double get height => bottom - top;
  double get width => right - left;
}

/// 좌표가 있는 OCR 줄 상자들을 실제 영수증의 가로줄 순서로 재구성해 평문으로 돌려준다.
///
/// 1. 영수증 사진이 90도 누워 있으면(세로로 긴 줄이 과반수) 좌표를 회전 변환해 바로 세운 뒤 복원한다.
/// 2. 세로 중심(centerY)이 평균 줄 높이의 0.55배 이내인 줄들을 같은 가로줄로 묶는다.
/// 3. 각 가로줄 안에서는 left 오름차순으로 정렬해 공백 1칸으로 이어 붙인다.
/// 4. 가로줄 전체는 top 오름차순으로 정렬한다.
String reconstructReceiptText(List<OcrLineBox> boxes) {
  final items = boxes.where((box) => box.text.trim().isNotEmpty).toList();
  if (items.isEmpty) return '';

  // 90도 회전된 영수증은 글자 줄이 세로로 길다(글자 높이 < 줄 길이).
  final tallCount = items.where((box) {
    final width = box.right - box.left;
    final height = box.bottom - box.top;
    return width > 0 && height > width * 1.3;
  }).length;

  if (tallCount * 2 > items.length) {
    final clockwise = _reconstructHorizontalText(
      _rotateBoxes(items, clockwise: true),
    );
    final counterClockwise = _reconstructHorizontalText(
      _rotateBoxes(items, clockwise: false),
    );
    // 두 회전 방향을 모두 복원해 보고 머리말·꼬리말 위치가 자연스러운 쪽을 고른다.
    if (_rotationReadingScore(counterClockwise) >
        _rotationReadingScore(clockwise)) {
      return counterClockwise;
    }
    return clockwise;
  }

  return _reconstructHorizontalText(items);
}

/// 90도 회전된 줄 상자의 좌표를 회전 변환한다.
/// clockwise=true이면 시계 방향으로 90도 돌린 좌표계(x' = -y, y' = x)로 옮긴다.
List<OcrLineBox> _rotateBoxes(
  List<OcrLineBox> boxes, {
  required bool clockwise,
}) {
  return boxes.map((box) {
    if (clockwise) {
      return OcrLineBox(box.text, -box.bottom, box.left, -box.top, box.right);
    }
    return OcrLineBox(box.text, box.top, -box.right, box.bottom, -box.left);
  }).toList();
}

/// 회전 복원 결과의 줄 순서가 영수증의 위→아래 흐름에 맞는지 대략 점수화한다.
///
/// 사업자번호·주문·전화 같은 머리말은 위쪽에, 교환·환불·감사 안내 같은 꼬리말은
/// 아래쪽에 있을 때 가점한다.
int _rotationReadingScore(String text) {
  final lines = text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  if (lines.isEmpty) return 0;

  final headerPattern = RegExp(
    r'영수증|매출전표|주문\s*(?:NO|번호)|사업자|가맹점|(?<![A-Za-z])(?:TEL|PHONE)(?![A-Za-z])|전화|상호|매장명|주\s*소',
    caseSensitive: false,
  );
  final footerPattern = RegExp(r'교환|환불|감사합니다|지참|바랍니다|주시기|고객센터|포인트|적립');

  var score = 0;
  for (var i = 0; i < lines.length; i++) {
    final position = lines.length == 1 ? 0.0 : i / (lines.length - 1);
    if (headerPattern.hasMatch(lines[i])) {
      score += position <= 0.5 ? 1 : -1;
    }
    if (footerPattern.hasMatch(lines[i])) {
      score += position >= 0.5 ? 1 : -1;
    }
  }
  return score;
}

/// 좌표가 가로로 놓인 줄 상자들을 실제 영수증의 가로줄 순서로 복원한다.
String _reconstructHorizontalText(List<OcrLineBox> items) {
  final heights = items.map((box) => box.height).where((h) => h > 0).toList();
  final averageHeight = heights.isEmpty
      ? 0.0
      : heights.reduce((a, b) => a + b) / heights.length;
  final tolerance = averageHeight > 0 ? averageHeight * 0.55 : 1.0;

  final sortedByCenter = [...items]
    ..sort((a, b) {
      final byCenter = a.centerY.compareTo(b.centerY);
      if (byCenter != 0) return byCenter;
      return a.left.compareTo(b.left);
    });

  final rows = <List<OcrLineBox>>[];
  var currentRow = <OcrLineBox>[];
  var currentCenter = 0.0;

  void flushRow() {
    if (currentRow.isNotEmpty) {
      rows.add(currentRow);
      currentRow = <OcrLineBox>[];
    }
  }

  for (final box in sortedByCenter) {
    if (currentRow.isEmpty) {
      currentRow = [box];
      currentCenter = box.centerY;
      continue;
    }
    if ((box.centerY - currentCenter).abs() <= tolerance) {
      currentRow.add(box);
      currentCenter =
          currentRow.map((item) => item.centerY).reduce((a, b) => a + b) /
              currentRow.length;
    } else {
      flushRow();
      currentRow = [box];
      currentCenter = box.centerY;
    }
  }
  flushRow();

  double averageTop(List<OcrLineBox> row) =>
      row.map((item) => item.top).reduce((a, b) => a + b) / row.length;

  rows.sort((a, b) => averageTop(a).compareTo(averageTop(b)));

  return rows
      .map((row) {
        row.sort((a, b) => a.left.compareTo(b.left));
        return row
            .map((item) => item.text.replaceAll(RegExp(r'\s+'), ' ').trim())
            .where((text) => text.isNotEmpty)
            .join(' ');
      })
      .where((line) => line.isNotEmpty)
      .join('\n');
}

/// OCR 원문에서 사용 날짜(YYYY-MM-DD)를 추출한다. 유효한 날짜가 없으면 null.
///
/// `2026-12-03`, `2026.12.18`, `2026년 3월 7일` 같은 4자리 연도 표기와
/// `26/12/01` 같은 2자리 연도 표기(영수증 카드 전표에 흔함)를 모두 읽는다.
String? parseUsedOn(String text) {
  final fullYear = RegExp(
    r'(?<!\d)(20\d{2})\s*[.\-/년]\s*(\d{1,2})\s*[.\-/월]\s*(\d{1,2})\s*일?(?!\d)',
  ).firstMatch(text);
  if (fullYear != null) {
    return _formatReceiptDate(
      int.tryParse(fullYear.group(1)!),
      int.tryParse(fullYear.group(2)!),
      int.tryParse(fullYear.group(3)!),
    );
  }

  // OCR 원문이 2자리 연도만 남긴 표기(예: 26/12/01 → 2026-12-01)
  final shortYear = RegExp(
    r'(?<!\d)(\d{2})\s*[.\-/]\s*(\d{1,2})\s*[.\-/]\s*(\d{1,2})\s*일?(?!\d)',
  ).firstMatch(text);
  if (shortYear == null) return null;
  final yy = int.tryParse(shortYear.group(1)!);
  if (yy == null) return null;
  return _formatReceiptDate(
    2000 + yy,
    int.tryParse(shortYear.group(2)!),
    int.tryParse(shortYear.group(3)!),
  );
}

String? _formatReceiptDate(int? year, int? month, int? day) {
  if (year == null || month == null || day == null) return null;
  if (year < 2000 || year > 2099) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

/// 합계를 가리키는 키워드. 긴 표현을 먼저 두어 '합계금액'이 '합계'로 잘리지 않게 한다.
/// '승인' 단독은 금액 키워드가 아니며 반드시 '승인금액' 전체가 있어야 한다.
const String _totalKeywordPattern =
    r'(?:합\s*계\s*금\s*액|총\s*결\s*제\s*금\s*액|총\s*구\s*매\s*액|결\s*제\s*대\s*상\s*금\s*액|최\s*종\s*결\s*제\s*금\s*액|'
    r'결\s*제\s*금\s*액|승\s*인\s*금\s*액|받\s*을\s*금\s*액|받은\s*금액|청\s*구\s*금\s*액|구\s*매\s*금\s*액|'
    r'합\s*계|총\s*액)';

/// 합계가 아니라 소계·세액·할인 등을 가리키는 키워드.
/// 이런 줄의 금액은 합계 후보에서 후순위로 밀어 `판매금액 16,364원`이 `합계 18,000원`보다 먼저 잡히지 않게 한다.
const String _subtotalKeywordPattern =
    r'(?:판\s*매\s*금\s*액|공\s*급\s*가\s*액|공\s*급\s*가|과\s*세\s*물\s*품\s*가\s*액|부\s*가\s*세|세\s*액|'
    r'할\s*인\s*금\s*액|할\s*인|봉\s*사\s*료)';

/// 승인NO·가맹점NO·전표NO·거래번호·단말기·사업자NO·NO: 등 금액이 아닌 식별 번호 라벨.
/// OCR이 O를 0으로 읽는 경우(승인N0 등)까지 포함한다.
final RegExp _identifierLabelPattern = RegExp(
  r'(?:승\s*인|가\s*맹\s*점?|전\s*표|거\s*래|주\s*문|단\s*말\s*기|사\s*업\s*자)\s*'
  r'(?:번\s*호|N\s*[O0o]\s*\.?|＃|#)|(?<![A-Za-z])N\s*[O0o]\s*[:：]',
  caseSensitive: false,
);

/// ML Kit가 쉼표 주변에 공백을 넣어 읽은 금액(`10, 500`, `3 ,600`)을 `10,500`처럼 붙인다.
String _normalizeAmountSpacing(String text) {
  var result = text;
  final spacedComma = RegExp(r'(?<=\d)\s*,\s*(?=\d{3}(?!\d))');
  for (var i = 0; i < 4; i++) {
    final next = result.replaceAllMapped(spacedComma, (_) => ',');
    if (next == result) break;
    result = next;
  }
  return result;
}

/// 사업자번호·전화번호·카드번호·승인번호처럼 금액이 아닌 숫자 토막을 지운다.
String _stripNonAmountTokens(String line) {
  final hadIdentifierLabel = _identifierLabelPattern.hasMatch(line);
  final result = line
      // 사업자등록번호 xxx-xx-xxxxx
      .replaceAll(RegExp(r'\d{3}\s*[-–]\s*\d{2}\s*[-–]\s*\d{5}'), ' ')
      // 카드번호 xxxx-xxxx-xxxx-xxxx
      .replaceAll(RegExp(r'\d{4}\s*[-–]\s*\d{4}\s*[-–]\s*\d{4}\s*[-–]\s*\d{4}'), ' ')
      // 전화번호 02-123-4567, 010-1234-5678, 051-123-4567
      .replaceAll(RegExp(r'(?:0\d{1,2}|1[5-9]\d{2})\s*[-–]\s*\d{3,4}\s*[-–]\s*\d{4}'), ' ')
      // 공백으로 구분된 전화번호 051 831 6664, 02 123 4567
      .replaceAll(RegExp(r'(?<!\d)0\d{1,2}\s+\d{3,4}\s+\d{4}(?!\d)'), ' ')
      // 대표전화 1588-0000, 1544-0000
      .replaceAll(RegExp(r'(?<!\d)1[5-9]\d{2}\s*[-–]\s*\d{4}(?!\d)'), ' ')
      // 마스킹된 카드·승인 번호 (예: KB20***960, 51**-****-****-1234)
      .replaceAll(RegExp(r'[A-Za-z0-9]*\*[A-Za-z0-9*\-]*'), ' ')
      // 숫자만 이어 붙은 카드번호(13~19자리)
      .replaceAll(RegExp(r'(?<!\d)\d{13,19}(?!\d)'), ' ')
      // 사업자번호·법인번호·생년월일 라벨이 붙은 숫자 (사업자NO 포함)
      .replaceAll(
        RegExp(
          r'(?:사\s*업\s*자|법\s*인|생년월일|주민)\s*(?:등\s*록\s*)?(?:번\s*호|N\s*[O0o]\s*\.?|＃|#)\s*[:：]?\s*\d[\d\-–*]*',
          caseSensitive: false,
        ),
        ' ',
      )
      // 전화·팩스 라벨이 붙은 숫자
      .replaceAll(
        RegExp(
          r'(?:TEL|PHONE|전화|휴대폰|연락처|FAX|팩스)\s*[.:：]?\s*\d[\d\-–]*',
          caseSensitive: false,
        ),
        ' ',
      )
      // 승인번호·전표번호·거래번호·단말기번호·가맹점NO 등 '번호/NO' 라벨이 붙은 식별 번호
      .replaceAll(
        RegExp(
          r'(?:승\s*인|전\s*표|거\s*래|주\s*문|가\s*맹\s*점?|단\s*말\s*기|카\s*드|회\s*원|포\s*인\s*트|적\s*립|바\s*코\s*드)\s*'
          r'(?:번\s*호|N\s*[O0o]\s*\.?|＃|#)\s*[:：]?\s*\d[\d\-–*]*',
          caseSensitive: false,
        ),
        ' ',
      )
      // '번호' 라벨 없이 이어진 식별 번호 (예: 승인 12345678, 단말기 98765432)
      .replaceAll(
        RegExp(
          r'(?:승\s*인|전\s*표|거\s*래|주\s*문|가\s*맹\s*점?|단\s*말\s*기|바\s*코\s*드)\s*[:：]?\s*\d[\d\-–*]{5,}',
          caseSensitive: false,
        ),
        ' ',
      )
      // NO: / No. 라벨이 붙은 식별 번호 (예: NO:9543, 주문 NO:22)
      .replaceAll(
        RegExp(r'(?<![A-Za-z])N\s*[O0o]\s*\.?\s*[:：]\s*\d[\d\-–*]*', caseSensitive: false),
        ' ',
      );

  if (!hadIdentifierLabel) return result;
  // 식별 라벨이 있는 줄에서는 쉼표 없는 7자리 이상 숫자를 금액 후보에서 완전히 뺀다.
  return result.replaceAll(RegExp(r'(?<![\d,])\d{7,}(?![\d,])'), ' ');
}

List<int> _extractAmounts(String fragment, {int min = 100, int max = 99999999}) {
  final cleaned = _stripNonAmountTokens(fragment);
  final result = <int>[];
  for (final match in RegExp(r'(?<!\d)(\d{1,3}(?:,\d{3})+|\d{3,9})(?!\d)').allMatches(cleaned)) {
    final raw = match.group(1)!;
    final value = int.tryParse(raw.replaceAll(',', ''));
    if (value != null && value >= min && value <= max) result.add(value);
  }
  return result;
}

String _removeDateAndTime(String text) => text
    .replaceAll(RegExp(r'(?:19|20)\d{2}\s*[.\-/년]\s*\d{1,2}\s*[.\-/월]\s*\d{1,2}\s*일?'), ' ')
    .replaceAll(RegExp(r'(?:19|20)\d{2}\s*년'), ' ')
    .replaceAll(RegExp(r'(?<!\d)\d{1,2}\s*:\s*\d{2}(?:\s*:\s*\d{2})?(?!\d)'), ' ');

int _maxOf(List<int> values) => values.reduce((a, b) => a > b ? a : b);

/// OCR 원문에서 결제 금액을 추출한다.
///
/// 1) `합계`, `합계금액`, `총구매액`, `결제금액`, `총액`, `승인금액`, `받을금액`, `청구금액`, `최종결제금액` 등
///    합계 키워드가 있는 줄의 금액을 가장 먼저 선택한다. 키워드만 있는 줄이면 바로 다음 줄의 금액도 확인한다.
/// 2) 합계 키워드가 없을 때만 `판매금액`, `공급가`, `부가세`, `세액`, `할인` 같은 소계 줄을 후순위로 살펴본다.
/// 3) 키워드도 없으면 `원`이 붙은 숫자 → 쉼표로 구분된 금액 → 합리적 범위(100원~1,000만 원)의 숫자 순으로 고른다.
///    1,000원 미만의 쉼표 없는 숫자 조각(예: `364`)은 더 명확한 금액(예: `18,000원`)이 있으면 고르지 않는다.
/// 쉼표 주변 공백(`10, 500`)은 먼저 붙여 읽고, 사업자번호·전화번호·카드번호·승인번호(NO/번호 라벨)와
/// 날짜·시간은 후보에서 제외한다.
int? parseAmount(String text) {
  final source = _normalizeAmountSpacing(text);
  final lines = source
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  final totalKeyword = RegExp(_totalKeywordPattern);
  final subtotalKeyword = RegExp(_subtotalKeywordPattern);

  // 1) 합계 키워드 줄을 최우선으로 본다.
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!totalKeyword.hasMatch(line)) continue;
    var candidates = _extractAmounts(line.replaceAll(totalKeyword, ' '));
    if (candidates.isEmpty && i + 1 < lines.length) {
      candidates = _extractAmounts(lines[i + 1]);
    }
    if (candidates.isNotEmpty) return _maxOf(candidates);
  }

  // 2) 합계 키워드가 없으면 판매금액·부가세 같은 소계 줄을 후순위로 본다.
  final subtotalCandidates = <int>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!subtotalKeyword.hasMatch(line)) continue;
    var candidates = _extractAmounts(line.replaceAll(subtotalKeyword, ' '));
    if (candidates.isEmpty && i + 1 < lines.length) {
      candidates = _extractAmounts(lines[i + 1]);
    }
    subtotalCandidates.addAll(candidates);
  }
  if (subtotalCandidates.isNotEmpty) return _maxOf(subtotalCandidates);

  // 3) 키워드가 전혀 없으면 원/쉼표/일반 숫자 순으로 고른다.
  final cleaned = _removeDateAndTime(_stripNonAmountTokens(source));

  final withWonStrong = <int>[];
  final withWonWeak = <int>[];
  for (final match in RegExp(r'(?<!\d)(\d{1,3}(?:,\d{3})+|\d{1,9})\s*원').allMatches(cleaned)) {
    final raw = match.group(1)!;
    final value = int.tryParse(raw.replaceAll(',', ''));
    if (value == null || value < 100 || value > 99999999) continue;
    if (raw.contains(',') || value >= 1000) {
      withWonStrong.add(value);
    } else {
      withWonWeak.add(value);
    }
  }
  if (withWonStrong.isNotEmpty) return _maxOf(withWonStrong);
  if (withWonWeak.isNotEmpty) return _maxOf(withWonWeak);

  final withComma = <int>[];
  for (final match in RegExp(r'(?<!\d)(\d{1,3}(?:,\d{3})+)(?!\d)').allMatches(cleaned)) {
    final value = int.tryParse(match.group(1)!.replaceAll(',', ''));
    if (value != null && value >= 100 && value <= 99999999) withComma.add(value);
  }
  if (withComma.isNotEmpty) return _maxOf(withComma);

  final generic = _extractAmounts(cleaned, min: 100, max: 10000000);
  if (generic.isEmpty) return null;
  // 1,000원 미만의 조각(364 등)은 1,000원 이상의 금액이 있으면 제외한다.
  final strongGeneric = generic.where((value) => value >= 1000).toList();
  final pool = strongGeneric.isNotEmpty ? strongGeneric : generic;
  // 연도처럼 보이는 4자리 숫자(1900~2099)는 다른 후보가 있을 때 제외한다.
  final withoutYear = pool.where((v) => v < 1900 || v > 2099).toList();
  return _maxOf(withoutYear.isNotEmpty ? withoutYear : pool);
}

const Set<String> _merchantStopPrefixes = {
  '영수증',
  '고객용',
  '매출전표',
  '신용승인',
  '신용카드',
  '카드승인',
  '승인전표',
  '승인내역',
  '매출내역',
  '거래명세',
  '간이영수증',
  '현금영수증',
  '세금계산서',
  '계산서',
  '전표',
  '매출표',
  '합계',
  '총액',
  '결제',
  '승인',
  '금액',
  '수량',
  '단가',
  '품명',
  '상품명',
  '일자',
  '날짜',
  '매출',
  '현금',
  '카드',
  '거스름',
  '받을',
  '부가세',
  '공급가',
  '과세',
  '면세',
  '거래일',
  '판매',
};

/// 카드 전표·결제 정보 줄에서 상호명 후보를 강하게 배제하는 키워드.
/// 공백을 제거한 문자열에 적용한다.
final RegExp _merchantNoisePattern = RegExp(
  r'신용승인|IC신용|IC승인|가맹점용|고객용|보관용|매출전표|카드전표|'
  r'(?<![A-Za-z])KB(?![A-Za-z])|신한|하나카드|국민카드|현대카드|삼성카드|롯데카드|우리카드|농협카드|비씨카드|'
  r'매입사|금융인증|YESKEY|단말기|전표NO|승인NO|거래일시|판매금액|공급가|부가세|합계|총구매액|총결제금액|'
  r'구매금액|청구금액|과세물품가액|할부개월|카드회사|카드종류|승인일시|'
  r'승인번호|전표번호|결제금액|승인금액|카드번호|가맹점NO|사업자NO|사업자번호|대표\s*[:：]',
  caseSensitive: false,
);

/// 상호명을 찾기 위한 앵커: 사업자번호·대표·가맹점번호·전화번호 줄.
final RegExp _merchantAnchorPattern = RegExp(
  r'사\s*업\s*자\s*(?:등\s*록\s*)?(?:N\s*[O0o]\s*\.?|번\s*호|등\s*록)|\[\s*사\s*업\s*자\s*\]|'
  r'대표자?\s*[:：]|가\s*맹\s*점\s*(?:N\s*[O0o]\s*\.?|번\s*호)|'
  r'(?<![A-Za-z])(?:TEL|PHONE|FAX)(?![A-Za-z])|전화',
  caseSensitive: false,
);

/// 사업자등록번호 라벨 앵커. 상호명은 이 줄 바로 위에 오는 경우가 많다.
final RegExp _businessNumberAnchorPattern = RegExp(
  r'사\s*업\s*자\s*(?:등\s*록\s*)?(?:번\s*호|N\s*[O0o]\s*\.?)|\[\s*사\s*업\s*자\s*\]',
  caseSensitive: false,
);

/// 사업자번호(xxx-xx-xxxxx) 자체.
final RegExp _businessNumberPattern =
    RegExp(r'\d{3}\s*[-–]\s*\d{2}\s*[-–]\s*\d{5}');

/// 상호명 후보 뒤에 붙어 상호명이 아닌 전화번호 시작 부분.
final RegExp _merchantTrailingContactPattern = RegExp(
  r'(?:TEL|PHONE|FAX|전화|휴대폰|연락처)\s*[:：]?|'
  r'(?<!\d)0\d{1,2}\s*[-–]\s*\d{3,4}|'
  r'(?<!\d)1[5-9]\d{2}\s*[-–]\s*\d{4}|'
  r'(?<!\d)0\d{1,2}\s+\d{3,4}\s+\d{4}(?!\d)',
  caseSensitive: false,
);

/// 상품 옵션·수량·단가 줄 (예: '▶커피 변경없음 0 1 0', 'HOT카페라떼(T) 3,500 1 3,500').
final RegExp _merchantOptionLinePattern = RegExp(
  r'^\s*[▶►▷▸▹*·•]|변경\s*없음|사이즈\s*업|샷\s*추가|옵션|수량|단가|\d\s+\d(?:\s+\d)?\s*$',
);

/// 대표자 인명처럼 보이는 2~4글자 순수 한글인지 판별한다.
/// 매장 접미사(점·식당·마트·카페 등)가 있으면 상호명으로 본다.
bool _looksLikeRepresentativeName(String candidate) {
  final compact = candidate.replaceAll(RegExp(r'\s+'), '');
  if (compact.length < 2 || compact.length > 4) return false;
  if (!RegExp(r'^[가-힣]+$').hasMatch(compact)) return false;
  final storeSuffix = RegExp(
    r'(?:점|식당|마트|카페|커피|분식|호프|주점|약국|편의점|스토어|샵|센터|플라자|회관|가든|반점|베이커리|'
    r'제과|정육|식품|상회|주유소|치킨|피자|국밥|김밥|라멘|초밥|횟집|고깃집|부동산|병원|의원|학원|은행)$',
  );
  return !storeSuffix.hasMatch(compact);
}

bool _isMerchantBoilerplate(String line) {
  final compact = line.replaceAll(' ', '');
  // 상품 옵션·수량 줄이나 기호로 시작하는 줄은 상호명 후보가 아니다.
  if (_merchantOptionLinePattern.hasMatch(line)) return true;
  // 한글이나 두 글자 이상의 영문이 없으면 상호명 후보가 아니다(숫자·기호 줄 제외).
  final hasKorean = RegExp(r'[가-힣]').hasMatch(line);
  final hasWord = RegExp(r'[A-Za-z]{2,}').hasMatch(line);
  if (!hasKorean && !hasWord) return true;
  if (_businessNumberPattern.hasMatch(line)) return true;
  if (RegExp(r'(?:19|20)\d{2}\s*[.\-/년]').hasMatch(line)) return true;
  if (RegExp(r'\d{1,2}:\d{2}').hasMatch(line)) return true;
  // 금액이 들어 있는 줄(예: '김밥 4,000', '합계 8,500원', '10, 500')은 상호명 후보가 아니다.
  if (RegExp(r'\d{1,3}(?:,\d{3})+|\d{1,3}\s*,\s*\d{3}|\d[\d,]*\s*원').hasMatch(line)) return true;
  // 도로명 주소처럼 보이는 줄은 상호명 후보에서 제외한다.
  if (RegExp(r'(?:로|길)\s*\d+(?:-\d+)?').hasMatch(line)) return true;
  for (final prefix in _merchantStopPrefixes) {
    if (compact.startsWith(prefix)) return true;
  }
  if (_merchantNoisePattern.hasMatch(compact)) return true;
  if (_identifierLabelPattern.hasMatch(line)) return true;
  if (RegExp(r'(?<![A-Za-z])N\s*[O0o]\s*\.?\s*[:：]?\s*\d').hasMatch(line)) return true;
  if (RegExp(r'(?:영수증|고객용|매출전표|신용승인|승인전표|카드전표)').hasMatch(compact) && compact.length <= 14) {
    return true;
  }
  if (RegExp(r'최\s*근\s*영수증|영수증\s*발\s*행|영수증\s*재\s*발\s*행|영수증\s*인\s*쇄').hasMatch(line)) {
    return true;
  }
  if (RegExp(
    r'(?:TEL|PHONE|FAX|전화|휴대폰|연락처|팩스|사\s*업\s*자|법\s*인|대\s*표\s*자|주\s*소|이메일|E-?mail|www\.|https?://)',
    caseSensitive: false,
  ).hasMatch(line)) {
    return true;
  }
  if (RegExp(r'(?:감사합니다|이용해\s*주셔서|교환|환불|문의|영업시간|포인트|적립|승인번호|결제일시|주문번호)').hasMatch(line)) {
    return true;
  }
  if (line.length > 40) return true;
  final letterCount = RegExp(r'[가-힣A-Za-z]').allMatches(line).length;
  if (letterCount < 2) return true;
  return false;
}

/// 후보 문자열에서 전화번호·'Tel' 뒤 부분을 잘라내고 상호명으로 쓸 수 있는지 확인한다.
String? _cleanMerchantCandidate(String raw) {
  var candidate = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  final contact = _merchantTrailingContactPattern.firstMatch(candidate);
  if (contact != null) candidate = candidate.substring(0, contact.start);
  // [매장명] / 매장명: / 상호: / 상호명: 같은 라벨을 떼어낸다.
  final bracketPrefix = RegExp(
    r'^[\[（(]\s*(?:상호|상호명|업체명|가맹점명|매장명|점명|가맹점)\s*[\]）)]\s*',
  );
  final labelPrefix = RegExp(
    r'^(?:상호|상호명|업체명|가맹점명|매장명|점명|가맹점)\s*[:：]\s*',
  );
  for (var i = 0; i < 3; i++) {
    final next = candidate.replaceFirst(bracketPrefix, '').replaceFirst(labelPrefix, '').trim();
    if (next == candidate) break;
    candidate = next;
  }
  candidate = candidate.replaceAll(RegExp(r'^[\s:：\-|/]+|[\s:：\-|/]+$'), '').trim();
  if (candidate.isEmpty || candidate.length > 40) return null;
  if (_isMerchantBoilerplate(candidate)) return null;
  return candidate;
}

/// OCR 원문에서 상호명 후보 줄을 추출한다.
///
/// 1) 한 줄에 `상호 / 사업자번호 / 대표자`가 함께 있으면 사업자번호 앞부분(예: `마일로 녹산점`)을 상호명 후보로 꺼낸다.
/// 2) `사업자등록번호`/`사업자번호`/`사업자NO`/`[사업자]` 줄 바로 위 1~3줄을 최우선으로 본다(예: `CU 녹산공단점`).
///    위쪽 줄에 대표자 인명처럼 보이는 2~4글자 순수 한글(송부근·안양희·곽소미)이 오면 건너뛴다.
/// 3) `Tel:` 같은 줄의 왼쪽 부분(예: `알콩달콩순두부 Tel:051 831 6664` → `알콩달콩순두부`)을 다음 후보로 본다.
///    이때도 2~4글자 순수 한글 대표자 인명은 건너뛴다.
/// 4) 그래도 없으면 카드 전표 헤더·금액·날짜·전화번호·옵션 줄을 제외한 나머지 첫 후보를 쓴다.
String? parseMerchant(String text) {
  final lines = text
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((line) => line.isNotEmpty)
      .toList();

  final businessAboveCandidates = <String>[];
  final inlineBusinessCandidates = <String>[];
  final contactLineCandidates = <String>[];
  final otherAboveCandidates = <String>[];

  // 1) 사업자번호가 함께 적힌 줄에서 사업자번호 앞부분을 상호명 후보로 꺼낸다.
  for (final line in lines) {
    final match = _businessNumberPattern.firstMatch(line);
    if (match == null) continue;
    final before = line
        .substring(0, match.start)
        .replaceAll(RegExp(r'[\s/|:：\-–]+$'), '')
        .trim();
    if (before.isEmpty) continue;
    // '사업자등록번호:'처럼 라벨만 있는 앞부분은 상호명이 아니다.
    if (_businessNumberAnchorPattern.hasMatch(before)) continue;
    final cleaned = _cleanMerchantCandidate(before);
    if (cleaned != null && !_looksLikeRepresentativeName(cleaned)) {
      inlineBusinessCandidates.add(cleaned);
    }
  }

  // 2) 사업자등록번호·사업자번호·사업자NO 줄의 위쪽 줄 (최우선)
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final anchor = _businessNumberAnchorPattern.firstMatch(line);
    if (anchor == null) continue;

    if (anchor.start > 0) {
      final left = _cleanMerchantCandidate(line.substring(0, anchor.start));
      if (left != null && !_looksLikeRepresentativeName(left)) {
        businessAboveCandidates.add(left);
      }
    }

    for (var offset = 1; offset <= 3; offset++) {
      final index = i - offset;
      if (index < 0) break;
      final above = _cleanMerchantCandidate(lines[index]);
      if (above == null) continue;
      // 대표자 인명처럼 짧은 한글 이름은 상호명으로 쓰지 않는다.
      if (_looksLikeRepresentativeName(above)) continue;
      businessAboveCandidates.add(above);
    }
  }

  // 3) Tel·전화·대표자·가맹점 앵커가 있는 줄
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final anchor = _merchantAnchorPattern.firstMatch(line);
    if (anchor == null) continue;

    // 같은 줄 앵커 기준 왼쪽 부분 (주로 '알콩달콩순두부 Tel: 051 ...' 형태)
    if (anchor.start > 0) {
      final left = _cleanMerchantCandidate(line.substring(0, anchor.start));
      if (left != null && !_looksLikeRepresentativeName(left)) {
        contactLineCandidates.add(left);
      }
    }

    // 앵커 줄 바로 위 1~2줄
    for (var offset = 1; offset <= 2; offset++) {
      final index = i - offset;
      if (index < 0) break;
      final above = _cleanMerchantCandidate(lines[index]);
      if (above != null && !_looksLikeRepresentativeName(above)) {
        otherAboveCandidates.add(above);
      }
    }
  }

  if (businessAboveCandidates.isNotEmpty) return businessAboveCandidates.first;
  if (inlineBusinessCandidates.isNotEmpty) return inlineBusinessCandidates.first;
  if (contactLineCandidates.isNotEmpty) return contactLineCandidates.first;
  if (otherAboveCandidates.isNotEmpty) return otherAboveCandidates.first;

  final candidates = <String>[];
  for (final line in lines.take(20)) {
    if (_isMerchantBoilerplate(line)) continue;
    final cleaned = _cleanMerchantCandidate(line);
    if (cleaned == null || _looksLikeRepresentativeName(cleaned)) continue;
    candidates.add(cleaned);
  }
  if (candidates.isEmpty) return null;
  final businessName = RegExp(
    r'(?:㈜|\(주\)|주식회사|유한회사|점$|마트$|카페$|식당$|약국$|편의점$|주유소$|상회$|스토어$|샵$|플라자$|센터$|커피$|라멘$)',
  );
  for (final candidate in candidates) {
    if (businessName.hasMatch(candidate)) return candidate;
  }
  return candidates.first;
}

/// OCR 문구를 바탕으로 지출 종류를 1차 추천한다(고정 8종).
///
/// 영수증에 자주 나오는 한국 가맹점·품목 키워드를 기준으로 판단한다.
/// 우선순위: 교통(주유·충전·하이패스·주차) → 건강·의약 → 주거·공과금 → 업무·소모품
/// → 생활용품 → 간식·카페(편의점·카페) → 식비(식당·배달) → 기타
String suggestCategory(String text) {
  // 1) 교통: 주유·전기차 충전·하이패스·통행료, 주차
  if (RegExp(
    r'주유|주유소|휘발유|경유|고급유|등유|LPG|가스충전|충전소|전기차\s*충전|급속\s*충전|완속\s*충전|충전요금|'
    r'S-?OIL|에스오일|GS칼텍스|SK에너지|현대오일뱅크|알뜰주유|하이패스|통행료|톨게이트|'
    r'주차|파킹|발렛|공영주차|주차타워',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'transport';
  }

  // 2) 건강·의약
  if (RegExp(
    r'약국|의원|병원|한의원|치과|건강식품|영양제|제약|의료비|진료비|처방',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'health';
  }

  // 3) 주거·공과금
  if (RegExp(
    r'가스\s*요금|전기\s*요금|수도\s*요금|관리비|월세|임대료|난방비|통신비|휴대폰\s*요금|인터넷\s*요금|보험료|'
    r'한전|한국전력|도시가스|상수도',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'housing';
  }

  // 4) 간식·카페: 편의점 브랜드(CU·GS25 등)·카페·커피·베이커리·간식
  //    편의점 브랜드(CU·GS25 등)는 '최근영수증발행인쇄' 같은 본문 문구의 '인쇄' 키워드보다 먼저 판단한다.
  if (RegExp(
    r'(?<![A-Za-z])CU(?![A-Za-z])|GS25|세븐일레븐|이마트24|미니스톱|스토어24|'
    r'편의점|과자|음료|스낵|아이스크림|초콜릿|젤리|캔디|사탕|생수|탄산|컵라면|즉석식품|'
    r'아메리카노|카페라떼|라떼|에스프레소|커피|컴포즈|카페|베이커리|제과|빵집|베이글|디저트|브런치|케이크|빵',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'snack';
  }

  // 5) 업무·소모품(문구·사무용품·자재·공구·전기재료)
  if (RegExp(
    r'문구|복사|인쇄|제본|자재|철물|공구|건재|전기\s*재료|사무용품|비품|소모품|토너|잉크|'
    r'케이블|드릴|커터|배선|전선',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'supplies';
  }

  // 6) 생활용품(다이소·마트 생필품·세탁·택배 등)
  if (RegExp(
    r'다이소|DAISO|생활용품|생필품|마트|슈퍼|세탁|크리닝|택배|우체국|청소|주방|욕실|화장지|휴지|세제|수세미',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'living';
  }

  // 7) 식비: 식당·배달
  if (RegExp(
    r'식당|음식점|한식|중식|일식|양식|분식|식사|레스토랑|'
    r'김밥|라면|우동|돈까스|돈가스|초밥|스시|횟집|국밥|찌개|백반|한정식|구이|고깃집|정육식당|치킨|피자|버거|햄버거|파스타|'
    r'떡볶이|만두|호프|주점|포차|뷔페|도시락|죽집|설렁탕|곰탕|삼겹살|삼겹|냉면|샐러드|'
    r'순두부|갈비탕|갈비|짬뽕|짜장|중화|족발|보쌈|정식|칼국수|수제비|국수|라멘|샤브|해장국|감자탕|부대찌개|곱창|막창|회관|가든|반점|맛집|'
    r'배달|배민|배달의민족|쿠팡이츠|요기요|땡겨요',
  ).hasMatch(text)) {
    return 'food';
  }
  return 'other';
}

// ---------------------------------------------------------------------------
// 품목 추출
// ---------------------------------------------------------------------------

final RegExp _itemAmountToken = RegExp(r'^\d{1,3}(?:,\d{3})+$|^\d{3,9}$');

final RegExp _itemExcludedPattern = RegExp(
  r'영수증|매출전표|신용승인|카드|승인|사업자|대표|주\s*소|TEL|PHONE|전화|팩스|합\s*계|총\s*액|판매금액|공급가|부가세|'
  r'과세|세액|할인|금액|상\s*품\s*명|품\s*명|단\s*가|수\s*량|결제|거스름|주문|포인트|적립|교환|환불|감사|'
  r'계산|영업|안내|발행|인쇄|예시|이용|가맹점|단말기|전표|거래',
  caseSensitive: false,
);

bool _isItemExcludedLine(String line) {
  if (_itemExcludedPattern.hasMatch(line)) return true;
  if (_identifierLabelPattern.hasMatch(line)) return true;
  if (_merchantNoisePattern.hasMatch(line.replaceAll(' ', ''))) return true;
  if (_businessNumberPattern.hasMatch(line)) return true;
  if (RegExp(r'(?:19|20)\d{2}\s*[.\-/년]').hasMatch(line)) return true;
  if (RegExp(r'\d{1,2}:\d{2}').hasMatch(line)) return true;
  if (RegExp(r'(?<![\d,])\d{7,}(?![\d,])').hasMatch(line)) return true;
  if (RegExp(r'(?:로|길)\s*\d+(?:-\d+)?').hasMatch(line)) return true;
  return false;
}

bool _looksLikeItemName(String name) {
  final text = name.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length < 2 || text.length > 40) return false;
  if (!RegExp(r'[가-힣A-Za-z]').hasMatch(text)) return false;
  if (RegExp(r'^[\d\s,.\-()]+$').hasMatch(text)) return false;
  if (_itemExcludedPattern.hasMatch(text)) return false;
  if (_businessNumberPattern.hasMatch(text)) return false;
  if (RegExp(r'\d{1,3}(?:,\d{3})+').hasMatch(text)) return false;
  if (text.endsWith(':') || text.endsWith('：')) return false;
  return true;
}

/// `품명 단가 수량 금액` 형태의 줄(또는 `품명 금액` 줄)에서 품명만 꺼낸다.
/// 금액·수량·단가 숫자 토막은 오른쪽부터 차례로 떼어 낸다.
String? _itemNameFromPriceLine(String line) {
  var text = line.trim();
  if (text.isEmpty) return null;
  final tokens = text.split(RegExp(r'\s+'));
  if (tokens.length < 2) return null;
  var end = tokens.length;
  var removedAmount = false;
  while (end > 1) {
    final raw = tokens[end - 1].replaceAll(RegExp(r'원$'), '');
    if (_itemAmountToken.hasMatch(raw)) {
      final value = int.tryParse(raw.replaceAll(',', ''));
      if (value != null && value >= 100 && value <= 99999999) {
        end--;
        removedAmount = true;
        continue;
      }
    }
    // 금액 뒤에 붙은 1~3자리 수량(예: `2,000 1 2,000`의 `1`)
    if (removedAmount && RegExp(r'^\d{1,3}$').hasMatch(raw)) {
      end--;
      continue;
    }
    break;
  }
  if (!removedAmount) return null;
  final name = tokens.sublist(0, end).join(' ').trim();
  if (name.isEmpty) return null;
  return name;
}

/// OCR 원문에서 대표 품목(여러 개면 `이름, 이름` 형태)을 추출한다. 찾지 못하면 null.
///
/// 영수증의 `품명 단가 수량 금액` 줄에서 품명만 모은다. 화면에 채울 때는
/// `formatItemDisplay`로 맨 앞 1개 + ` 등` 표기로 바꿔 쓴다.
String? parseItem(String text) {
  final source = _normalizeAmountSpacing(text);
  final lines = source
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((line) => line.isNotEmpty)
      .toList();
  final items = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_isItemExcludedLine(line)) continue;
    String? name = _itemNameFromPriceLine(line);
    if (name == null || !_looksLikeItemName(name)) {
      // `000020 10,500 1 10,500`처럼 품목 코드만 있는 금액 줄은 바로 위 줄을 품명으로 본다.
      final hasPrice = _itemNameFromPriceLine(line) != null;
      if (hasPrice && i > 0) {
        final previous = lines[i - 1];
        if (_looksLikeItemName(previous) && !_isItemExcludedLine(previous)) {
          final prevTokens = previous.split(RegExp(r'\s+'));
          // 바로 위 줄이 금액 줄이면 품명 후보로 쓰지 않는다.
          if (_itemNameFromPriceLine(previous) == null) {
            name = previous;
          } else if (prevTokens.length <= 6 &&
              RegExp(r'[가-힣A-Za-z]').hasMatch(previous) &&
              !RegExp(r'\d{1,3}(?:,\d{3})+').hasMatch(previous)) {
            name = previous;
          }
        }
      }
    }
    if (name == null || !_looksLikeItemName(name)) continue;
    final cleaned = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (!items.contains(cleaned)) items.add(cleaned);
    if (items.length >= 5) break;
  }
  if (items.isEmpty) return null;
  return items.join(', ');
}
