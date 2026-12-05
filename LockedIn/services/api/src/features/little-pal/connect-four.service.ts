import { withLockedTogether } from "../relationships/locked-together.service.js";
import { dropPiece, newMatch } from "./connect-four.js";
import { LittlePalChanged, LittlePalUnavailable } from "./little-pal.service.js";

export type GameCommand =
  | { action: "start" | "feed"; revision: number }
  | { action: "drop"; revision: number; column: number };

export async function littlePalGame(relationshipId: string, actorId: string, command?: GameCommand) {
  const { value } = await withLockedTogether(relationshipId, actorId, () => new LittlePalUnavailable(), async tx => {
    const where = { relationshipId };
    const pal = await tx.littlePal.findUnique({ where });
    let starter = pal?.gameStarterId ?? null;
    let moves = pal?.gameMoves ?? [];
    let revision = pal?.gameRevision ?? 0;
    let treats = pal?.foxTreats ?? 0;
    let match = starter ? moves.reduce((board, column, index) => dropPiece(board, index % 2 ? 2 : 1, column), newMatch()) : null;
    const player = () => starter === null ? null : actorId === starter ? 1 : 2;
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
          if (match.treatEarned) treats++;
          break;
        }
        case "feed":
          if (treats < 1) throw new LittlePalChanged();
          treats--;
          break;
      }
      revision++;
      await tx.littlePal.update({ where, data: { gameStarterId: starter, gameMoves: moves, gameRevision: revision, foxTreats: treats } });
    }
    return { revision, player: player(), match, treats, canPlay: !!pal?.species };
  });
  return value;
}
