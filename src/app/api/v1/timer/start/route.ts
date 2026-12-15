import { apiError, apiOk, authenticate } from "@/lib/api/auth";
import { timerStart } from "@/lib/timer/core";
import type { TimerMode } from "@/lib/types";

export async function POST(request: Request) {
  const user = await authenticate(request);
  if (user instanceof Response) return user;

  let body: { categoryId?: unknown; mode?: unknown; plannedSeconds?: unknown };
  try {
    body = await request.json();
  } catch {
    return apiError(400, "Send a JSON body.");
  }

  const result = await timerStart(user.db, {
    categoryId: String(body.categoryId ?? ""),
    mode: body.mode as TimerMode,
    plannedSeconds: typeof body.plannedSeconds === "number" ? body.plannedSeconds : undefined,
  });
  if (!result.ok) return apiError(400, result.error);
  return apiOk(result);
}
