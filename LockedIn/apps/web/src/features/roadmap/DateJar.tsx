import { useEffect, useRef, useState, type FormEvent } from "react";
import { dateJar, jars, type Jar, type Shelf, type Slip } from "./date-jar.client";
import { JourneyApiError } from "../journey/journey.client";
import JarArt from "./JarArt";
import styles from "./styles/date-jar.module.scss";

export default function DateJar({ relationshipId, userId, hideFox, disabled, plan, writing, setWriting, onDiscard }: {
  writing: boolean; setWriting: (value: boolean) => void; onDiscard: () => void;
  relationshipId: string; userId: string; hideFox: boolean; disabled: boolean; plan: (idea: Slip) => void;
}) {
  const [shelf, setShelf] = useState<Shelf>();
  const [jar, setJar] = useState<Jar>("ours");
  const [pending, setPending] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [remove, setRemove] = useState("");
  const [shake, setShake] = useState(0);
  const draft = useRef<{ id: string; signature: string } | null>(null);
  const request = useRef<AbortController | null>(null);
  const result = useRef<HTMLElement>(null);

  useEffect(() => {
    const controller = new AbortController();
    dateJar(relationshipId, userId, undefined, controller.signal).then(value => {
      if (controller.signal.aborted) return;
      setShelf(value);
      setJar(value.items.find(i => i.id === value.last)?.jar ?? "ours");
    }).catch(() => { if (!controller.signal.aborted) setError("Couldn’t open your jar. Try refreshing."); });
    return () => { controller.abort(); request.current?.abort(); };
  }, [relationshipId, userId]);

  async function update(change?: Parameters<typeof dateJar>[2]) {
    if (request.current) return;
    const controller = new AbortController();
    request.current = controller;
    setPending(true);
    setNotice("");
    setError("");
    if (change?.action === "draw") setShake(n => n + 1);
    try {
      const value = await dateJar(relationshipId, userId, change, controller.signal);
      if (controller.signal.aborted) return;
      setShelf(value);
      setRemove("");
      if (change?.action === "draw") {
        requestAnimationFrame(() => result.current?.focus({ preventScroll: false }));
      } else if (change?.action === "add") {
        draft.current = null;
        setWriting(false);
        onDiscard();
        setNotice(jar === "surprise" ? "Sealed for your partner." : "Added to " + jars[jar] + ".");
      } else if (change?.action === "remove") setNotice("Slip removed.");
      else if (!change) {
        const latest = value.items.find(i => i.id === value.last);
        if (latest && latest.id !== shelf?.last && !writing) setJar(latest.jar);
        setNotice("Jar refreshed.");
      }
    } catch (e) {
      if (e instanceof JourneyApiError && [404, 409].includes(e.status)) setShelf(undefined);
      setError(e instanceof JourneyApiError ? e.message : "Couldn’t confirm that change. Refresh to check your jar.");
    } finally {
      request.current = null;
      setPending(false);
    }
  }

  function add(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    const title = String(data.get("title")).trim(), note = String(data.get("note")).trim();
    if (title.length < 3) return setError("Give your idea a title of at least three characters.");
    const signature = JSON.stringify([jar, title, note]);
    if (draft.current?.signature !== signature) draft.current = { signature, id: crypto.randomUUID() };
    void update({ action: "add", jar, title, note, id: draft.current.id });
  }

  const items = shelf?.items ?? [];
  const selected = items.filter(i => i.jar === jar);
  const count = jar === "surprise" ? shelf?.ready ?? 0 : selected.length;
  const last = selected.find(i => i.id === shelf?.last);
  const saved = items.filter(i => i.saved);
  const busy = disabled || pending;
  function actions(item: Slip) {
    return <div className={styles.actions}>
      {!item.sealed && <>
        <button type="button" disabled={busy || writing} className={styles.primary} onClick={() => plan(item)}>Plan it</button>
        <button type="button" disabled={busy} onClick={() => update({ action: "save", id: item.id, saved: !item.saved })}>
          {item.saved ? "Unsave" : "Save for later"}</button>
      </>}
      {item.yours && (remove === item.id ? <>
        <button type="button" disabled={busy} onClick={() => update({ action: "remove", id: item.id })}>Remove for both</button>
        <button type="button" onClick={() => setRemove("")}>Keep it</button>
      </> : <button type="button" onClick={() => setRemove(item.id)}>Remove</button>)}
    </div>;
  }
  function list(title: string, entries: Slip[]) {
    return entries.length ? <details><summary>{title} ({entries.length})</summary>
      {entries.map(item => <div className={styles.entry} key={item.id}>
        <strong>{item.title}</strong>
        <small>{jars[item.jar]}{item.sealed ? " · Sealed for your partner" : item.yours ? " · Added by you" : ""}</small>
        {item.note && <p>{item.note}</p>}{actions(item)}
      </div>)}</details> : null;
  }
  return <section className={styles.jar} aria-label="The Date Jar">
    <div className={styles.cover}>
      <JarArt fox={!hideFox} count={count} shake={shake}/>
      <div className={styles.controls}>
        <h2>The Date Jar</h2>
        <p>Fold up a date idea or let chance pick one for you.</p>
        <label>Choose a jar
          <select value={jar} disabled={!shelf || busy || writing} onChange={e => {
            onDiscard(); setJar(e.target.value as Jar); setNotice(""); setRemove("");
          }}>
            {Object.entries(jars).map(([id, name]) => <option value={id} key={id}>{name}</option>)}
          </select>
        </label>
        {shelf && <small>{count ? count + (count === 1 ? " slip ready" : " slips ready") :
          jar === "surprise" ? "No surprises waiting for you." : "Add your first slip or try Little Adventures."}</small>}
        {jar === "surprise" && <p>Only your partner can draw your surprise. Once opened, you can both see it.</p>}
        <div className={styles.actions}>
          <button type="button" className={styles.primary} disabled={busy || !count || writing}
            onClick={() => update({ action: "draw", jar })}>{last ? "Draw again" : "Shake the jar"}</button>
          {!writing && <button type="button" disabled={busy || !shelf} onClick={() => setWriting(true)}>Add an idea</button>}
          <button type="button" disabled={busy || (!shelf && !error)} onClick={() => update()}>Refresh jar</button>
        </div>
      </div>
    </div>
    {error && <p role="alert">{error}</p>}
    {notice && <p role="status">{notice}</p>}
    {writing && <form onSubmit={add}>
      <label>Idea for {jars[jar]}<input autoFocus required minLength={3} maxLength={120} name="title" placeholder="Pancakes at midnight" disabled={busy}/></label>
      <label>Little details (optional)<textarea name="note" rows={2} maxLength={600} disabled={busy}/></label>
      <div className={styles.actions}>
        <button className={styles.primary} disabled={busy}>{jar === "surprise" ? "Seal surprise" : "Add to jar"}</button>
        <button type="button" disabled={busy} onClick={() => { setWriting(false); onDiscard(); draft.current = null; }}>Cancel</button>
      </div>
    </form>}
    {last && !writing && <article key={last.id + shake} className={styles.paper} tabIndex={-1} ref={result}>
      <small>Drawn from {jars[jar]}</small><h3>{last.title}</h3>
      {last.note && <p>{last.note}</p>}{actions(last)}
    </article>}
    {list("Saved for later", saved)}
    {list("Slips in " + jars[jar], selected)}
  </section>;
}
