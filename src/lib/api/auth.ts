import "server-only";
import { createClient as createSupabaseClient, type SupabaseClient } from "@supabase/supabase-js";
import { connection, NextResponse } from "next/server";
import { isSupabaseConfigured, supabaseKey, supabaseUrl } from "@/lib/supabase/env";

export type ApiUser = { id: string; email: string | null; db: SupabaseClient };

/** JSON error in the shape the Mac app expects: { error: "..." }. */
export function apiError(status: number, error: string) {
  return NextResponse.json({ error }, { status, headers: { "Cache-Control": "no-store" } });
}

export function apiOk(body: unknown) {
  return NextResponse.json(body, { headers: { "Cache-Control": "no-store" } });
}

/**
 * Signs the request in from its "Authorization: Bearer <access token>" header
 * (a Supabase session token from the Mac app). Returns a database client that
 * acts as that user, so row-level security limits it to their own rows.
 */
export async function authenticate(request: Request): Promise<ApiUser | Response> {
  await connection(); // per-request work, never prerendered
  if (!isSupabaseConfigured) return apiError(503, "Blockwise isn't connected to its database yet.");

  const header = request.headers.get("authorization") ?? "";
  const token = header.match(/^Bearer\s+(.+)$/i)?.[1]?.trim();
  if (!token) return apiError(401, "Sign in to continue.");

  const db = createSupabaseClient(supabaseUrl, supabaseKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });

  // Verifies the token's signature and expiry.
  const { data, error } = await db.auth.getClaims(token);
  const claims = data?.claims;
  if (error || !claims?.sub) return apiError(401, "Your session expired. Sign in again.");

  return { id: claims.sub, email: (claims.email as string | undefined) ?? null, db };
}
