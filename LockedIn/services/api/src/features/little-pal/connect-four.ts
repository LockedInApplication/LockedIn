type Player = 1 | 2;
type Cell = 0 | Player;

export type ConnectFourMatch = {
  cells: readonly (readonly Cell[])[];
  turn: Player | null;
  result: Player | "draw" | null;
  treatEarned: boolean;
};

const width = 7;
const height = 6;
const directions = [[0, 1], [1, 0], [1, 1], [1, -1]] as const;

export function newMatch(): ConnectFourMatch {
  return {
    cells: Array.from({ length: height }, () => Array<Cell>(width).fill(0)),
    turn: 1, result: null, treatEarned: false,
  };
}

export function dropPiece(match: ConnectFourMatch, player: Player, column: number): ConnectFourMatch {
  if (match.result !== null || match.turn !== player || !Number.isInteger(column) || column < 0 || column >= width) {
    throw new Error("That move isn’t available.");
  }
  const cells = match.cells.map(row => [...row]);
  const row = cells.findLastIndex(line => line[column] === 0);
  if (row < 0) throw new Error("That column is full.");
  cells[row]![column] = player;
  const wins = directions.some(([dr, dc]) => {
    let length = 1;
    for (const step of [-1, 1]) {
      for (let distance = 1; cells[row + dr * step * distance]?.[column + dc * step * distance] === player; distance++) {
        length++;
      }
    }
    return length >= 4;
  });
  const result = wins ? player : cells[0]!.includes(0) ? null : "draw";
  return { cells, turn: result === null ? (player === 1 ? 2 : 1) : null, result, treatEarned: result !== null };
}
