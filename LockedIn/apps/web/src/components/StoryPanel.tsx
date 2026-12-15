import Image from "next/image";
import type { ReactNode } from "react";
import styles from "./story-panel.module.scss";

type Scene = "discover" | "date" | "lock-in" | "home";

export default function StoryPanel({ scene, children }: { scene: Scene; children: ReactNode }) {
  return <div className={styles.panel} data-scene={scene}>
    <div className={styles.layout}>
      <div className={styles.copy}>{children}</div>
      <Image className={styles.art} alt="" width={600} height={260} src={`/scenes/${scene}.svg`} unoptimized />
    </div>
  </div>;
}
