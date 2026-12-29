// ============================================================================
// CARAK – كارك | Supabase Client & Auth Session Helpers
// ============================================================================

(function () {
  if (window.carakDb) return;

  const cfg = window.CARAK_CONFIG || {};
  const isConfigured =
    Boolean(cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY) &&
    !cfg.SUPABASE_URL.includes("your-project-id") &&
    !cfg.SUPABASE_ANON_KEY.includes("your-anon-key");

  let client = null;
  if (isConfigured && window.supabase && typeof window.supabase.createClient === "function") {
    client = window.supabase.createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY);
  } else if (!isConfigured) {
    window.carakDbError = "SUPABASE_ANON_KEY is not configured in js/config.js";
  }

  window.carakDb = client;
  window.isSupabaseConfigured = () => Boolean(client);

  window.getCurrentUser = async () => {
    if (!client) return null;
    const { data } = await client.auth.getUser();
    return data?.user || null;
  };

  window.getSiteSettings = async () => {
    if (!client) return null;
    const { data } = await client.from("site_settings").select("*").eq("id", 1).maybeSingle();
    return data || null;
  };

  window.escHtml = (str) => {
    if (str === null || str === undefined) return "";
    return String(str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  };
})();
