// Writes the gallery's web-fold-hook.html: page.tsx and Ouro HX for web's hook in one file, which the app opens without a network.
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";

const here = (path) => fileURLToPath(new URL(path, import.meta.url));
const { sources } = JSON.parse(readFileSync(here("../../upstream-sources.lock.json"), "utf8"));
const web = sources.find((source) => source.id === "web-fold-hook");
for (const file of web.files) {
  const hash = createHash("sha256").update(readFileSync(here(`../../${file.generatedPath}`))).digest("hex");
  if (hash !== file.sha256) throw new Error(`${file.generatedPath} isn't what ${web.repository} ${web.release} ships. Fix: restore it, and change the hook in ${web.repository}.`);
}

const { outputFiles } = await build({
  entryPoints: [here("page.tsx")],
  bundle: true,
  minify: true,
  write: false,
  format: "iife",
  jsx: "automatic",
  alias: { "@": here("ouro-ui") },
  define: { "process.env.NODE_ENV": '"production"' },
});
const script = outputFiles[0].text.replaceAll("</script", "<\\/script");
const page = here("../OuroHXGallery/Sources/web-fold-hook.html");
writeFileSync(page, `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover"><title>Fold</title><body style="margin:0"><div id="root"></div><script>${script}</script></body></html>\n`);
console.log(`Wrote ${page} with the fold hook of ${web.repository} ${web.release}.`);
