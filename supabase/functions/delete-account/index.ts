// DeliveryStat 1.0 – delete the authenticated user and cascade their shifts.
//
// Deploy with:
//   supabase functions deploy delete-account
//
// Required secrets (never bundled into the app):
//   SUPABASE_URL
//   SUPABASE_ANON_KEY
//   SUPABASE_SERVICE_ROLE_KEY
//
// Optional:
//   ALLOWED_ORIGIN – only needed if a browser client calls this function. The
//   iOS app sends no Origin header and needs no CORS grant, so leaving it unset
//   is the secure default.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const allowedOrigin = Deno.env.get("ALLOWED_ORIGIN");

/** The iOS app is a native client: no Origin header, no CORS grant needed. */
function corsHeaders(origin: string | null): Record<string, string> {
  const headers: Record<string, string> = {
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
  };

  // Only echo the origin when it was explicitly allow-listed, never "*".
  if (allowedOrigin && origin === allowedOrigin) {
    headers["Access-Control-Allow-Origin"] = allowedOrigin;
    headers["Vary"] = "Origin";
  }

  return headers;
}

Deno.serve(async (request) => {
  const origin = request.headers.get("Origin");
  const headers = corsHeaders(origin);

  if (request.method === "OPTIONS") {
    return new Response("ok", { headers });
  }

  // A GET/PUT reached from an embedded image or a naive client must never
  // delete an account (#35).
  if (request.method !== "POST") {
    return json({ error: "Method not allowed" }, 405, headers);
  }

  try {
    const authorization = request.headers.get("Authorization");
    if (!authorization) {
      return json({ error: "Missing Authorization header" }, 401, headers);
    }

    const supabaseURL = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

    if (!supabaseURL || !anonKey || !serviceRoleKey) {
      return json({ error: "Server configuration is incomplete" }, 500, headers);
    }

    // Verify the caller with their own JWT, then delete with the service role.
    const userClient = createClient(supabaseURL, anonKey, {
      global: { headers: { Authorization: authorization } },
    });

    const {
      data: { user },
      error: userError,
    } = await userClient.auth.getUser();

    if (userError || !user) {
      return json({ error: "Invalid session" }, 401, headers);
    }

    const adminClient = createClient(supabaseURL, serviceRoleKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    // Audit trail: the Supabase function logs show who deleted their account and
    // when. No tokens or personal data beyond the id.
    console.log(
      JSON.stringify({
        event: "delete-account",
        userId: user.id,
        at: new Date().toISOString(),
      }),
    );

    const { error: deleteError } = await adminClient.auth.admin.deleteUser(user.id);
    if (deleteError) {
      console.error(
        JSON.stringify({ event: "delete-account-failed", userId: user.id, message: deleteError.message }),
      );
      return json({ error: deleteError.message }, 500, headers);
    }

    // `public.shifts.user_id` references auth.users(id) on delete cascade.
    return json({ ok: true, userId: user.id }, 200, headers);
  } catch (error) {
    console.error(
      JSON.stringify({
        event: "delete-account-error",
        message: error instanceof Error ? error.message : "Unexpected error",
      }),
    );
    return json({ error: error instanceof Error ? error.message : "Unexpected error" }, 500, headers);
  }
});

function json(body: unknown, status: number, headers: Record<string, string>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...headers, "Content-Type": "application/json" },
  });
}
