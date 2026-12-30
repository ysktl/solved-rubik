// App flow as a statechart. The engine owns the cube; the machine decides
// which mode the player is in and what the UI shows.
//
//   menu ── START ──▶ playing
//                       ├─ free        free play
//                       ├─ hint        navigation: next step highlighted,
//                       │   ├─ brief     follows the player step by step
//                       │   └─ guide     + every step of the current phase
//                       ├─ autoSolve   engine plays hint steps until solved
//                       │              (SOLVE again stops it)
//                       └─ solved      celebration until the next turn
import { assign, setup } from "xstate";
import type { Engine, HintResult, Status } from "./engine";

export const CUBE_SIZES = [3, 4, 5, 6, 7] as const;

export interface AppContext {
  engine: Engine;
  n: number;
  status: Status | null;
  hint: HintResult | null;
  error: string | null;
}

export type AppEvent =
  | { type: "START"; n: number }
  | { type: "MENU" }
  | { type: "STATUS"; status: Status }
  | { type: "SCRAMBLE" }
  | { type: "RESET" }
  | { type: "UNDO" }
  | { type: "MOVES"; notation: string }
  | { type: "HINT" }
  | { type: "PLAY_HINT" }
  | { type: "GUIDE" }
  | { type: "BRIEF" }
  | { type: "CLOSE" }
  | { type: "SOLVE" }
  | { type: "DISMISS_ERROR" };

const isIdle = (s: Status | null) => !!s && !s.busy && !s.auto;

export const appMachine = setup({
  types: {
    context: {} as AppContext,
    events: {} as AppEvent,
    input: {} as { engine: Engine },
  },
  actions: {
    startGame: assign(({ context, event }) => {
      const n = event.type === "START" ? event.n : context.n;
      context.engine.newGame(n);
      context.engine.scramble();
      return { n, hint: null, error: null, status: context.engine.status() };
    }),
    scramble: ({ context }) => context.engine.scramble(),
    reset: ({ context }) => context.engine.newGame(context.n),
    undo: ({ context }) => context.engine.undo(),
    storeStatus: assign({
      status: ({ event, context }) => (event.type === "STATUS" ? event.status : context.status),
    }),
    applyMoves: assign({
      error: ({ context, event }) => {
        if (event.type !== "MOVES") return context.error;
        return context.engine.apply(event.notation) ? null : `記法を読み取れませんでした: ${event.notation}`;
      },
    }),
    computeHint: assign({ hint: ({ context }) => context.engine.hint() }),
    clearHint: assign(({ context }) => {
      context.engine.clearHint();
      return { hint: null };
    }),
    playHint: ({ context }) => void context.engine.playHint(),
    solveAll: assign({
      error: ({ context }) => (context.engine.solveAll() ? null : "回転が終わってから、もう一度お試しください"),
    }),
    stopSolve: ({ context }) => context.engine.stopSolve(),
    enableInput: ({ context }) => context.engine.setInputEnabled(true),
    disableInput: ({ context }) => context.engine.setInputEnabled(false),
    dismissError: assign({ error: null }),
  },
  guards: {
    solvedNow: ({ event }) =>
      event.type === "STATUS" && event.status.solved && event.status.scrambled && !event.status.busy,
    unsolvedNow: ({ event }) => event.type === "STATUS" && !event.status.solved,
    // the engine dropped the hint: step finished or the player turned elsewhere
    hintConsumed: ({ event }) =>
      event.type === "STATUS" && !event.status.hintActive && !event.status.busy,
    idle: ({ event }) => event.type === "STATUS" && isIdle(event.status),
    canPlay: ({ context }) => isIdle(context.status),
  },
}).createMachine({
  id: "app",
  context: ({ input }) => ({ engine: input.engine, n: 3, status: null, hint: null, error: null }),
  initial: "menu",
  on: {
    STATUS: { actions: "storeStatus" },
    DISMISS_ERROR: { actions: "dismissError" },
  },
  states: {
    menu: {
      entry: "disableInput",
      on: { START: { target: "playing", actions: "startGame" } },
    },
    playing: {
      entry: "enableInput",
      initial: "free",
      on: {
        MENU: "menu",
        START: { target: ".free", actions: "startGame", reenter: true },
        SCRAMBLE: { target: ".free", actions: "scramble" },
        RESET: { target: ".free", actions: "reset" },
        UNDO: { actions: "undo" },
        MOVES: { actions: "applyMoves" },
      },
      states: {
        free: {
          on: {
            HINT: "hint",
            GUIDE: "hint.guide",
            SOLVE: "autoSolve",
            STATUS: [
              { guard: "solvedNow", target: "solved", actions: "storeStatus" },
              { actions: "storeStatus" },
            ],
          },
        },
        hint: {
          initial: "brief",
          entry: "computeHint",
          exit: "clearHint",
          on: {
            PLAY_HINT: { guard: "canPlay", actions: "playHint" },
            HINT: { actions: "computeHint" },
            CLOSE: "free",
            SOLVE: "autoSolve",
            STATUS: [
              { guard: "solvedNow", target: "solved", actions: "storeStatus" },
              { guard: "hintConsumed", actions: ["storeStatus", "computeHint"] },
              { actions: "storeStatus" },
            ],
          },
          states: {
            brief: { on: { GUIDE: "guide" } },
            guide: { on: { BRIEF: "brief", GUIDE: "brief" } },
          },
        },
        autoSolve: {
          entry: "solveAll",
          exit: "stopSolve",
          always: { guard: ({ context }) => context.error !== null, target: "free" },
          on: {
            SOLVE: "free",
            STATUS: [
              { guard: "solvedNow", target: "solved", actions: "storeStatus" },
              { guard: "idle", target: "free", actions: "storeStatus" },
              { actions: "storeStatus" },
            ],
          },
        },
        solved: {
          on: {
            STATUS: [
              { guard: "unsolvedNow", target: "free", actions: "storeStatus" },
              { actions: "storeStatus" },
            ],
          },
        },
      },
    },
  },
});
