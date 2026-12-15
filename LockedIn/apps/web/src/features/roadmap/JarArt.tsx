import styles from "./styles/date-jar.module.scss";

const slips = [[78,145,-20],[138,147,16],[110,127,-11],[70,111,20],[151,112,-27],[105,88,16],[148,80,-12],[75,74,-20]];
const colors = ["#e88977", "#89b6a2", "#b49ad0", "#f8be5e"];

export default function JarArt({ count, fox, shake }: { count: number; fox: boolean; shake: number }) {
  return <svg viewBox="0 0 305 190" className={styles.art} aria-hidden="true" fill="none">
    <ellipse cx="148" cy="171" rx="139" ry="10" fill="#e9c59e"/>
    <path d="M23 92q-18-40 12-49 19 7 7 32 8-11 22-5L44 98Z" fill="#89ad95"/>
    <path d="M242 23v23m-11-12h22M18 115v15m-7-8h14M199 54v17m-8-9h16" stroke="#de8f43" strokeWidth="4" strokeLinecap="round"/>
    <g transform={fox ? undefined : "translate(38 0)"}>
      <g key={shake} className={shake ? styles.shake : undefined}>
        <path d="M60 32h97v15q23 11 23 31v73q0 20-20 20H55q-19 0-19-20V78q0-20 24-31Z" fill="#d7ece5" stroke="#547670" strokeWidth="4"/>
        {slips.slice(0, count).map(([x,y,r],i) => <g key={i} transform={`translate(${x} ${y}) rotate(${r})`}>
          <rect x="-25" y="-15" width="50" height="30" rx="3" fill={colors[i%4]} stroke="#fff6db" strokeWidth="2"/>
          <path d="m-24-13 24 18 24-18" stroke="#744554" strokeOpacity=".5" strokeWidth="2"/>
          <circle r="4" fill="#fff6dc"/>
        </g>)}
        <path d="M49 126V80q0-16 17-23" stroke="white" opacity=".85" strokeWidth="7" strokeLinecap="round"/>
        <rect x="51" y="15" width="115" height="23" rx="8" fill="#ce8654" stroke="#824d42" strokeWidth="3"/>
        <path d="M65 21v9m16-9v9m16-9v9m16-9v9m16-9v9m16-9v9" stroke="#f5bd77" strokeWidth="5"/>
        <path d="M55 44h105M113 44q-52-32-37-1 8 13 37 1 42-27 36-4-2 13-36 4l-15 23m15-23 20 22" stroke="#b24759" strokeWidth="6" strokeLinecap="round"/>
        <rect x="78" y="80" width="61" height="47" rx="12" fill="#fffbec"/>
        <path d="M109 118q-31-22-13-27 9-2 13 7 7-15 17-4 7 8-17 24" fill="#b74760"/>
      </g>
    </g>
    {fox && <g>
      <path d="M221 161q20-31 52-30 16 0 20-22 22 60-56 62" fill="#d86738"/>
      <path d="M271 131q18-3 22-22 12 29-5 44Z" fill="#fff5d9"/>
      <path d="M182 167q2-61 36-61t38 61" fill="#ed8044"/>
      <ellipse cx="215" cy="151" rx="18" ry="19" fill="#fff3d3"/>
      <path d="m181 103-4-39 26 16q13-5 30 0l26-16-5 40-36 31Z" fill="#e97b39"/>
      <path d="m185 77 12 8-11 9zm65 0-12 8 11 9z" fill="#8a3e39"/>
      <path d="M180 103q20-3 38 12 14-14 36-12l-36 32Z" fill="#fff3d3"/>
      <path d="M200 98v3m36-3v3m-21 15h6" stroke="#442841" strokeWidth="5" strokeLinecap="round"/>
      <g key={shake} className={shake ? styles.catch : undefined}>
      <path d="M187 136q-8-4-11-16" stroke="#ed8044" strokeWidth="15" strokeLinecap="round"/>
      <path d="M176 120v-3" stroke="#fff3d3" strokeWidth="15" strokeLinecap="round"/>
      {shake > 0 && <g className={styles.flying}>
        <rect x="156" y="94" width="39" height="24" rx="3" fill="#b49ad0" stroke="#fff6db" strokeWidth="2"/>
        <path d="M157 95l19 13 18-13" stroke="#744554" strokeWidth="2"/>
      </g>}
      </g>
    </g>}
  </svg>;
}
