import type { JourneyApiError } from "../journey.client";

export async function refreshLittlePalConflict<T>(
  cause: JourneyApiError, signal: AbortSignal,
  read: (signal: AbortSignal) => Promise<T>, hide: () => void, install: (value: T) => void,
) {
  if (signal.aborted) return;
  if (cause.code !== "LITTLE_PAL_CHANGED") hide();
  try {
    const fresh = await read(signal);
    if (!signal.aborted) install(fresh);
  } catch {
    if (!signal.aborted) hide();
  }
}
