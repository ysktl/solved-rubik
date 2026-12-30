import { createActor } from "xstate";
import { loadEngine } from "./engine";
import { appMachine } from "./machine";
import { mountUi, onToastTimeout } from "./ui";

async function main() {
  const canvas = document.getElementById("canvas") as HTMLCanvasElement;
  // Render at device resolution (capped) so high-DPI screens stay sharp.
  const ratio = () => Math.min(window.devicePixelRatio || 1, 2);
  const fit = () => {
    canvas.width = Math.round(window.innerWidth * ratio());
    canvas.height = Math.round(window.innerHeight * ratio());
  };
  fit();

  // Must run before the engine starts: raylib's GLFW key handlers are
  // registered on window and would swallow Backspace in text inputs.
  window.addEventListener(
    "keydown",
    (e) => {
      if ((e.target as HTMLElement).tagName !== "INPUT") return;
      e.stopImmediatePropagation();
      if (e.key === "Escape") (e.target as HTMLElement).blur();
    },
    true,
  );

  const loading = document.getElementById("loading")!;
  let engine;
  try {
    engine = await loadEngine(canvas);
  } catch (err) {
    loading.textContent = `エンジンの読み込みに失敗しました: ${String(err)}`;
    throw err;
  }
  loading.remove();

  const actor = createActor(appMachine, { input: { engine } });
  mountUi(actor);
  onToastTimeout(() => actor.send({ type: "DISMISS_ERROR" }));
  engine.onChange(() => actor.send({ type: "STATUS", status: engine.status() }));
  actor.start();
  (window as unknown as { __rubik: unknown }).__rubik = { engine, actor };

  const onResize = () => {
    fit();
    engine.resize(canvas.width, canvas.height, ratio());
  };
  window.addEventListener("resize", onResize);
  onResize();
}

main();
