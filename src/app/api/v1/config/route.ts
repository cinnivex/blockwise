import { connection } from "next/server";
import { apiError, apiOk } from "@/lib/api/auth";
import { isSupabaseConfigured, supabaseKey, supabaseUrl } from "@/lib/supabase/env";

/**
 * Public settings the Mac app needs to sign in. Both values are already public
 * (they ship in the website's JavaScript); row-level security protects the data.
 */
export async function GET() {
  await connection();
  if (!isSupabaseConfigured) return apiError(503, "Blockwise isn't connected to its database yet.");
  return apiOk({ supabaseUrl, supabaseKey, apiVersion: 1 });
}
