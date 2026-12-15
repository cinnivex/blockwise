import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Category, TimeEntry, TimerMode } from "@/lib/types";

// Timer rules shared by the website (server actions, cookie login) and the
// Mac app API (/api/v1, token login). Each function takes a Supabase client
// that is already signed in as the user, so row-level security applies.

/** Sessions shorter than this are treated as accidental clicks and not kept. */
const MIN_SESSION_MS = 5_000;
/** Longest countdown we accept: 12 hours. */
const MAX_COUNTDOWN_S = 12 * 60 * 60;

export type RunningTimer = {
  entry: TimeEntry;
  category: Pick<Category, "id" | "name" | "color">;
};

export type TimerResult =
  | { ok: true; running: RunningTimer | null; serverNow: number }
  | { ok: false; error: string; serverNow: number };

export const timerFail = (error: string): TimerResult => ({ ok: false, error, serverNow: Date.now() });

/** When a countdown entry should end, or null for a stopwatch. */
function plannedEnd(entry: Pick<TimeEntry, "started_at" | "planned_seconds" | "mode">): number | null {
  if (entry.mode !== "countdown" || !entry.planned_seconds) return null;
  return Date.parse(entry.started_at) + entry.planned_seconds * 1000;
}

/**
 * Close the user's open entry (if any). Countdowns end at their planned time at
 * the latest; entries under 5 seconds are deleted instead of saved.
 */
async function closeOpenEntry(db: SupabaseClient, at: number): Promise<void> {
  const { data: open } = await db
    .from("time_entries")
    .select("id, started_at, mode, planned_seconds")
    .is("ended_at", null)
    .maybeSingle();
  if (!open) return;

  const end = Math.min(at, plannedEnd(open) ?? Infinity);
  if (end - Date.parse(open.started_at) < MIN_SESSION_MS) {
    await db.from("time_entries").delete().eq("id", open.id).is("ended_at", null);
  } else {
    await db
      .from("time_entries")
      .update({ ended_at: new Date(end).toISOString() })
      .eq("id", open.id)
      .is("ended_at", null);
  }
}

async function loadRunning(db: SupabaseClient): Promise<RunningTimer | null> {
  const { data } = await db
    .from("time_entries")
    .select("*, category:categories(id, name, color)")
    .is("ended_at", null)
    .maybeSingle();
  if (!data) return null;
  const { category, ...entry } = data as TimeEntry & { category: RunningTimer["category"] };
  return { entry, category };
}

/** Current timer, after closing any countdown that ran out while nothing was open. */
export async function timerState(db: SupabaseClient): Promise<TimerResult> {
  const running = await loadRunning(db);
  if (running) {
    const end = plannedEnd(running.entry);
    if (end !== null && end <= Date.now()) {
      await closeOpenEntry(db, end);
      return { ok: true, running: null, serverNow: Date.now() };
    }
  }
  return { ok: true, running, serverNow: Date.now() };
}

export async function timerStart(
  db: SupabaseClient,
  input: { categoryId: string; mode: TimerMode; plannedSeconds?: number },
): Promise<TimerResult> {
  const { categoryId, mode } = input;
  const plannedSeconds = mode === "countdown" ? Math.round(input.plannedSeconds ?? 0) : null;
  if (mode !== "stopwatch" && mode !== "countdown") return timerFail("Unknown timer mode.");
  if (typeof categoryId !== "string" || !categoryId) return timerFail("Pick one of your active categories.");
  if (mode === "countdown" && (!plannedSeconds || plannedSeconds < 1 || plannedSeconds > MAX_COUNTDOWN_S)) {
    return timerFail("Countdown length must be between 1 minute and 12 hours.");
  }

  const { data: category } = await db
    .from("categories")
    .select("id, archived")
    .eq("id", categoryId)
    .maybeSingle();
  if (!category || category.archived) return timerFail("Pick one of your active categories.");

  // Only one timer at a time: starting a new one stops the current one first.
  const now = Date.now();
  await closeOpenEntry(db, now);

  const { error } = await db.from("time_entries").insert({
    category_id: categoryId,
    started_at: new Date(now).toISOString(),
    mode,
    planned_seconds: plannedSeconds,
  });
  if (error) {
    console.error("startTimer insert failed:", error.message);
    return timerFail("Couldn't start the timer. Please try again.");
  }

  return { ok: true, running: await loadRunning(db), serverNow: Date.now() };
}

/** Stop (or pause) the running timer, saving it as a time entry. */
export async function timerStop(db: SupabaseClient): Promise<TimerResult> {
  await closeOpenEntry(db, Date.now());
  return { ok: true, running: null, serverNow: Date.now() };
}
