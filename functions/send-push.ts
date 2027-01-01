// Reaya — FCM push sender (Supabase Edge Function)
// Called by the notifications trigger through pg_net, one notification at a time.
// Safe to call twice for the same notification: the push_deliveries row is claimed
// atomically before anything is sent.
const FIREBASE_PROJECT = "reaya-43ad0";
const enc = new TextEncoder();

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function b64urlStr(str: string): string {
  return b64url(enc.encode(str));
}

async function importPrivateKey(pem: string): Promise<CryptoKey> {
  const body = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s+/g, "");
  const raw = Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
  return await crypto.subtle.importKey(
    "pkcs8",
    raw,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
}

async function googleAccessToken(sa: { client_email: string; private_key: string }) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64urlStr(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64urlStr(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const key = await importPrivateKey(sa.private_key);
  const sig = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, enc.encode(`${header}.${claims}`)),
  );
  const assertion = `${header}.${claims}.${b64url(sig)}`;

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const err: any = new Error("oauth_failed");
    err.stage = "oauth";
    err.http = res.status;
    err.code = data?.error ?? "oauth_failed";
    err.detail = data?.error_description ?? JSON.stringify(data);
    throw err;
  }
  return data.access_token as string;
}

function restHeaders(extra: Record<string, string> = {}) {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return {
    apikey: key,
    Authorization: `Bearer ${key}`,
    "content-type": "application/json",
    ...extra,
  };
}

function restUrl(path: string) {
  return `${Deno.env.get("SUPABASE_URL")}${path}`;
}

async function log(row: Record<string, unknown>) {
  try {
    await fetch(restUrl("/rest/v1/push_send_log"), {
      method: "POST",
      headers: restHeaders({ Prefer: "return=minimal" }),
      body: JSON.stringify(row),
    });
  } catch (_e) {
    // logging must never break a send
  }
}

