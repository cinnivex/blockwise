"use server";

import { createClient } from "@/lib/supabase/server";
import { getSessionUser } from "@/lib/supabase/user";
import type { TimerMode } from "@/lib/types";
import { timerFail, timerStart, timerState, timerStop, type TimerResult } from "./core";

// Website entry points (cookie login). The rules live in ./core, shared with
// the Mac app API in src/app/api/v1.

export type { RunningTimer, TimerResult } from "./core";

const EXPIRED = "Your session expired. Log in again.";

/** Current timer, after closing any countdown that ran out while the tab was closed. */
export async function getTimerState(): Promise<TimerResult> {
  if (!(await getSessionUser())) return timerFail(EXPIRED);
  return timerState(await createClient());
}

export async function startTimer(input: {
  categoryId: string;
  mode: TimerMode;
  plannedSeconds?: number;
}): Promise<TimerResult> {
  if (!(await getSessionUser())) return timerFail(EXPIRED);
  return timerStart(await createClient(), input);
}

/** Stop (or pause) the running timer, saving it as a time entry. */
export async function stopTimer(): Promise<TimerResult> {
  if (!(await getSessionUser())) return timerFail(EXPIRED);
  return timerStop(await createClient());
}
