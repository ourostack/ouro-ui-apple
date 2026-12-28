import { useSyncExternalStore } from "react";
import { createRoot } from "react-dom/client";
import { resolveFoldNavPlacement } from "@/registry/ouro/lib/ouro/fold-nav-placement";
import { useFoldPosture } from "@/registry/ouro/lib/ouro/use-fold-posture";

function subscribe(onChange: () => void) {
  window.addEventListener("resize", onChange);
  return () => window.removeEventListener("resize", onChange);
}

function Page() {
  const width = useSyncExternalStore(subscribe, () => window.innerWidth);
  const height = useSyncExternalStore(subscribe, () => window.innerHeight);
  const posture = useFoldPosture({ width, height });
  const placement = resolveFoldNavPlacement(posture, { width, height });
  const pane = "pane" in placement && "split" in posture ? posture.split[placement.pane] : { x: 0, y: 0, width, height };
  const nav = placement.nav === "bar" ? { ...pane, y: pane.y + pane.height - 64, height: 64 } : { ...pane, width: 80 };
  const says = [posture.kind, placement.nav, "pane" in placement ? placement.pane : ""].join(" ").trim();
  const at = (r: { x: number; y: number; width: number; height: number }) => ({ position: "fixed" as const, left: r.x, top: r.y, width: r.width, height: r.height });
  return (
    <>
      {"split" in posture && <div style={{ ...at(posture.split.fold), background: "#e7e5e4" }} />}
      <div role="img" aria-label={"Places, " + says} style={{ ...at(nav), background: "#1d4ed8" }} />
      <p style={{ position: "fixed", left: pane.x + 100, top: pane.y + 80, font: "20px system-ui" }}>{says}</p>
    </>
  );
}

createRoot(document.getElementById("root")!).render(<Page />);
