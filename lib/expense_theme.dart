/// B안 「파스텔 캔디 (Soft Pastel Candy)」 디자인 토큰과
/// 8종 지출 종류별 고유 컬러·아이콘을 중앙 관리한다.
///
/// - 배경·카드·히어로 그라데이션·하단 내비게이션 색을 한곳에 모은다.
/// - 홈 최근 지출·내역 목록·등록 8종 칩·통계 차트/막대가 모두 이 파일의
///   [expenseCategoryStyle]을 써서 같은 색·아이콘을 유지한다.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'expense_format.dart';

/// 파스텔 캔디(B안) 공통 색상·장식.
class PastelCandy {
  PastelCandy._();

  /// 연하고 산뜻한 라벤더-화이트 배경.
  static const Color background = Color(0xFFF4F5FB);

  /// 둥근 화이트 카드.
  static const Color card = Color(0xFFFFFFFF);

  /// 카드 보더.
  static const Color border = Color(0xFFE7E9F5);

  /// 히어로 카드 스카이블루 → 인디고·바이올렛 그라데이션.
  static const Color heroStart = Color(0xFF5B8DEF);
  static const Color heroEnd = Color(0xFF7C5CFA);

  /// 기본 포인트(블루·바이올렛) 색.
  static const Color primary = Color(0xFF6C63FF);

  static const Color textPrimary = Color(0xFF262B40);
  static const Color textSecondary = Color(0xFF7A819B);

  /// 초과 금액 강조용 코랄/레드.
  static const Color danger = Color(0xFFFF5C6C);
  static const Color dangerSoft = Color(0xFFFFE8EA);

  static const Color shadow = Color(0x146C6FA8);

  static const LinearGradient heroGradient = LinearGradient(
    colors: [heroStart, heroEnd],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: shadow, blurRadius: 18, offset: Offset(0, 6)),
  ];

  /// 흰 카드 공통 장식: 둥근 모서리 20 + 은은한 보더·그림자.
  static BoxDecoration cardDecoration({Color? color, double radius = 20}) => BoxDecoration(
    color: color ?? card,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: border),
    boxShadow: cardShadow,
  );
}

/// 지출 종류 하나의 파스텔 컬러·아이콘 묶음.
class ExpenseCategoryStyle {
  const ExpenseCategoryStyle({
    required this.color,
    required this.softColor,
    required this.deepText,
    required this.icon,
  });

  /// 대표 색(아이콘·막대·선택 칩 배경).
  final Color color;

  /// 파스텔 배경색(미선택 칩·아이콘 원형 배경).
  final Color softColor;

  /// 파스텔 배경 위에서 읽기 쉬운 진한 글자색.
  final Color deepText;

  /// 지출 종류 아이콘.
  final IconData icon;
}

