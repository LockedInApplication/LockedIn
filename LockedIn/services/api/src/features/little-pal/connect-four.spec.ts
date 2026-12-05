import { expect, it } from "vitest";
import { dropPiece, newMatch } from "./connect-four.js";

it("drops pieces from the bottom and awards one treat for a finished match", () => {
  let match = newMatch();
  for (const [index, column] of [0, 1, 0, 1, 0, 1, 0].entries()) {
    match = dropPiece(match, index % 2 === 0 ? 1 : 2, column);
  }
  expect(match.cells.map(row => row[0])).toEqual([0, 0, 1, 1, 1, 1]);
  expect(match.result).toBe(1);
  expect(match.treatEarned).toBe(true);
  expect(() => dropPiece(match, 2, 1)).toThrow();
});

it("rejects wrong turns, invalid columns, and full columns", () => {
  let match = newMatch();
  expect(() => dropPiece(match, 2, 0)).toThrow();
  for (const column of [-1, 7, 1.5, NaN]) expect(() => dropPiece(match, 1, column)).toThrow();
  for (let i = 0; i < 6; i++) match = dropPiece(match, i % 2 === 0 ? 1 : 2, 0);
  expect(() => dropPiece(match, 1, 0)).toThrow();
  expect(match.turn).toBe(1);
});

it.each([
  [[0, 0, 1, 1, 2, 2, 3], 1],
  [[0, 1, 1, 2, 3, 2, 2, 3, 4, 3, 3], 1],
] as const)("detects horizontal and diagonal wins", (columns, winner) => {
  let match = newMatch();
  for (const [i, column] of columns.entries()) match = dropPiece(match, i % 2 === 0 ? 1 : 2, column);
  expect(match.result).toBe(winner);
});
