import { JourneyApiError, journeyRequest } from "../journey/journey.client";

export const jars = {
  ours: "Our Jar", adventures: "Little Adventures", budget: "Under $30",
  home: "Stay In", distance: "Miles Apart", surprise: "Surprise Me", someday: "Someday",
};
export type Jar = keyof typeof jars;
export type Slip = { id: string; jar: Jar; title: string; note: string; yours: boolean; sealed: boolean; saved: boolean };
export type Shelf = { ownerId: string; ready: number; last: string | null; items: Slip[] };
type Change = { action: "add"; id: string; jar: Jar; title: string; note: string } |
  { action: "draw"; jar: Jar } | { action: "save"; id: string; saved: boolean } | { action: "remove"; id: string };

export async function dateJar(relationshipId: string, userId: string, change?: Change, signal?: AbortSignal) {
  const result = await journeyRequest<Shelf>(`/api/journey/relationships/${encodeURIComponent(relationshipId)}/date-jar`, {
    cache: "no-store", signal,
    ...(change ? { method: "POST", headers: { "x-roadmap-owner": userId }, body: JSON.stringify(change) } : {}),
  });
  if (result.ownerId !== userId) throw new JourneyApiError("Account changed. Reload to continue.", 409);
  return result;
}
