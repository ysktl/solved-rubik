// Production bundle: dist/ with the UI bundle and the engine files.
import { cp, rm } from "node:fs/promises";

const here = (p: string) => new URL(p, import.meta.url).pathname;
await rm(here("../dist"), { recursive: true, force: true });
const result = await Bun.build({
  entrypoints: [here("../web/index.html")],
  outdir: here("../dist"),
  minify: true,
});
if (!result.success) {
  for (const log of result.logs) console.error(log);
  process.exit(1);
}
await cp(here("../web/public"), here("../dist"), { recursive: true });
console.log("built dist/");
