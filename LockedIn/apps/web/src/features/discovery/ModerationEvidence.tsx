import { Fragment } from "react";
import styles from "./moderation.module.scss";

const dates = new Intl.DateTimeFormat("en-US", { dateStyle: "medium", timeStyle: "short", timeZone: "UTC" });

export function ModerationTime({ date }: { date: string }) {
  const value = new Date(date);
  return Number.isNaN(value.valueOf()) ? <span>{date}</span> : <time dateTime={date}>{dates.format(value)} UTC</time>;
}

export function moderationLabel(code: string) {
  const words = code.replace(/([a-z0-9])([A-Z])/g, "$1 $2").replaceAll("_", " ").toLowerCase();
  return words.charAt(0).toUpperCase() + words.slice(1);
}

function EvidenceValue({ value }: { value: unknown }) {
  if (typeof value === "string" || typeof value === "number") return <span>{value || (value === 0 ? "0" : "Not recorded")}</span>;
  if (typeof value === "boolean") return <span>{value ? "Yes" : "No"}</span>;
  if (Array.isArray(value)) return value.length ? <ul>{value.map((item, i) => <li key={i}><EvidenceValue value={item}/></li>)}</ul> : <span>None</span>;
  if (value && typeof value === "object") return <EvidenceFields fields={Object.entries(value)}/>;
  return <span>Not recorded</span>;
}

function EvidenceFields({ fields }: { fields: [string, unknown][] }) {
  return fields.length ? <dl className={styles.evidenceFields}>{fields.map(([key, value]) => <Fragment key={key}>
    <dt>{moderationLabel(key) || "Field"}</dt><dd><EvidenceValue value={value}/></dd>
  </Fragment>)}</dl> : <p>No evidence recorded.</p>;
}

export default function ModerationEvidence({ evidence }: { evidence: unknown }) {
  if (!evidence || typeof evidence !== "object" || Array.isArray(evidence)) return <div className={styles.evidence}><EvidenceValue value={evidence}/></div>;
  const fields = Object.entries(evidence);
  const get = (key: string) => fields.find(([name]) => name === key)?.[1];
  const textFields = [["text", "Reported text"], ["questionText", "Prompt"], ["hello", "Invitation text"], ["bio", "Profile bio"]];
  const text = textFields.flatMap(([key, label]) => {
    const value = get(key);
    return typeof value === "string" && value.length ? [{ key, label, value }] : [];
  });
  const name = get("publicName"), sent = get("sentAt"), shared = get("sharedAt");
  const hasName = typeof name === "string" && name.length > 0;
  const hasSent = typeof sent === "string" && sent.length > 0;
  const hasShared = typeof shared === "string" && shared.length > 0;
  const featured = new Set([...text.map(item => item.key), ...(hasName ? ["publicName"] : []), ...(hasSent ? ["sentAt"] : []), ...(hasShared ? ["sharedAt"] : [])]);
  const remaining = fields.filter(([key]) => !featured.has(key));
  return <div className={styles.evidence}>
    {hasName || hasSent || hasShared ? <dl className={styles.evidenceFields}>
      {hasName ? <><dt>Public name</dt><dd>{name}</dd></> : null}
      {hasSent ? <><dt>Sent</dt><dd><ModerationTime date={sent}/></dd></> : null}
      {hasShared ? <><dt>Shared</dt><dd><ModerationTime date={shared}/></dd></> : null}
    </dl> : null}
    {text.map(({ key, label, value }) => <div key={key} className={styles.evidenceQuote}><h4>{label}</h4><blockquote>{value}</blockquote></div>)}
    {featured.size === 0 ? <EvidenceFields fields={remaining}/> : remaining.length ? <details><summary>Additional evidence</summary><EvidenceFields fields={remaining}/></details> : null}
  </div>;
}
