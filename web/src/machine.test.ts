import { describe, expect, test } from "bun:test";
import { createActor } from "xstate";
import type { Engine, HintResult, Status } from "./engine";
import { appMachine } from "./machine";

function fakeEngine() {
  const calls: string[] = [];
  let status: Status = {
    n: 3, busy: false, solved: false, scrambled: true, moves: 0, canUndo: false, auto: false, hintActive: false,
    phase: "cross",
  };
  const hint: HintResult = {
    step: { phase: "cross", kind: "cross_edge", setup: "", alg: "F R'", post: "", repeat: 1, piece: ["white", "red"] },
    plan: [],
  };
  const engine: Engine = {
    newGame: (n) => void calls.push(`new:${n}`),
    scramble: () => void calls.push("scramble"),
    apply: (t) => (calls.push(`apply:${t}`), t !== "bad"),
    undo: () => void calls.push("undo"),
    status: () => status,
    hint: () => (calls.push("hint"), hint),
    clearHint: () => void calls.push("clearHint"),
    playHint: () => (calls.push("playHint"), true),
    solveAll: () => (calls.push("solveAll"), status.n === 3),
    stopSolve: () => void calls.push("stopSolve"),
    setSpeed: () => {},
    resetView: () => {},
    orbit: () => {},
    setInputEnabled: (e) => void calls.push(`input:${e}`),
    resize: () => {},
    onChange: () => {},
  };
  return { engine, calls, setStatus: (s: Partial<Status>) => (status = { ...status, ...s }) };
}

function start(n = 3) {
  const f = fakeEngine();
  f.setStatus({ n });
  const actor = createActor(appMachine, { input: { engine: f.engine } }).start();
  actor.send({ type: "START", n });
  return { ...f, actor };
}

describe("app machine", () => {
  test("start scrambles a new cube and enables input", () => {
    const { actor, calls } = start(4);
    expect(actor.getSnapshot().matches({ playing: "free" })).toBe(true);
    expect(calls).toEqual(["input:false", "new:4", "scramble", "input:true"]);
    expect(actor.getSnapshot().context.n).toBe(4);
  });

  test("hint follows the player: recomputed when the engine drops it", () => {
    const { actor, calls } = start();
    actor.send({ type: "HINT" });
    expect(actor.getSnapshot().matches({ playing: { hint: "brief" } })).toBe(true);
    actor.send({ type: "PLAY_HINT" });
    actor.send({ type: "STATUS", status: { ...actor.getSnapshot().context.status!, busy: true, hintActive: true } });
    const hintsBefore = calls.filter((c) => c === "hint").length;
    actor.send({ type: "STATUS", status: { ...actor.getSnapshot().context.status!, busy: false, hintActive: false } });
    expect(calls.filter((c) => c === "hint").length).toBe(hintsBefore + 1);
    expect(calls).toContain("playHint");
  });

  test("closing the hint clears it in the engine", () => {
    const { actor, calls } = start();
    actor.send({ type: "GUIDE" });
    expect(actor.getSnapshot().matches({ playing: { hint: "guide" } })).toBe(true);
    actor.send({ type: "CLOSE" });
    expect(actor.getSnapshot().matches({ playing: "free" })).toBe(true);
    expect(calls.at(-1)).toBe("clearHint");
  });

  test("solved after a scramble shows the celebration, any turn leaves it", () => {
    const { actor } = start();
    const base = actor.getSnapshot().context.status!;
    actor.send({ type: "STATUS", status: { ...base, solved: true } });
    expect(actor.getSnapshot().matches({ playing: "solved" })).toBe(true);
    actor.send({ type: "STATUS", status: { ...base, solved: false } });
    expect(actor.getSnapshot().matches({ playing: "free" })).toBe(true);
  });

  test("invalid notation reports an error", () => {
    const { actor } = start();
    actor.send({ type: "MOVES", notation: "bad" });
    expect(actor.getSnapshot().context.error).toContain("bad");
    actor.send({ type: "DISMISS_ERROR" });
    expect(actor.getSnapshot().context.error).toBeNull();
  });

  test("auto solve that cannot run falls back to free play", () => {
    const { actor } = start(4);
    actor.send({ type: "SOLVE" });
    expect(actor.getSnapshot().matches({ playing: "free" })).toBe(true);
    expect(actor.getSnapshot().context.error).not.toBeNull();
  });

  test("auto solve keeps going between steps and SOLVE stops it", () => {
    const { actor, calls } = start(3);
    actor.send({ type: "SOLVE" });
    expect(actor.getSnapshot().matches({ playing: "autoSolve" })).toBe(true);
    const base = actor.getSnapshot().context.status!;
    // the queue drained but the engine is still solving
    actor.send({ type: "STATUS", status: { ...base, busy: false, auto: true } });
    expect(actor.getSnapshot().matches({ playing: "autoSolve" })).toBe(true);
    actor.send({ type: "SOLVE" });
    expect(actor.getSnapshot().matches({ playing: "free" })).toBe(true);
    expect(calls).toContain("stopSolve");
  });
});
