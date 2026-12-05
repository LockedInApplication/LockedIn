export type WorkspaceView = "home" | "talk" | "check-ins" | "conversations" | "atlas" | "roadmap" | "chapters" | "memories" | "room-to-talk" | "our-week" | "little-pal" | "options";
export const workspaceHref = (view: WorkspaceView) => view === "home" ? "/journey" : `/journey?view=${view}`;
export const ourWeekSource = "our-week";
export const ourWeekHref = workspaceHref(ourWeekSource);
export const manageTogetherHref = workspaceHref("options");
export const manageTogetherSource = "manage-together";
export const chatSafetyAnchor = "chat-safety";
export const discoveryVisibilityAnchor = "discovery-visibility";
export const discoveryVisibilityHref = `/discover/profile#${discoveryVisibilityAnchor}`;
export const togetherReportingProfileAnchor = "together-reporting";
export const togetherReportingProfileHref = `/profile#${togetherReportingProfileAnchor}`;
export const togetherChatSafetyHref = (conversationId: string) =>
  `/messages/${encodeURIComponent(conversationId)}?from=${manageTogetherSource}#${chatSafetyAnchor}`;
export const checkInsHref = workspaceHref("check-ins");
export const currentCheckInHref = `${checkInsHref}#current-action`;
export const conversationTopicAnchor = "your-topic";
export const conversationTopicHref = `/journey?view=conversations#${conversationTopicAnchor}`;

export function ourWeekDetailHref(href: string) {
  const url = new URL(href, "http://localhost");
  url.searchParams.set("from", ourWeekSource);
  return `${url.pathname}${url.search}${url.hash}`;
}

export function roomToTalkHref(destination?: { shelf?: string; topic?: string }) {
  const query = new URLSearchParams({ view: "room-to-talk" });
  if (destination?.topic) query.set("topic", destination.topic);
  else if (destination?.shelf) query.set("shelf", destination.shelf);
  return `/journey?${query}`;
}

export function getWorkspaceView(search: string, hash = ""): WorkspaceView {
  const view = new URLSearchParams(search).get("view");
  switch (view) {
    case "talk":
    case "check-ins":
    case "conversations":
    case "atlas":
    case "roadmap":
    case "chapters":
    case "memories":
    case "room-to-talk":
    case "our-week":
    case "little-pal":
    case "options":
      return view;
    default:
      // Older notifications and bookmarks pointed at the check-in on Home.
      if ((view === null || view === "home") && hash === "#current-action") return "check-ins";
      return "home";
  }
}

export function workspaceBack(view: WorkspaceView, from?: string): { view: WorkspaceView; label: string } {
  if (from === ourWeekSource && (view === "roadmap" || view === "memories")) {
    return { view: "our-week", label: "Our Week Together" };
  }
  switch (view) {
    case "conversations":
    case "chapters":
      return { view: "check-ins", label: "Check-ins" };
    case "room-to-talk":
    case "check-ins":
    case "atlas":
      return { view: "talk", label: "Talk" };
    default:
      return { view: "home", label: "Together" };
  }
}

export function workspaceViewUrl(currentUrl: string, view: WorkspaceView): string {
  const url = new URL(currentUrl, "http://localhost");
  url.searchParams.delete("suggestion");
  if (url.searchParams.get("from") === ourWeekSource && url.searchParams.get("view") !== view) url.searchParams.delete("from");
  if (url.searchParams.get("view") === "room-to-talk" && view !== "room-to-talk") {
    for (const key of ["shelf", "topic"]) url.searchParams.delete(key);
  }
  if (view === "home") url.searchParams.delete("view");
  else url.searchParams.set("view", view);
  if (view !== "check-ins" && url.hash === "#current-action") url.hash = "";
  if (view !== "conversations" && url.hash === `#${conversationTopicAnchor}`) url.hash = "";
  if (view !== "roadmap" && url.hash.startsWith("#step-")) url.hash = "";
  if (view !== "memories" && /^#memory-(plan|photo|envelope)\//.test(url.hash)) url.hash = "";
  return `${url.pathname}${url.search}${url.hash}`;
}