const Map<String, ExpenseCategoryStyle> _categoryStyles = {
  // 식비: 코랄/오렌지 파스텔
  'food': ExpenseCategoryStyle(
    color: Color(0xFFFF8A5B),
    softColor: Color(0xFFFFF0E6),
    deepText: Color(0xFFB04A1F),
    icon: Icons.restaurant_rounded,
  ),
  // 간식·카페: 핑크/로즈 파스텔
  'snack': ExpenseCategoryStyle(
    color: Color(0xFFF06292),
    softColor: Color(0xFFFFEAF3),
    deepText: Color(0xFFAD3762),
    icon: Icons.local_cafe_rounded,
  ),
  // 교통: 스카이블루/민트 파스텔
  'transport': ExpenseCategoryStyle(
    color: Color(0xFF3FB8DC),
    softColor: Color(0xFFE2F5FB),
    deepText: Color(0xFF1B7896),
    icon: Icons.directions_bus_rounded,
  ),
  // 생활용품: 라벤더/퍼플 파스텔
  'living': ExpenseCategoryStyle(
    color: Color(0xFF9B7EDE),
    softColor: Color(0xFFF0EBFF),
    deepText: Color(0xFF5D3FA6),
    icon: Icons.shopping_bag_rounded,
  ),
  // 건강·의약: 에메랄드/민트 파스텔
  'health': ExpenseCategoryStyle(
    color: Color(0xFF3DBE9A),
    softColor: Color(0xFFE3F7F1),
    deepText: Color(0xFF1C7C63),
    icon: Icons.medical_services_rounded,
  ),
  // 주거·공과금: 앰버/옐로 파스텔
  'housing': ExpenseCategoryStyle(
    color: Color(0xFFE3A21A),
    softColor: Color(0xFFFFF5DC),
    deepText: Color(0xFF8F6400),
    icon: Icons.home_rounded,
  ),
  // 업무·소모품: 인디고 블루 파스텔
  'supplies': ExpenseCategoryStyle(
    color: Color(0xFF5B7FE8),
    softColor: Color(0xFFE9EEFF),
    deepText: Color(0xFF3353B0),
    icon: Icons.work_outline_rounded,
  ),
  // 기타: 슬레이트/그레이 파스텔
  'other': ExpenseCategoryStyle(
    color: Color(0xFF7C8799),
    softColor: Color(0xFFEEF1F6),
    deepText: Color(0xFF4A5467),
    icon: Icons.category_rounded,
  ),
};

/// 8종 지출 종류(키)의 고유 컬러·아이콘. 알 수 없는 키는 `other`로 처리한다.
ExpenseCategoryStyle expenseCategoryStyle(String? category) {
  final key = normalizeExpenseCategoryKey(category);
  return _categoryStyles[key] ?? _categoryStyles['other']!;
}

/// 지출 종류 아이콘을 파스텔 원형 배경 위에 올린 작은 아바타.
/// 홈 최근 지출·내역 목록·통계에서 같은 모양으로 쓴다.
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({super.key, required this.category, this.size = 42});

  final String? category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = expenseCategoryStyle(category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: style.softColor, shape: BoxShape.circle),
      child: Icon(style.icon, color: style.color, size: size * 0.52),
    );
  }
}

/// 앱 전체에 적용하는 파스텔 캔디(B안) 테마.
/// 사이드 메뉴와 무관하게 모든 화면이 같은 배경·카드·버튼·내비게이션 스타일을 쓴다.
ThemeData buildPastelCandyTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: PastelCandy.primary,
    brightness: Brightness.light,
  ).copyWith(
    primary: PastelCandy.primary,
    onPrimary: Colors.white,
    secondary: PastelCandy.heroStart,
    surface: PastelCandy.card,
    error: PastelCandy.danger,
  );

  OutlineInputBorder outline(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: color, width: width),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: PastelCandy.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: PastelCandy.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: PastelCandy.textPrimary,
        fontSize: 20,
        fontWeight: FontWeight.w800,
      ),
      iconTheme: IconThemeData(color: PastelCandy.textPrimary),
    ),
    cardTheme: CardThemeData(
      color: PastelCandy.card,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: PastelCandy.border),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      indicatorColor: const Color(0xFFE8EAFF),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? PastelCandy.primary
              : PastelCandy.textSecondary,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? PastelCandy.primary
              : PastelCandy.textSecondary,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      labelStyle: const TextStyle(color: PastelCandy.textSecondary),
      hintStyle: const TextStyle(color: Color(0xFFA9B0C7)),
      border: outline(PastelCandy.border),
      enabledBorder: outline(PastelCandy.border),
      focusedBorder: outline(PastelCandy.primary, 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: PastelCandy.primary,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: PastelCandy.primary,
        backgroundColor: Colors.white,
        side: const BorderSide(color: PastelCandy.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: PastelCandy.primary,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    dividerTheme: const DividerThemeData(color: PastelCandy.border, thickness: 1),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      side: const BorderSide(color: PastelCandy.border),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: PastelCandy.textPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
