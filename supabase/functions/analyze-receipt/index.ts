// 영수증 사진을 Gemini 2.5 Flash로 정밀 판독해 지출 항목을 JSON으로 돌려주는 Supabase Edge Function.
//
// 요청 JSON: { "imageBase64": "...", "mimeType": "image/jpeg" }
// 응답 JSON: { used_on, amount, merchant_name, category, purpose }
//   - category: 고정 8종(food/snack/transport/living/health/housing/supplies/other)
//   - purpose: 품목(여러 개면 쉼표로 구분, 맨 앞이 대표 품목)
// 실패 응답: { "error": "한국어 안내 메시지", "code": "오류_코드" } (HTTP 4xx/5xx)
//   앱은 code가 있으면 자기 언어 사전의 문구로 바꿔 보여 주고, 없으면 error를 그대로 쓴다.
//
// GEMINI_API_KEY는 Supabase Function Secret에만 저장한다.
//   supabase secrets set GEMINI_API_KEY=<발급받은 키>
// 앱(APK)에는 절대 키를 넣지 않는다.
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

// 2026-12 현재 gemini-2.5-flash는 신규 발급 키에 더 이상 제공되지 않아(404) 대신
// 신규 키에 권장되는 gemini-3.5-flash-lite를 기본으로 사용한다.
// 일시적 혼잡(503)·모델 제공 종료(404) 등이면 다음 모델로 자동 재시도한다.
const GEMINI_MODELS = ["gemini-3.5-flash-lite", "gemini-flash-latest"];

function geminiUrl(model: string): string {
  return `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`;
}

const CATEGORIES = [
  "food",
  "snack",
  "transport",
  "living",
  "health",
  "housing",
  "supplies",
  "other",
] as const;
type Category = typeof CATEGORIES[number];

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-goog-api-key",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}

function errorResponse(code: string, message: string, status: number): Response {
  return jsonResponse({ error: message, code }, status);
}

// Gemini가 스키마에 맞는 JSON만 출력하도록 응답 스키마를 지정한다.
const RESPONSE_SCHEMA = {
  type: "OBJECT",
  properties: {
    used_on: {
      type: "STRING",
      description: "실제 사용/결제 날짜 YYYY-MM-DD. 2자리 연도는 20xx년으로 해석. 모르면 빈 문자열.",
    },
    amount: {
      type: "INTEGER",
      description: "최종 결제/합계 금액(정수, 원 단위). 승인번호·사업자번호·공급가·부가세 제외.",
    },
    merchant_name: {
      type: "STRING",
      description: "실제 매장/상호명. 카드전표 문구·[매장명] 태그·대표자 인명·전화번호 제외.",
    },
    category: {
      type: "STRING",
      enum: [...CATEGORIES],
      description: "지출 종류 8개 중 정확히 하나.",
    },
    purpose: {
      type: "STRING",
      description: "구매한 대표 품목. 여러 개면 쉼표(,)로 구분하고 대표 품목을 맨 앞에 적는다.",
    },
  },
  required: [
    "used_on",
    "amount",
    "merchant_name",
    "category",
    "purpose",
  ],
};

