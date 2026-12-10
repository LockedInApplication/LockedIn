import { z } from "zod";
import type { DenCommand, DenState } from "./den-workshop.rules.js";

const key = z.string().min(1).max(32);
const revision = z.number().int().min(0).max(2_000_000_000);
const colors = z.strictObject({ whole: key, accent: key, bed: key, quilt: key });
const placement = z.strictObject({ itemId: key, finishId: key, x: z.number().int().min(0).max(960),
  y: z.number().int().min(0).max(480), spot: key.optional() });
const proposalId = z.uuid();
const header = { id: proposalId, proposerId: z.string().min(1) };
const proposal = z.discriminatedUnion("kind", [
  z.strictObject({ ...header, kind: z.literal("paint"), colors }),
  z.strictObject({ ...header, kind: z.literal("purchase"), placement, quotedCost: z.number().int().positive() }),
]);
export const denCommand: z.ZodType<DenCommand> = z.discriminatedUnion("action", [
  z.strictObject({ action: z.literal("proposePaint"), revision, colors }),
  z.strictObject({ action: z.enum(["editItem", "placeFree", "proposePurchase"]), revision, placement }),
  z.strictObject({ action: z.enum(["approve", "decline", "withdraw"]), revision, proposalId }),
]);
export const denStored: z.ZodType<DenState> = z.object({
  revision, tokens: z.number().int().nonnegative(), colors, items: z.array(placement).max(64), proposal: proposal.nullable(),
});
