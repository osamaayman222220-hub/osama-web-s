// ============================================================================
// CARAK – كارك | Supabase Edge Function: carak-ai
// Calls Gemini API securely from server-side using GEMINI_API_KEY secret.
// Deploy with: supabase functions deploy carak-ai
// Set secret:  supabase secrets set GEMINI_API_KEY=your_key
// ============================================================================

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const { message, locale = "ar" } = await req.json();
    const apiKey = Deno.env.get("GEMINI_API_KEY");
    if (!apiKey) {
      return new Response(
        JSON.stringify({ error: "GEMINI_API_KEY not configured on server", fallback: true }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const supabaseAnon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const sb = createClient(supabaseUrl, supabaseAnon);

    const [{ data: services }, { data: plans }] = await Promise.all([
      sb.from("services").select("name_ar, price_egp, duration_minutes").eq("is_active", true).limit(10),
      sb.from("membership_plans").select("name_ar, monthly_price_egp, quarterly_price_egp, yearly_price_egp").eq("is_active", true),
    ]);

    const sysPrompt = `أنت المساعد الذكي CARAK AI لمنصة CARAK – كارك لخدمات السيارات في مصر.
تحدث باللهجة المصرية الواضحة والمهذبة (أو الإنجليزية إذا سألك العميل بالإنجليزية).
الخدمات المتاحة في قاعدة البيانات: ${JSON.stringify(services || [])}.
باقات الاشتراك: ${JSON.stringify(plans || [])}.
لا تخترع أسعاراً غير موجودة. وجّه العميل للصفحة المناسبة (services.html للخدمات، wash.html للمغسلة، oil-service.html لتغيير الزيت، products.html للمتجر، part-search.html لطلب قطعة بصورة، roadside.html للطوارئ، membership.html للاشتراكات).`;

    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=${apiKey}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          contents: [{ role: "user", parts: [{ text: `${sysPrompt}\n\nسؤال العميل (${locale}): ${message}` }] }],
        }),
      }
    );

    const json = await res.json();
    const reply = json?.candidates?.[0]?.content?.parts?.[0]?.text || null;
    return new Response(JSON.stringify({ reply }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err), fallback: true }), {
      status: 200,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
