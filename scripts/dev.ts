// Dev server: bundles web/index.html on the fly (Bun HTML imports) and serves
// the prebuilt engine from web/public.
import index from "../web/index.html";

const root = new URL("../web/public/", import.meta.url).pathname;
const port = Number(process.env.PORT ?? 5173);

Bun.serve({
  port,
  development: true,
  routes: {
    "/": index,
    "/engine/*": (req) => {
      const path = new URL(req.url).pathname.replace(/^\/+/, "");
      if (path.includes("..")) return new Response("bad path", { status: 400 });
      const file = Bun.file(root + path);
      return file.exists().then((ok) => (ok ? new Response(file) : new Response("not found", { status: 404 })));
    },
  },
});
console.log(`solved-rubik dev server: http://localhost:${port}`);
