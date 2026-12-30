// Bridge to the Odin/raylib WebAssembly engine (src/main_web/main_web.odin).

export type CubeColor = "yellow" | "red" | "green" | "white" | "orange" | "blue";

export type PhaseId =
  | "centers" | "edges" | "orient" | "cross" | "first_layer" | "second_layer"
  | "yellow_cross" | "yellow_face" | "ll_corners" | "ll_edges" | "solved";

export type StepKind =
  | "none" | "rotate" | "cross_edge" | "corner_eject" | "corner_insert" | "edge_eject"
  | "edge_insert_right" | "edge_insert_left" | "yellow_cross_alg" | "sune" | "corner_cycle"
  | "edge_cycle" | "final_turn" | "oll_parity" | "pll_parity" | "centers_guide" | "edges_guide"
  | "unsupported" | "stuck";

export interface Status {
  n: number;
  busy: boolean;
  solved: boolean;
  scrambled: boolean;
  moves: number;
  canUndo: boolean;
  hintActive: boolean;
  phase: PhaseId;
}

export interface Step {
  phase: PhaseId;
  kind: StepKind;
  setup: string;
  alg: string;
  repeat: number;
  piece: CubeColor[];
}

export interface HintResult {
  step: Step;
  plan: Step[];
}

export interface Engine {
  newGame(n: number): void;
  scramble(seed?: number): void;
  apply(notation: string): boolean;
  undo(): void;
  status(): Status;
  hint(): HintResult;
  clearHint(): void;
  playHint(): boolean;
  solveAll(): boolean;
  setSpeed(speed: number): void;
  resetView(): void;
  setInputEnabled(enabled: boolean): void;
  resize(width: number, height: number): void;
  onChange(listener: () => void): void;
}

interface Exports {
  memory: WebAssembly.Memory;
  _start(): void;
  rk_start(w: number, h: number): void;
  rk_frame(): void;
  rk_resize(w: number, h: number): void;
  rk_version(): number;
  rk_input_ptr(): number;
  rk_input_cap(): number;
  rk_output_ptr(): number;
  rk_new_game(n: number): void;
  rk_scramble(seed: number): void;
  rk_apply(len: number): number;
  rk_undo(): void;
  rk_status(): number;
  rk_hint(): number;
  rk_clear_hint(): void;
  rk_play_hint(): number;
  rk_solve_all(): number;
  rk_set_speed(speed: number): void;
  rk_reset_view(): void;
  rk_set_input_enabled(enabled: number): void;
}

declare global {
  interface Window {
    odin: {
      WasmMemoryInterface: new () => {
        setIntSize(n: number): void;
        setExports(e: unknown): void;
        setMemory(m: WebAssembly.Memory): void;
      };
      setupDefaultImports(mem: unknown): Record<string, Record<string, unknown>>;
    };
    createRubikEngine: (opts: Record<string, unknown>) => Promise<unknown>;
  }
}

function loadScript(src: string): Promise<void> {
  return new Promise((resolve, reject) => {
    const el = document.createElement("script");
    el.src = src;
    el.onload = () => resolve();
    el.onerror = () => reject(new Error(`failed to load ${src}`));
    document.head.appendChild(el);
  });
}

// Streaming compile needs the application/wasm MIME type, which custom
// schemes (e.g. the desktop app's views://) may not send.
async function instantiate(url: string, imports: WebAssembly.Imports): Promise<WebAssembly.Instance> {
  const response = await fetch(url);
  if (response.headers.get("content-type")?.startsWith("application/wasm")) {
    return (await WebAssembly.instantiateStreaming(response, imports)).instance;
  }
  const bytes = await response.arrayBuffer();
  return (await WebAssembly.instantiate(bytes, imports)).instance;
}

export async function loadEngine(canvas: HTMLCanvasElement, base = "engine/"): Promise<Engine> {
  await loadScript(base + "odin.js");
  await loadScript(base + "rubik.js");

  const odinMemory = new window.odin.WasmMemoryInterface();
  odinMemory.setIntSize(4);
  const odinImports = window.odin.setupDefaultImports(odinMemory);
  let exports!: Exports;

  await window.createRubikEngine({
    canvas,
    locateFile: (path: string) => base + path,
    instantiateWasm: (
      emImports: Record<string, Record<string, unknown>>,
      done: (instance: WebAssembly.Instance) => void,
    ) => {
      const imports = { ...odinImports, ...emImports } as WebAssembly.Imports;
      instantiate(base + "rubik.wasm", imports).then((instance) => {
        exports = instance.exports as unknown as Exports;
        odinMemory.setExports(exports);
        odinMemory.setMemory(exports.memory);
        done(instance);
      });
      return {};
    },
  });

  const encoder = new TextEncoder();
  const decoder = new TextDecoder();
  const readOutput = (len: number): string =>
    decoder.decode(new Uint8Array(exports.memory.buffer, exports.rk_output_ptr(), len));
  const writeInput = (text: string): number => {
    const bytes = encoder.encode(text);
    const cap = exports.rk_input_cap();
    const len = Math.min(bytes.length, cap);
    new Uint8Array(exports.memory.buffer, exports.rk_input_ptr(), cap).set(bytes.subarray(0, len));
    return len;
  };

  exports._start();
  exports.rk_start(canvas.width, canvas.height);

  const listeners: Array<() => void> = [];
  let version = -1;
  const frame = () => {
    exports.rk_frame();
    const v = exports.rk_version();
    if (v !== version) {
      version = v;
      for (const l of listeners) l();
    }
    requestAnimationFrame(frame);
  };
  requestAnimationFrame(frame);

  return {
    newGame: (n) => exports.rk_new_game(n),
    scramble: (seed = (Math.random() * 0xffffffff) >>> 0) => exports.rk_scramble(seed),
    apply: (notation) => exports.rk_apply(writeInput(notation)) !== 0,
    undo: () => exports.rk_undo(),
    status: () => JSON.parse(readOutput(exports.rk_status())) as Status,
    hint: () => JSON.parse(readOutput(exports.rk_hint())) as HintResult,
    clearHint: () => exports.rk_clear_hint(),
    playHint: () => exports.rk_play_hint() !== 0,
    solveAll: () => exports.rk_solve_all() !== 0,
    setSpeed: (speed) => exports.rk_set_speed(speed),
    resetView: () => exports.rk_reset_view(),
    setInputEnabled: (enabled) => exports.rk_set_input_enabled(enabled ? 1 : 0),
    resize: (w, h) => exports.rk_resize(w, h),
    onChange: (listener) => void listeners.push(listener),
  };
}
