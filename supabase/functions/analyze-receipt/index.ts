// 서버 측 AI 구조화 함수 템플릿.
// 배포 후 앱에서 OCR 텍스트를 전달하고, AI_PROVIDER_API_KEY는 Supabase Function Secret에만 저장하세요.
// 실제 AI 공급자 API 호출은 공급자 선택 후 이 파일에 연결해야 합니다.
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

serve(async (req) => {
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const auth = req.headers.get("Authorization");
  if (!auth) return new Response("Unauthorized", { status: 401 });
  const { ocr_text } = await req.json();
  if (typeof ocr_text !== "string" || !ocr_text.trim()) {
    return Response.json({ error: "ocr_text is required" }, { status: 400 });
  }

  // TODO: Verify Supabase JWT/user and call selected AI provider here.
  // Expected JSON schema:
  // { used_on:"YYYY-MM-DD"|null, amount:number|null, merchant_name:string|null,
  //   category:"meal"|"snack"|"fuel"|"parking"|"other", confidence:number,
  //   evidence:{date:string|null,amount:string|null,category:string|null} }
  // Never accept AI output as final without user confirmation.
  return Response.json({
    status: "needs_ai_provider_configuration",
    message: "AI 공급자 연동 전 단계입니다. 현재 앱은 기기 내 OCR과 규칙 기반 1차 분류를 사용합니다."
  });
});
