"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { JourneyApiError, journeyRequest } from "../journey.client";
import styles from "./little-pal-room.module.scss";

type Seat = 1 | 2;
type Game = {
  revision: number;
  player: Seat | null;
  treats: number;
  feedableTreats?: number;
  canPlay: boolean;
  match: { cells: (0 | Seat)[][]; turn: Seat | null; result: Seat | "draw" | null } | null;
};

export function gameStatus(game: Game) {
  const match = game.match;
  if (!match) return "Finish a match to earn a fox treat.";
  if (match.result === "draw") return "It’s a draw!";
  if (match.result !== null) return match.result === game.player ? "You won!" : "Your partner won!";
  return match.turn === game.player ? "Your turn" : "Waiting for your partner";
}

export default function LittlePalGame({ endpoint, ownerId, onFed, openFromAlert = false }: {
  endpoint: string; ownerId: string; onFed: () => void; openFromAlert?: boolean;
}) {
  const [game, setGame] = useState<Game | null>(null);
  const [open, setOpen] = useState(openFromAlert);
  useEffect(() => { if (openFromAlert) setOpen(true); }, [openFromAlert]);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [fed, setFed] = useState(false);
  const request = useRef<AbortController | null>(null);
  const install = useCallback((next: Game) => setGame(old => old && old.revision > next.revision ? old : next), []);
  const read = useCallback(async (signal: AbortSignal) => {
    const next = await journeyRequest<Game>(endpoint, { signal, cache: "no-store", headers: { "X-Together-Owner": ownerId } });
    if (!signal.aborted) install(next);
  }, [endpoint, ownerId, install]);
  useEffect(() => {
    const controller = new AbortController();
    let pending = false;
    const refresh = async () => {
      if (pending || document.hidden) return;
      pending = true;
      await read(controller.signal).catch(error => {
        if (!controller.signal.aborted && error instanceof JourneyApiError && [401, 403, 404, 409].includes(error.status)) setGame(null);
      }).finally(() => { pending = false; });
    };
    void refresh();
    const timer = window.setInterval(refresh, open ? 3000 : 12000);
    return () => { controller.abort(); window.clearInterval(timer); };
  }, [open, read]);
  useEffect(() => () => request.current?.abort(), []);

  async function send(action: "start" | "drop" | "feed", column?: number) {
    if (!game || request.current) return;
    const controller = new AbortController();
    request.current = controller;
    setBusy(true);
    setMessage("");
    if (action !== "feed") setFed(false);
    try {
      const next = await journeyRequest<Game>(endpoint, {
        method: "POST", signal: controller.signal,
        headers: { "X-Together-Owner": ownerId, "Content-Type": "application/json" },
        body: JSON.stringify({ action, revision: game.revision, column }),
      });
      if (controller.signal.aborted) return;
      install(next);
      if (action === "feed") { setFed(true); onFed(); }
    } catch (error) {
      if (controller.signal.aborted) return;
      setMessage(error instanceof Error ? error.message : "Couldn’t save. Try again.");
      await read(controller.signal).catch(() => {});
    } finally {
      if (request.current === controller) request.current = null;
      if (!controller.signal.aborted) setBusy(false);
    }
  }

  if (!game?.canPlay) return null;
  const board = game.match;
  const showReward = game.treats > 0 || fed;
  const feedable = game.feedableTreats ?? (board?.result === game.player || board?.result === "draw" ? game.treats : 0);
  return <section className={styles.panel} aria-label="Play Together">
    <h2>{open ? "Connect Four" : "Play Together"}</h2>
    {!open && <h3>Connect Four</h3>}
    <p role="status">{gameStatus(game)}</p>
    {!open ? <button type="button" className={styles.primary} onClick={() => setOpen(true)}>
      {board?.turn != null ? "Open match" : "Play Connect Four"}
    </button> : <>
      <button type="button" onClick={() => setOpen(false)}>Back to the den</button>
      {board && <div className={styles.gameBoard} role="group" aria-label="Connect Four board">
        {Array.from({ length: 7 }, (_, column) => <button type="button" key={column}
          aria-label={`Drop in column ${column + 1}. From bottom: ${board.cells.map(row => row[column]).reverse().map(cell => cell === 0 ? "empty" : cell === 1 ? "burgundy" : "gold").join(", ")}.`}
          disabled={busy || board.turn === null || board.turn !== game.player || board.cells[0]?.[column] !== 0}
          onClick={() => void send("drop", column)}>
          {board.cells.map((row, i) => <span key={i} data-piece={row[column]} aria-hidden="true" />)}
        </button>)}
      </div>}
      {board?.turn == null && <button type="button" className={styles.primary} disabled={busy}
        onClick={() => void send("start")}>{board ? "Play again" : "Start a match"}</button>}
    </>}
    {showReward && <section className={styles.gameReward} aria-label="Fox treat">
      <img src={fed ? "/little-pal/fed.jpg" : "/little-pal/awake.jpg"}
        alt={fed ? "Your fox stands smiling under a burst of confetti" : "Your fox awake in its cozy den"} />
      <div>
        <h3>{fed ? "Happy fox!" : "Hooray! A treat for your fox"}</h3>
        <p role="status">{fed ? "Your fox loved the treat you earned together." : "You finished a match together. Time for a little snack!"}</p>
        {feedable > 0 ? <button type="button" className={styles.primary} disabled={busy} onClick={() => void send("feed")}>
          Feed our fox{feedable > 1 ? ` (${feedable})` : ""}
        </button> : game.treats > 0 && <p>Your partner earned a treat for your fox.</p>}
      </div>
    </section>}
    {message && <p role="status">{message}</p>}
  </section>;
}
