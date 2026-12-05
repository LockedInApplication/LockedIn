import { withLockedTogether } from "../relationships/locked-together.service.js";
import { dropPiece, newMatch } from "./connect-four.js";
import { LittlePalChanged, LittlePalUnavailable } from "./little-pal.service.js";

export type GameCommand =
  | { action: "start" | "feed"; revision: number }
  | { action: "drop"; revision: number; column: number };

export async function littlePalGame(relationshipId: string, actorId: string, command?: GameCommand) {
  const { value } = await withLockedTogether(relationshipId, actorId, () => new LittlePalUnavailable(), async (tx, partnerId) => {
    const where = { relationshipId };
    const pal = await tx.littlePal.findUnique({ where });
    let starter = pal?.gameStarterId ?? null;
    let moves = pal?.gameMoves ?? [];
    let revision = pal?.gameRevision ?? 0;
    let treats = pal?.foxTreats ?? 0;
    let match = starter ? moves.reduce((board, column, index) => dropPiece(board, index % 2 ? 2 : 1, column), newMatch()) : null;
    const player = () => starter === null ? null : actorId === starter ? 1 : 2;
    // Stable pair order, independent of who starts a particular match.
    const own = actorId < partnerId ? 0 : 1;
    const owned = [pal?.foxTreatsFirst ?? 0, pal?.foxTreatsSecond ?? 0];
    const winner = () => match?.result === 1 || match?.result === 2
      ? (match.result === player() ? own : 1 - own) : null;
    if (!pal?.foxTreatsClassified && treats > 0) {
      const previousWinner = winner();
      // Legacy treats have no history. Reserve one for the known last winner.
      if (previousWinner !== null) owned[previousWinner] = 1;
    }
    const shared = () => treats - owned[0]! - owned[1]!;
    const feedable = () => owned[own]! + shared();
    if (command) {
      if (!pal?.species || command.revision !== revision) throw new LittlePalChanged();
      switch (command.action) {
        case "start":
          if (match?.turn != null) throw new LittlePalChanged();
          starter = actorId;
          moves = [];
          match = newMatch();
          break;
        case "drop": {
          const seat = player();
          if (!match || seat === null) throw new LittlePalChanged();
          try { match = dropPiece(match, seat, command.column); }
          catch { throw new LittlePalChanged(); }
          moves = [...moves, command.column];
          if (match.treatEarned) {
            treats++;
            const owner = winner();
            if (owner !== null) owned[owner] = owned[owner]! + 1;
          }
          break;
        }
        case "feed":
          if (feedable() < 1) throw new LittlePalChanged();
          if (owned[own]! > 0) owned[own] = owned[own]! - 1;
          treats--;
          break;
      }
      revision++;
      await tx.littlePal.update({ where, data: { gameStarterId: starter, gameMoves: moves, gameRevision: revision,
        foxTreats: treats, foxTreatsFirst: owned[0], foxTreatsSecond: owned[1], foxTreatsClassified: true } });
    }
    return { revision, player: player(), match, treats, feedableTreats: feedable(), canPlay: !!pal?.species };
  });
  return value;
}
