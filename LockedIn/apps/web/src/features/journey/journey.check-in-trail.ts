import { conversationTopicHref, workspaceHref } from "./journey.navigation";
import { getNextAction } from "./journey.next-action";
import type { JourneyOverview } from "./journey.types";

export const trailStops = [
  ["Topic", "Pick a topic"], ["Reflect", "Reflect privately"], ["Share", "Choose what to share"],
  ["Plan", "Agree on a next step"], ["Revisit", "Revisit together"],
] as const;

type TrailAction = {
  stop: number;
  title: string;
  description: string;
  label: string;
  href: string;
  waiting?: boolean;
  otherTopic?: string;
};

export function getCheckInTrail(overview: JourneyOverview): TrailAction | null {
  const action = getNextAction(overview);
  if (!action) return null;
  const { session } = overview;
  if (!session || !session.bothRevealed) {
    const stop = !session ? 0 : session.ownResponse && session.partnerState.submitted ? 2 : 1;
    const starting = !session && !overview.conversationSelection?.ownChoice.submitted && !overview.conversationSelection?.partnerChoice.submitted;
    const title = starting ? "Pick a topic" : !session ? action.title : !session.ownResponse ? "Reflect privately" :
      action.waiting ? stop === 1 ? "Your reflection is saved" : "You chose what to share" : action.title;
    return {
      stop, waiting: action.waiting,
      title,
      description: starting ? "What would feel good to talk about together?" : action.description,
      label: starting ? "Choose a topic" : action.buttonLabel,
      href: action.target === "current" ? "#current-action" : conversationTopicHref,
    };
  }

  const otherTopic = action.buttonLabel;
  const roadmapHref = workspaceHref("roadmap");
  const roadmap = (id: string) => `${roadmapHref}#step-${encodeURIComponent(id)}`;
  const complete = {
    stop: trailStops.length, title: "Check-in complete",
    description: "You both reflected on your next steps. Start a new conversation whenever you’re ready.",
    label: action.buttonLabel, href: conversationTopicHref,
  };
  // Roadmap entries span the relationship and don't identify their source check-in.
  // With history, rely on the active session's status and don't guess a specific item.
  if (overview.checkInHistory.length) {
    if (session.status === "REFLECTED") return complete;
    if (session.status === "ACTION_CHOSEN") return {
      stop: 4, otherTopic, title: "Revisit together", href: roadmapHref,
      description: "Open your Roadmap to see which next steps are ready to revisit.",
      label: "Open Roadmap",
    };
    return {
      stop: 3, otherTopic, title: "Agree on a next step",
      description: session.proposals.length ? "Review suggestions or add one for this check-in in your Roadmap." :
        "Choose one small thing you’d both like to try.",
      label: session.proposals.length ? "Open Roadmap" : "Suggest a next step",
      href: session.proposals.length ? roadmapHref : roadmap("propose"),
    };
  }

  const proposal = session.proposals.find(item => !item.proposedByCurrentUser) ?? session.proposals[0];
  const unfinished = session.nextSteps.filter(step => !step.ownReflection || !step.partnerReflection.submitted);
  if (!session.nextSteps.length || (proposal && (!proposal.proposedByCurrentUser || !unfinished.length))) {
    return {
      stop: 3, otherTopic, title: "Agree on a next step",
      description: proposal ? (proposal.proposedByCurrentUser ? "Your partner can review the step you suggested." :
        "Your partner suggested a next step. You can decide together whether to try it.") :
        "Choose one small thing you’d both like to try.",
      label: proposal ? (proposal.proposedByCurrentUser ? "View your suggestion" : "Review their suggestion") : "Suggest a next step",
      href: roadmap(proposal?.id ?? "propose"), waiting: proposal?.proposedByCurrentUser,
    };
  }

  const revisit = unfinished.find(step => !step.ownReflection && step.reflectionAvailable) ?? unfinished[0];
  if (revisit) {
    return {
      stop: 4, otherTopic, title: "Revisit together", href: roadmap(revisit.id),
      description: revisit.ownReflection ? "Your revisit reflection is private until your partner submits theirs." :
        revisit.reflectionAvailable ? "Take a moment to reflect on what you tried." :
        "You can reflect when your agreed revisit opens.",
      label: !revisit.ownReflection && revisit.reflectionAvailable ? "Reflect on this step" : "View your next step",
      waiting: Boolean(revisit.ownReflection),
    };
  }
  return complete;
}
