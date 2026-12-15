import { apiOk, authenticate } from "@/lib/api/auth";
import { timerStop } from "@/lib/timer/core";

/** Stop (or pause) the running timer; the session is saved as a time entry. */
export async function POST(request: Request) {
  const user = await authenticate(request);
  if (user instanceof Response) return user;
  return apiOk(await timerStop(user.db));
}
