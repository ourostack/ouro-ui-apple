import type { CSSProperties } from "react";
import { createRoot } from "react-dom/client";
import { resolveFoldNavPlacement } from "@/registry/ouro/lib/ouro/fold-nav-placement";
import { useFoldPosture, useViewportSize } from "@/registry/ouro/lib/ouro/use-fold-posture";

type Rect = { x: number; y: number; width: number; height: number };
const at = (rect: Rect): CSSProperties => ({ position: "fixed", left: rect.x, top: rect.y, width: rect.width, height: rect.height });

/** Draws the rail where the hook and the rule put it, labelled with what they said, for FoldPostureTests to find. */
function Page() {
  const size = useViewportSize();
  const posture = useFoldPosture(size);
  const placement = resolveFoldNavPlacement(posture, size);
  const pane = "pane" in placement && "split" in posture ? posture.split[placement.pane] : { x: 0, y: 0, ...size };
  const nav = placement.nav === "bar" ? { ...pane, y: pane.y + pane.height - 64, height: 64 } : { ...pane, width: 80 };
  const says = [posture.kind, placement.nav, "pane" in placement ? placement.pane : ""].join(" ").trim();
  return (
    <>
      {"split" in posture && <div style={{ ...at(posture.split.fold), background: "#e7e5e4" }} />}
      <div role="img" aria-label={`Places, ${says}`} style={{ ...at(nav), background: "#1d4ed8" }} />
      <p style={{ position: "fixed", left: pane.x + 100, top: pane.y + 80, font: "20px system-ui" }}>{says}</p>
    </>
  );
}

createRoot(document.getElementById("root")!).render(<Page />);
