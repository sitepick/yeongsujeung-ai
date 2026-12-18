/// 영수증 OCR 원문에서 날짜·금액·상호명·지출 종류를 규칙 기반으로 추출하는 순수 Dart 파서.
/// Flutter 플러그인에 의존하지 않으므로 단위 테스트(test/receipt_parser_test.dart)로 검증한다.
library;

/// OCR 원문에서 사용 날짜(YYYY-MM-DD)를 추출한다. 유효한 날짜가 없으면 null.
String? parseUsedOn(String text) {
  final match = RegExp(r'(20\d{2})\s*[.\-/년]\s*(\d{1,2})\s*[.\-/월]\s*(\d{1,2})\s*일?').firstMatch(text);
  if (match == null) return null;
  final y = match.group(1)!;
  final m = int.tryParse(match.group(2)!);
  final d = int.tryParse(match.group(3)!);
  if (m == null || d == null || m < 1 || m > 12 || d < 1 || d > 31) return null;
  return '$y-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
}

/// 금액 합계를 가리키는 키워드. 긴 표현을 먼저 두어 '합계금액'이 '합계'로 잘리지 않게 한다.
const String _amountKeywordPattern =
    r'(?:합\s*계\s*금\s*액|총\s*결\s*제\s*금\s*액|결\s*제\s*대\s*상\s*금\s*액|최\s*종\s*결\s*제\s*금\s*액|'
    r'결\s*제\s*금\s*액|승\s*인\s*금\s*액|받\s*을\s*금\s*액|받은\s*금액|청\s*구\s*금\s*액|'
    r'판\s*매\s*금\s*액|합\s*계|총\s*액)';

/// 사업자번호·전화번호·카드번호·승인번호처럼 금액이 아닌 숫자 토막을 지운다.
String _stripNonAmountTokens(String line) {
  return line
      // 사업자등록번호 xxx-xx-xxxxx
      .replaceAll(RegExp(r'\d{3}\s*[-–]\s*\d{2}\s*[-–]\s*\d{5}'), ' ')
      // 카드번호 xxxx-xxxx-xxxx-xxxx
      .replaceAll(RegExp(r'\d{4}\s*[-–]\s*\d{4}\s*[-–]\s*\d{4}\s*[-–]\s*\d{4}'), ' ')
      // 전화번호 02-123-4567, 010-1234-5678, 051-123-4567
      .replaceAll(RegExp(r'(?:0\d{1,2}|1[5-9]\d{2})\s*[-–]\s*\d{3,4}\s*[-–]\s*\d{4}'), ' ')
      // 대표전화 1588-0000, 1544-0000
      .replaceAll(RegExp(r'(?<!\d)1[5-9]\d{2}\s*[-–]\s*\d{4}(?!\d)'), ' ')
      // 숫자만 이어 붙은 카드번호(13~19자리)
      .replaceAll(RegExp(r'(?<!\d)\d{13,19}(?!\d)'), ' ')
      // 사업자번호·법인번호·생년월일 라벨이 붙은 숫자
      .replaceAll(RegExp(r'(?:사업자|법인|생년월일|주민)\s*(?:등록)?\s*번호\s*[:：]?\s*\d[\d\-–]*'), ' ')
      // 전화·팩스 라벨이 붙은 숫자
      .replaceAll(
        RegExp(r'(?:TEL|Tel|tel|PHONE|Phone|전화|휴대폰|연락처|FAX|Fax|팩스)\s*[.:：]?\s*\d[\d\-–]*'),
        ' ',
      )
      // 승인번호·전표번호·거래번호·카드번호·단말기번호 등 식별 번호
      .replaceAll(
        RegExp(r'(?:승인|전표|거래|주문|가맹|단말기|카드|회원|포인트|적립|바코드)\s*(?:번호|No\.?|NO\.?|no\.?|＃|#)?\s*[:：]?\s*\d[\d\-–*]*'),
        ' ',
      );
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
/// 1) `합계`, `결제금액`, `총액`, `승인금액`, `받을금액`, `청구금액` 등 금액 키워드가 있는 줄의 숫자를 우선 선택한다.
///    키워드만 있는 줄이면 바로 다음 줄의 숫자도 확인한다.
/// 2) 키워드가 없으면 `원`이 붙은 숫자 → 쉼표로 구분된 금액 → 합리적 범위(100원~1,000만 원)의 숫자 순으로 고른다.
/// 사업자번호·전화번호·카드번호·승인번호와 날짜·시간은 후보에서 제외한다.
int? parseAmount(String text) {
  final lines = text.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).toList();
  final keyword = RegExp(_amountKeywordPattern);

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!keyword.hasMatch(line)) continue;
    var candidates = _extractAmounts(line.replaceAll(keyword, ' '));
    if (candidates.isEmpty && i + 1 < lines.length) {
      candidates = _extractAmounts(lines[i + 1]);
    }
    if (candidates.isNotEmpty) return _maxOf(candidates);
  }

  final cleaned = _removeDateAndTime(_stripNonAmountTokens(text));

  final withWon = <int>[];
  for (final match in RegExp(r'(?<!\d)(\d{1,3}(?:,\d{3})+|\d{3,9})\s*원').allMatches(cleaned)) {
    final value = int.tryParse(match.group(1)!.replaceAll(',', ''));
    if (value != null && value >= 100 && value <= 99999999) withWon.add(value);
  }
  if (withWon.isNotEmpty) return _maxOf(withWon);

  final withComma = <int>[];
  for (final match in RegExp(r'(?<!\d)(\d{1,3}(?:,\d{3})+)(?!\d)').allMatches(cleaned)) {
    final value = int.tryParse(match.group(1)!.replaceAll(',', ''));
    if (value != null && value >= 100 && value <= 99999999) withComma.add(value);
  }
  if (withComma.isNotEmpty) return _maxOf(withComma);

  final generic = _extractAmounts(cleaned, min: 100, max: 10000000);
  if (generic.isEmpty) return null;
  // 연도처럼 보이는 4자리 숫자(1900~2099)는 다른 후보가 있을 때 제외한다.
  final withoutYear = generic.where((v) => v < 1900 || v > 2099).toList();
  return _maxOf(withoutYear.isNotEmpty ? withoutYear : generic);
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