async function markDelivery(notificationId: string, patch: Record<string, unknown>) {
  await fetch(
    restUrl(`/rest/v1/push_deliveries?notification_id=eq.${notificationId}`),
    {
      method: "PATCH",
      headers: restHeaders({ Prefer: "return=minimal" }),
      body: JSON.stringify({ ...patch, updated_at: new Date().toISOString() }),
    },
  );
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  let notificationId = "";
  try {
    const body = await req.json();
    notificationId = String(body?.notification_id ?? "");
  } catch (_e) {
    return json({ error: "bad_json" }, 400);
  }
  if (!notificationId) return json({ error: "notification_id_required" }, 400);

  // 1. claim the delivery: only one caller can move it out of queued/failed
  const claimRes = await fetch(
    restUrl(
      `/rest/v1/push_deliveries?notification_id=eq.${notificationId}&status=in.(queued,failed)`,
    ),
    {
      method: "PATCH",
      headers: restHeaders({ Prefer: "return=representation" }),
      body: JSON.stringify({ status: "sending", updated_at: new Date().toISOString() }),
    },
  );
  const claimed = claimRes.ok ? await claimRes.json().catch(() => []) : [];
  if (!Array.isArray(claimed) || claimed.length === 0) {
    return json({ ok: true, skipped: "already_handled" });
  }

  // 2. the notification itself
  const nRes = await fetch(
    restUrl(
      `/rest/v1/notifications?id=eq.${notificationId}&select=id,user_id,title,message,type,link`,
    ),
    { headers: restHeaders() },
  );
  const rows = await nRes.json().catch(() => []);
  const note = Array.isArray(rows) ? rows[0] : null;
  if (!note) {
    await markDelivery(notificationId, { status: "failed", last_error: "notification_not_found" });
    await log({
      notification_id: notificationId,
      ok: false,
      error_code: "notification_not_found",
      error_message: "notification row missing",
    });
    return json({ ok: false, error: "notification_not_found" }, 404);
  }

  // 3. tokens for that user
  const tRes = await fetch(
    restUrl(`/rest/v1/push_tokens?user_id=eq.${note.user_id}&select=id,token,platform`),
    { headers: restHeaders() },
  );
  const tokens = await tRes.json().catch(() => []);
  if (!Array.isArray(tokens) || tokens.length === 0) {
    await markDelivery(notificationId, { status: "no_tokens", last_error: null });
    return json({ ok: true, sent: 0, reason: "no_tokens" });
  }

  // 4. service account
  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!raw) {
    await markDelivery(notificationId, { status: "failed", last_error: "no_service_account" });
    await log({
      notification_id: notificationId,
      user_id: note.user_id,
      ok: false,
      error_code: "no_service_account",
      error_message: "FIREBASE_SERVICE_ACCOUNT is not set",
    });
    return json({ ok: false, error: "no_service_account" }, 500);
  }

  let sa: { client_email: string; private_key: string };
  try {
    sa = JSON.parse(raw);
  } catch (_e) {
    await markDelivery(notificationId, { status: "failed", last_error: "service_account_not_json" });
    await log({
      notification_id: notificationId,
      user_id: note.user_id,
      ok: false,
      error_code: "service_account_not_json",
      error_message: "FIREBASE_SERVICE_ACCOUNT is not valid JSON",
    });
    return json({ ok: false, error: "service_account_not_json" }, 500);
  }

  let accessToken = "";
  try {
    accessToken = await googleAccessToken(sa);
  } catch (e: any) {
    const msg = `${e.code ?? "oauth_failed"}: ${e.detail ?? e.message}`;
    await markDelivery(notificationId, { status: "failed", last_error: `oauth: ${msg}` });
    await log({
      notification_id: notificationId,
      user_id: note.user_id,
      ok: false,
      http_status: e.http ?? null,
      error_code: "oauth_failed",
      error_message: msg,
    });
    return json({ ok: false, error: "oauth_failed", detail: msg }, 502);
  }

  // 5. send, token by token
  let sent = 0;
  const dead: string[] = [];
  const failures: Array<Record<string, unknown>> = [];

  for (const t of tokens) {
    const payload = {
      message: {
        token: t.token,
        notification: { title: note.title, body: note.message },
        data: {
          type: String(note.type ?? ""),
          link: String(note.link ?? ""),
          notification_id: notificationId,
        },
        android: { priority: "high" },
      },
    };
    let status = 0;
    let body: any = {};
    try {
      const res = await fetch(
        `https://fcm.googleapis.com/v1/projects/${FIREBASE_PROJECT}/messages:send`,
        {
          method: "POST",
          headers: {
            authorization: `Bearer ${accessToken}`,
            "content-type": "application/json",
          },
          body: JSON.stringify(payload),
        },
      );
      status = res.status;
      body = await res.json().catch(() => ({}));
    } catch (e: any) {
      status = 0;
      body = { error: { status: "NETWORK", message: String(e?.message ?? e) } };
    }

    const ok = status >= 200 && status < 300;
    const errStatus = body?.error?.status ?? null;
    const errMessage = body?.error?.message ?? null;

    if (ok) sent++;
    else {
      failures.push({ token: t.token.slice(0, 8) + "…", status, errStatus, errMessage });
      if (
        status === 404 ||
        errStatus === "UNREGISTERED" ||
        errStatus === "NOT_FOUND" ||
        errStatus === "INVALID_ARGUMENT"
      ) {
        dead.push(t.id);
      }
    }

    await log({
      notification_id: notificationId,
      user_id: note.user_id,
      token: t.token,
      ok,
      http_status: status,
      error_code: ok ? null : (errStatus ?? `http_${status}`),
      error_message: ok ? null : errMessage,
    });
  }

  if (dead.length) {
    await fetch(restUrl(`/rest/v1/push_tokens?id=in.(${dead.join(",")})`), {
      method: "DELETE",
      headers: restHeaders({ Prefer: "return=minimal" }),
    });
  }

  const allFailed = sent === 0 && tokens.length > 0;
  await markDelivery(notificationId, {
    status: allFailed ? "failed" : "sent",
    attempts: 1,
    last_error: allFailed ? JSON.stringify(failures[0] ?? {}).slice(0, 500) : null,
  });

  return json({
    ok: !allFailed,
    sent,
    failed: failures.length,
    dead_tokens_removed: dead.length,
    failures,
  });
});
