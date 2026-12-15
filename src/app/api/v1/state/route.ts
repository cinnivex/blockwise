import { apiError, apiOk, authenticate } from "@/lib/api/auth";
import { timerState } from "@/lib/timer/core";

/**
 * Everything the Mac app shows: the running timer, active categories, and the
 * entries that overlap [from, to) (the app passes its local "today").
 */
export async function GET(request: Request) {
  const user = await authenticate(request);
  if (user instanceof Response) return user;

  const url = new URL(request.url);
  const from = url.searchParams.get("from") ?? "";
  const to = url.searchParams.get("to") ?? "";
  if (Number.isNaN(Date.parse(from)) || Number.isNaN(Date.parse(to)) || Date.parse(to) <= Date.parse(from)) {
    return apiError(400, "Pass a valid from/to time range.");
  }

  const timer = await timerState(user.db);
  if (!timer.ok) return apiError(500, timer.error);

  const [{ data: categories, error: catError }, { data: entries, error: entryError }] = await Promise.all([
    user.db
      .from("categories")
      .select("id, name, color, description")
      .eq("archived", false)
      .order("created_at", { ascending: true }),
    user.db
      .from("time_entries")
      .select("id, category_id, started_at, ended_at, mode, planned_seconds, note, category:categories(id, name, color)")
      .lt("started_at", new Date(Date.parse(to)).toISOString())
      .or(`ended_at.gt."${new Date(Date.parse(from)).toISOString()}",ended_at.is.null`)
      .order("started_at", { ascending: true }),
  ]);
  if (catError || entryError) {
    console.error("api state failed:", catError?.message ?? entryError?.message);
    return apiError(500, "Couldn't load your day. Try again.");
  }

  return apiOk({
    email: user.email,
    serverNow: timer.serverNow,
    running: timer.running,
    categories: categories ?? [],
    entries: entries ?? [],
  });
}