bool _isMerchantBoilerplate(String line) {
  final compact = line.replaceAll(' ', '');
  // 한글이나 두 글자 이상의 영문이 없으면 상호명 후보가 아니다(숫자·기호 줄 제외).
  final hasKorean = RegExp(r'[가-힣]').hasMatch(line);
  final hasWord = RegExp(r'[A-Za-z]{2,}').hasMatch(line);
  if (!hasKorean && !hasWord) return true;
  if (RegExp(r'\d{3}\s*[-–]\s*\d{2}\s*[-–]\s*\d{5}').hasMatch(line)) return true;
  if (RegExp(r'(?:19|20)\d{2}\s*[.\-/년]').hasMatch(line)) return true;
  if (RegExp(r'\d{1,2}:\d{2}').hasMatch(line)) return true;
  for (final prefix in _merchantStopPrefixes) {
    if (compact.startsWith(prefix)) return true;
  }
  if (RegExp(r'(?:영수증|고객용|매출전표|신용승인|승인전표|카드전표)').hasMatch(compact) && compact.length <= 14) {
    return true;
  }
  if (RegExp(
    r'(?:TEL|PHONE|FAX|전화|휴대폰|연락처|팩스|사업자|법인|대표자|주소|이메일|E-?mail|www\.|https?://)',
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

/// OCR 원문에서 상호명 후보 줄을 추출한다.
/// `영수증`, `고객용`, `매출전표`, `신용승인`, `TEL`, 날짜/기호 줄은 건너뛴다.
String? parseMerchant(String text) {
  final lines = text
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((line) => line.isNotEmpty)
      .toList();
  final candidates = <String>[];
  for (final line in lines.take(20)) {
    if (_isMerchantBoilerplate(line)) continue;
    candidates.add(line);
  }
  if (candidates.isEmpty) return null;
  final businessName = RegExp(
    r'(?:㈜|\(주\)|주식회사|유한회사|점$|마트$|카페$|식당$|약국$|편의점$|주유소$|상회$|스토어$|샵$|플라자$|센터$)',
  );
  for (final candidate in candidates) {
    if (businessName.hasMatch(candidate)) return candidate;
  }
  return candidates.first;
}

/// OCR 문구를 바탕으로 지출 종류를 1차 추천한다.
///
/// 영수증에 자주 나오는 한국 가맹점·품목 키워드를 기준으로 판단한다.
/// 우선순위: 주유·충전 → 주차 → 명확한 기타(문구·자재·의약 등) → 간식(편의점·마트) → 식대(식당·카페·배달)
String suggestCategory(String text) {
  // 1) 차량 유지비 · 주유 / 전기차 충전 / 하이패스
  if (RegExp(
    r'주유|주유소|휘발유|경유|고급유|등유|LPG|가스충전|충전소|전기차\s*충전|급속\s*충전|완속\s*충전|충전요금|'
    r'S-?OIL|에스오일|GS칼텍스|SK에너지|현대오일뱅크|알뜰주유|하이패스|통행료|톨게이트',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'fuel';
  }

  // 2) 차량 유지비 · 주차
  if (RegExp(r'주차|파킹|발렛|공영주차|주차타워').hasMatch(text)) return 'parking';

  // 3) 생활용품·문구·자재·의약품 등 명확히 기타인 가맹점
  if (RegExp(
    r'다이소|DAISO|문구|복사|인쇄|제본|자재|철물|공구|건재|전기\s*재료|약국|의원|병원|한의원|치과|세탁|크리닝|택배|우체국|'
    r'가스\s*요금|전기\s*요금|수도\s*요금|관리비|통신비|휴대폰\s*요금|인터넷\s*요금|보험료',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'other';
  }

  // 4) 간식 · 편의점 · 마트
  if (RegExp(
    r'편의점|마트|슈퍼|과자|음료|스낵|아이스크림|초콜릿|젤리|캔디|사탕|생수|탄산|컵라면|즉석식품|'
    r'세븐일레븐|이마트24|미니스톱|스토어24',
  ).hasMatch(text)) {
    return 'snack';
  }
  if (RegExp(r'\bCU\b|\bGS25\b').hasMatch(text)) return 'snack';

  // 5) 식대 · 식당 · 카페 · 배달
  if (RegExp(
    r'식당|음식점|한식|중식|일식|양식|분식|카페|커피|식사|레스토랑|베이커리|제과|빵집|베이글|디저트|브런치|'
    r'김밥|라면|우동|돈까스|돈가스|초밥|스시|횟집|국밥|찌개|백반|한정식|구이|고깃집|정육식당|치킨|피자|버거|햄버거|파스타|'
    r'떡볶이|만두|호프|주점|포차|뷔페|도시락|죽집|설렁탕|곰탕|삼겹살|냉면|샐러드|'
    r'배달|배민|배달의민족|쿠팡이츠|요기요|땡겨요',
  ).hasMatch(text)) {
    return 'meal';
  }
  return 'other';
}
