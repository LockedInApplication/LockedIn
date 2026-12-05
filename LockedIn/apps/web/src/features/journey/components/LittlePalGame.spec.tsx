import { expect, test } from "vitest";
import { gameStatus } from "./LittlePalGame";

test("reports turns and results from the current partner’s perspective", () => {
  const game = { revision: 1, player: 2 as const, treats: 0, canPlay: true, match: null };
  expect(gameStatus(game)).toContain("earn a fox treat");
  expect(gameStatus({ ...game, match: { cells: [], turn: 1, result: null } })).toBe("Waiting for your partner");
  expect(gameStatus({ ...game, match: { cells: [], turn: 2, result: null } })).toBe("Your turn");
  expect(gameStatus({ ...game, match: { cells: [], turn: null, result: "draw" } })).toBe("It’s a draw!");
  expect(gameStatus({ ...game, match: { cells: [], turn: null, result: 2 } })).toBe("You won!");
});