function buildPrompt(): string {
  const today = new Intl.DateTimeFormat("ko-KR", {
    timeZone: "Asia/Seoul",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date());

  return `너는 한국 영수증 사진을 정밀 판독하는 영수증 판독 전문가다.
오늘 날짜는 ${today}(한국 시간)이다. 첨부한 영수증 사진을 꼼꼼히 읽고, 아래 JSON 객체 하나만 출력하라. 설명 문장이나 코드블록(\`\`\`)은 쓰지 마라.

추출 항목과 규칙:
1. used_on: 실제 사용/결제 날짜를 "YYYY-MM-DD" 형식으로 적는다.
   - 연도가 2자리(예: 26-12-18, 26.12.18)면 20xx년(예: 2026)으로 해석한다.
   - 날짜가 여러 개면 영수증의 거래일/결제일/매출일을 사용하고, 생년월일·카드 유효기간·행사 기간은 제외한다.
   - 날짜를 찾지 못하면 ""로 적는다.
2. amount: 반드시 최종 결제/합계 금액을 정수(원 단위)로 적는다. 쉼표·"원"·"₩"는 빼고 숫자만 적는다.
   - "합계", "총액", "결제금액", "승인금액", "받을 금액", "청구금액" 등 최종 결제 금액을 우선한다.
   - 승인번호, 사업자번호, 카드번호, 전화번호, 공급가액, 부가세, 세액, 할인 전 금액, 거스름돈은 절대 amount로 쓰지 않는다.
   - 금액을 찾지 못하면 0으로 적는다.
3. merchant_name: 실제 매장/상호명만 적는다.
   - "카드전표", "신용승인", "IC신용승인", "매출전표", "고객용", "가맹점용", "[매장명]", "영수증" 같은 전표 문구·태그는 제외한다.
   - 대표자 인명, 사업자번호, 주소, 전화번호는 제외한다.
   - 상호 뒤에 붙은 "Tel:...", "TEL ...", "전화 ..."는 떼어낸다. (예: "알콩달콩순두부 Tel:051 831 6664" → "알콩달콩순두부")
   - 모르면 ""로 적는다.
4. category: 다음 8개 키 중 정확히 하나를 적는다.
   - "food": 식비 — 식당·밥집·한식/중식/일식/양식·라멘·우동·순두부·국밥·찌개·분식집 식사·뷔페·주점·호프집·배달 음식.
   - "snack": 간식·카페 — 편의점(CU, GS25, 세븐일레븐, 이마트24 등)·카페·커피·아메리카노·라떼·베이커리·빵·케이크·디저트·아이스크림·과자·음료. 편의점·카페·커피·디저트는 반드시 "snack".
   - "transport": 교통 — 주유·주차·택시·버스·지하철·기차·통행료·하이패스·전기차 충전·차량 관련.
   - "living": 생활용품 — 다이소·마트 생필품·세탁·청소·주방·욕실용품·생활잡화.
   - "health": 건강·의약 — 약국·병원·의원·치과·한의원·건강식품·영양제·진료비·의료비.
   - "housing": 주거·공과금 — 전기요금·가스요금·수도요금·관리비·월세·임대료·난방비·통신비·인터넷요금·보험료.
   - "supplies": 업무·소모품 — 문구·사무용품·복사·인쇄·제본·공구·자재·전기재료·비품·소모품.
   - "other": 기타 — 위 어디에도 해당하지 않을 때.
5. purpose: 구매한 대표 품목을 적는다. (예: "신쫄이사과, 티오피라떼", "아메리카노", "건전지")
   - 품목이 여러 개면 쉼표(,)로 구분하고 대표 품목을 맨 앞에둔다.
   - "점심 식사", "주유" 같은 사용 용도·설명이 아니라 영수증에 적힌 실제 상품명을 적는다.
   - 품목이 없으면 ""로 적는다.

사진이 흐리거나 기울어져 있어도 보이는 내용에서 가장 정확하게 판독하라. 결과는 반드시 지정한 JSON 스키마 형식 하나만 출력하라.`;
}

interface NormalizedResult {
  used_on: string;
  amount: number;
  merchant_name: string;
  category: Category;
  purpose: string;
}

function pad2(value: number): string {
  return String(value).padStart(2, "0");
}

/** 날짜 문자열을 YYYY-MM-DD로 정리한다. 달력에 없는 날짜면 빈 문자열. */
function normalizeDate(raw: unknown): string {
  if (raw == null) return "";
  const text = String(raw).trim();
  if (!text) return "";
  let year = 0;
  let month = 0;
  let day = 0;

  // 2026-12-18, 2026.12.18, 2026/12/18, 2026년 12월 18일, 26-12-18 등
  const separated = text.match(
    /(\d{2,4})\s*(?:[-./년])\s*(\d{1,2})\s*(?:[-./월])\s*(\d{1,2})/,
  );
  if (separated) {
    year = Number(separated[1]);
    month = Number(separated[2]);
    day = Number(separated[3]);
  } else {
    // 20261218, 261218
    const compact = text.match(/(?:^|\D)(\d{8}|\d{6})(?:\D|$)/);
    if (!compact) return "";
    const digits = compact[1];
    if (digits.length === 8) {
      year = Number(digits.slice(0, 4));
      month = Number(digits.slice(4, 6));
      day = Number(digits.slice(6, 8));
    } else {
      year = Number(digits.slice(0, 2));
      month = Number(digits.slice(2, 4));
      day = Number(digits.slice(4, 6));
    }
  }

  if (year < 100) year += 2000;
  if (year < 2000 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
    return "";
  }
  const check = new Date(Date.UTC(year, month - 1, day));
  if (
    check.getUTCFullYear() !== year ||
    check.getUTCMonth() !== month - 1 ||
    check.getUTCDate() !== day
  ) {
    return "";
  }
  return `${year}-${pad2(month)}-${pad2(day)}`;
}

/** 금액을 0 이상의 정수로 정리한다. */
function normalizeAmount(raw: unknown): number {
  if (typeof raw === "number") {
    if (!Number.isFinite(raw) || raw <= 0) return 0;
    return Math.round(raw);
  }
  if (typeof raw === "string") {
    const digits = raw.replace(/[^0-9]/g, "");
    if (!digits) return 0;
    const value = Number.parseInt(digits, 10);
    return Number.isFinite(value) && value > 0 ? value : 0;
  }
  return 0;
}

/** 상호명에서 남아 있는 전표 문구·태그·전화번호 꼬리를 정리한다. */
function normalizeMerchantName(raw: unknown): string {
  if (raw == null) return "";
  let text = String(raw).replace(/\s+/g, " ").trim();
  text = text.replace(/^\[(?:매장명|상호|가맹점명?)\]\s*/g, "");
  text = text.replace(/^(?:상호(?:명)?|가맹점(?:명)?|매장(?:명)?)\s*[:：]\s*/g, "");
  text = text.replace(/^[\[\(【]\s*|\s*[\]\)】]$/g, "");
  text = text.replace(/\s*(?:Tel|TEL|tel|전화|연락처)\s*[:：.\-]?\s*.*$/, "");
  text = text.replace(/\s*(?:사업자\s*(?:번호|NO)?|대표(?:자)?)\s*[:：]?\s*.*$/, "");
  text = text.replace(/^[\s"'`]+|[\s"'`]+$/g, "");
  return text.slice(0, 60);
}

/** 분류 키(동의어·옛 키 포함)를 고정 8종 중 하나로 정리한다. */
function normalizeCategory(raw: unknown): Category {
  const key = String(raw ?? "").trim().toLowerCase();
  if ((CATEGORIES as readonly string[]).includes(key)) {
    return key as Category;
  }
  if (
    key.includes("meal") || key.includes("food") || key.includes("식대") ||
    key.includes("식사") || key.includes("식비")
  ) {
    return "food";
  }
  if (
    key.includes("snack") || key.includes("cafe") || key.includes("coffee") ||
    key.includes("간식") || key.includes("카페")
  ) {
    return "snack";
  }
  if (
    key.includes("transport") || key.includes("fuel") || key.includes("parking") ||
    key.includes("교통") || key.includes("주유") || key.includes("주차")
  ) {
    return "transport";
  }
  if (key.includes("living") || key.includes("생활용품") || key.includes("생필품")) {
    return "living";
  }
  if (
    key.includes("health") || key.includes("의약") || key.includes("약국") ||
    key.includes("건강")
  ) {
    return "health";
  }
  if (
    key.includes("hous") || key.includes("utilit") || key.includes("주거") ||
    key.includes("공과금") || key.includes("관리비")
  ) {
    return "housing";
  }
  if (
    key.includes("suppl") || key.includes("소모품") || key.includes("비품") ||
    key.includes("업무")
  ) {
    return "supplies";
  }
  return "other";
}

function normalizeText(raw: unknown, maxLength: number): string {
  if (raw == null) return "";
  const text = String(raw).replace(/\s+/g, " ").trim();
  return text.length > maxLength ? text.slice(0, maxLength).trim() : text;
}

function normalizeResult(raw: Record<string, unknown>): NormalizedResult {
  return {
    used_on: normalizeDate(raw.used_on),
    amount: normalizeAmount(raw.amount),
    merchant_name: normalizeMerchantName(raw.merchant_name),
    category: normalizeCategory(raw.category),
    purpose: normalizeText(raw.purpose, 120),
  };
}

function extractJsonObject(text: string): Record<string, unknown> | null {
  const cleaned = text
    .trim()
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/i, "")
    .trim();
  const candidates = [cleaned];
  const start = cleaned.indexOf("{");
  const end = cleaned.lastIndexOf("}");
  if (start >= 0 && end > start) {
    candidates.push(cleaned.slice(start, end + 1));
  }
  for (const candidate of candidates) {
    try {
      const parsed = JSON.parse(candidate);
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        return parsed as Record<string, unknown>;
      }
    } catch {
      // 다음 후보를 시도한다.
    }
  }
  return null;
}

function normalizeMimeType(raw: unknown): string | null {
  const value = String(raw ?? "image/jpeg").trim().toLowerCase();
  if (value === "image/jpg") return "image/jpeg";
  if (/^image\/(jpeg|png|webp|heic|heif)$/.test(value)) return value;
  return null;
}

serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return errorResponse("method_not_allowed", "허용되지 않는 요청 방식입니다.", 405);
  }

  const apiKey = Deno.env.get("GEMINI_API_KEY");
  if (!apiKey) {
    return errorResponse(
      "server_not_configured",
      "AI 판독 서버 설정이 완료되지 않았습니다. 관리자에게 문의해 주세요.",
      500,
    );
  }

  let payload: Record<string, unknown>;
  try {
    const parsed = await req.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return errorResponse("invalid_request", "요청 형식이 올바르지 않습니다.", 400);
    }
    payload = parsed as Record<string, unknown>;
  } catch {
    return errorResponse("invalid_body", "요청 본문을 읽지 못했습니다.", 400);
  }

  const rawBase64 = typeof payload.imageBase64 === "string"
    ? payload.imageBase64
    : "";
  const imageBase64 = rawBase64.replace(/^data:[^;]+;base64,/i, "").replace(/\s+/g, "");
  if (!imageBase64) {
    return errorResponse("missing_image", "영수증 이미지가 없습니다. 사진을 다시 찍어 주세요.", 400);
  }
  if (imageBase64.length > 12_000_000) {
    return errorResponse("image_too_large", "영수증 이미지가 너무 큽니다. 사진을 다시 찍어 주세요.", 413);
  }
  const mimeType = normalizeMimeType(payload.mimeType);
  if (!mimeType) {
    return errorResponse(
      "unsupported_mime",
      "지원하지 않는 이미지 형식입니다. JPEG 또는 PNG 사진을 보내 주세요.",
      400,
    );
  }

  const requestBody = JSON.stringify({
    contents: [
      {
        role: "user",
        parts: [
          {
            inline_data: {
              mime_type: mimeType,
              data: imageBase64,
            },
          },
          { text: buildPrompt() },
        ],
      },
    ],
    generationConfig: {
      temperature: 0,
      responseMimeType: "application/json",
      responseSchema: RESPONSE_SCHEMA,
    },
  });

  let geminiResponse: Response | null = null;
  let lastStatus = 0;
  for (const model of GEMINI_MODELS) {
    try {
      const response = await fetch(geminiUrl(model), {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": apiKey,
        },
        body: requestBody,
      });
      if (response.ok) {
        geminiResponse = response;
        break;
      }
      lastStatus = response.status;
      const bodyText = await response.text();
      console.error(`Gemini API error (${model}):`, lastStatus, bodyText);
      // 이미지 요청 자체가 잘못됐거나 인증 문제면 다른 모델로 재시도해도 소용없다.
      if (lastStatus === 400 || lastStatus === 401 || lastStatus === 403) {
        break;
      }
    } catch (error) {
      lastStatus = 0;
      console.error(`Gemini request network error (${model}):`, error);
    }
  }

  if (!geminiResponse) {
    if (lastStatus === 400) {
      return errorResponse(
        "image_unreadable",
        "영수증 이미지를 판독할 수 없습니다. 사진을 다시 찍어 주세요.",
        400,
      );
    }
    if (lastStatus === 401 || lastStatus === 403) {
      return errorResponse(
        "server_config_problem",
        "AI 판독 서비스 설정에 문제가 있습니다. 관리자에게 문의해 주세요.",
        502,
      );
    }
    if (lastStatus === 429) {
      return errorResponse(
        "too_many_requests",
        "AI 판독 요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.",
        429,
      );
    }
    if (lastStatus === 503 || lastStatus === 500) {
      return errorResponse(
        "server_busy",
        "AI 판독 서버가 혼잡합니다. 잠시 후 다시 시도해 주세요.",
        503,
      );
    }
    if (lastStatus === 0) {
      return errorResponse(
        "server_unreachable",
        "AI 판독 서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.",
        502,
      );
    }
    return errorResponse(
      "scan_error",
      "AI 정밀 판독 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.",
      502,
    );
  }

  let geminiJson: Record<string, unknown>;
  try {
    geminiJson = await geminiResponse.json();
  } catch (error) {
    console.error("Gemini response JSON parse error:", error);
    return errorResponse(
      "result_unreadable",
      "AI 판독 결과를 읽지 못했습니다. 잠시 후 다시 시도해 주세요.",
      502,
    );
  }

  const candidates = geminiJson.candidates as
    | Array<{ content?: { parts?: Array<{ text?: string }> } }>
    | undefined;
  const parts = candidates?.[0]?.content?.parts ?? [];
  const text = parts.map((part) => part.text ?? "").join("").trim();
  if (!text) {
    const blockReason = String(geminiJson.promptFeedback ?? "");
    console.error("Gemini response has no text:", blockReason);
    return errorResponse(
      "no_text",
      "영수증을 판독하지 못했습니다. 사진을 밝게 다시 찍어 주세요.",
      422,
    );
  }

  const parsed = extractJsonObject(text);
  if (!parsed) {
    console.error("Gemini response is not JSON:", text.slice(0, 500));
    return errorResponse(
      "result_invalid",
      "AI 판독 결과를 정리하지 못했습니다. 잠시 후 다시 시도해 주세요.",
      502,
    );
  }

  return jsonResponse(normalizeResult(parsed), 200);
});
