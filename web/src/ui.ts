// DOM overlay on top of the raylib canvas. Renders from machine snapshots and
// turns clicks / keys into machine events.
import type { Actor } from "xstate";
import type { Step } from "./engine";
import { COLOR_CSS, PHASES, phaseOrder, stepText } from "./i18n";
import { icon } from "./icons";
import { CUBE_SIZES, type appMachine } from "./machine";

type AppActor = Actor<typeof appMachine>;
type Snapshot = ReturnType<AppActor["getSnapshot"]>;

const $ = <T extends HTMLElement>(sel: string) => document.querySelector(sel) as T;

function escapeHtml(s: string): string {
  return s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
}

function movesHtml(step: Step): string {
  const chips = (text: string, cls: string) =>
    text
      .split(" ")
      .filter(Boolean)
      .map((m) => `<span class="move ${cls}">${escapeHtml(m)}</span>`)
      .join("");
  const parts: string[] = [];
  if (step.setup) parts.push(`<span class="seq setup">${chips(step.setup, "setup")}</span>`);
  if (step.alg) {
    const rep = step.repeat > 1 ? `<span class="repeat">× ${step.repeat}</span>` : "";
    parts.push(`<span class="seq alg">${chips(step.alg, "alg")}${rep}</span>`);
  }
  if (step.post) parts.push(`<span class="seq post">${chips(step.post, "post")}</span>`);
  return parts.join('<span class="then">→</span>') || '<span class="muted">手順なし（観察して進めましょう）</span>';
}

function pieceHtml(step: Step): string {
  if (!step.piece.length) return "";
  return `<span class="piece">${step.piece
    .map((c) => `<span class="swatch" style="background:${COLOR_CSS[c]}"></span>`)
    .join("")}</span>`;
}

export function mountUi(actor: AppActor): void {
  const root = $("#ui");
  root.innerHTML = `
    <section id="menu" class="menu">
      <div class="menu-card">
        <div class="brand big">${icon("cube", "icon brand-icon")} solved-rubik</div>
        <p class="lead">3Dキューブを回しながら、ヒントとフェーズごとの解法ガイドで完成を目指そう。</p>
        <div class="sizes">
          ${CUBE_SIZES.map(
            (n) => `<button class="size" data-size="${n}">
              <span class="size-n">${n}×${n}×${n}</span>
              <span class="size-sub">${n === 3 ? "入門におすすめ" : n >= 6 ? "実験的" : "リダクション法"}</span>
            </button>`,
          ).join("")}
        </div>
        <p class="hint-keys">操作: ステッカーをドラッグすると層が指についてきます（離すと90°単位にスナップ、短くはじいてもOK）<br>
        背景ドラッグ・右ドラッグで視点 / ホイール・2本指ピンチでズーム / 背景をダブルクリック・ダブルタップで視点リセット<br>
        キー: U R F D L B M E S x y z（Shift で逆回転、Alt でワイド） / 矢印キーで視点 / H ヒント / Space 実行 / Ctrl+Z 戻す</p>
      </div>
    </section>

    <header class="topbar">
      <button class="brand" data-ev="MENU" title="メニュー">${icon("cube", "icon brand-icon")} solved-rubik <span id="size-badge" class="badge"></span></button>
      <div class="tools">
        <button data-ev="SCRAMBLE" title="スクランブル">${icon("arrowPath")}<span>スクランブル</span></button>
        <button data-ev="UNDO" id="btn-undo" title="1手戻す (Ctrl+Z)">${icon("arrowUturnLeft")}<span>戻す</span></button>
        <button data-ev="RESET" title="完成状態に戻す">${icon("trash")}<span>リセット</span></button>
        <button data-action="view" title="視点リセット">${icon("viewfinder")}</button>
        <label class="speed" title="回転スピード">速度 <input id="speed" type="range" min="0.4" max="3" step="0.1" value="1"></label>
      </div>
      <div class="counter"><span id="move-count">0</span> 手</div>
    </header>

    <aside class="phases">
      <h2>${icon("academicCap")} フェーズ</h2>
      <ol id="phase-list"></ol>
      <div id="phase-detail" class="phase-detail"></div>
    </aside>

    <section id="hint-card" class="hint-card"></section>

    <footer class="bottombar">
      <button class="primary" data-ev="HINT" id="btn-hint">${icon("lightBulb")}<span>ヒント</span></button>
      <button data-ev="GUIDE" id="btn-guide">${icon("listBullet")}<span>フェーズの手順</span></button>
      <button data-ev="SOLVE" id="btn-solve"></button>
      <form id="notation" class="notation" autocomplete="off">
        <input id="notation-input" placeholder="記法で回す: R U R' U'" spellcheck="false">
      </form>
    </footer>

    <div id="toast" class="toast" role="status"></div>
    <div id="solved" class="solved">${icon("check", "icon solved-icon")}<div>完成！ <span id="solved-moves"></span></div>
      <button data-ev="SCRAMBLE">${icon("arrowPath")}<span>もう一度</span></button></div>
  `;

  root.addEventListener("click", (e) => {
    const target = (e.target as HTMLElement).closest("button");
    if (!target) return;
    if (target.dataset.size) actor.send({ type: "START", n: Number(target.dataset.size) });
    const ev = target.dataset.ev;
    if (ev) actor.send({ type: ev } as never);
    if (target.dataset.action === "view") actor.getSnapshot().context.engine.resetView();
    target.blur();
  });

  $("#speed").addEventListener("input", (e) =>
    actor.getSnapshot().context.engine.setSpeed(Number((e.target as HTMLInputElement).value)),
  );

  $("#notation").addEventListener("submit", (e) => {
    e.preventDefault();
    const input = $<HTMLInputElement>("#notation-input");
    const text = input.value.trim();
    if (text) actor.send({ type: "MOVES", notation: text });
    input.value = "";
  });

  bindKeys(actor);
  actor.subscribe(render);
  render(actor.getSnapshot());
}

function bindKeys(actor: AppActor): void {
  window.addEventListener(
    "keydown",
    (e) => {
      if ((e.target as HTMLElement).tagName === "INPUT") return;
      const snap = actor.getSnapshot();
      if (!snap.matches("playing")) return;
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "z") {
        actor.send({ type: "UNDO" });
        e.preventDefault();
        return;
      }
      if (e.ctrlKey || e.metaKey) return;
      const k = e.key;
      if (k === " ") { actor.send({ type: "PLAY_HINT" }); e.preventDefault(); return; }
      if (k === "Escape") { actor.send({ type: "CLOSE" }); return; }
      if (k === "Backspace") { actor.send({ type: "UNDO" }); e.preventDefault(); return; }
      const step = Math.PI / 12;
      const arrows: Record<string, [number, number]> = {
        ArrowLeft: [step, 0], ArrowRight: [-step, 0], ArrowUp: [0, -step], ArrowDown: [0, step],
      };
      if (arrows[k]) {
        snap.context.engine.orbit(...arrows[k]);
        e.preventDefault();
        return;
      }
      const code = e.code; // layout independent: KeyR, KeyU ...
      if (!code.startsWith("Key")) return;
      const letter = code.slice(3);
      if (letter === "H") { actor.send({ type: "HINT" }); return; }
      if (letter === "G") { actor.send({ type: "GUIDE" }); return; }
      const faces = "URFDLB";
      const slices = "MES";
      const rotations = "XYZ";
      let move = "";
      if (faces.includes(letter)) move = letter + (e.altKey ? "w" : "");
      else if (slices.includes(letter) && snap.context.n === 3) move = letter;
      else if (rotations.includes(letter)) move = letter.toLowerCase();
      if (!move) return;
      if (e.shiftKey) move += "'";
      actor.send({ type: "MOVES", notation: move });
      e.preventDefault();
    },
    true,
  );
}

function render(snap: Snapshot): void {
  const { context: ctx } = snap;
  const playing = snap.matches("playing");
  document.body.dataset.mode = playing ? "playing" : "menu";
  $("#menu").hidden = playing;

  const status = ctx.status;
  $("#size-badge").textContent = `${ctx.n}×${ctx.n}`;
  $("#move-count").textContent = String(status?.moves ?? 0);
  $<HTMLButtonElement>("#btn-undo").disabled = !status?.canUndo;

  const inHint = snap.matches({ playing: "hint" });
  const inGuide = snap.matches({ playing: { hint: "guide" } });
  $("#btn-hint").classList.toggle("active", inHint);
  $("#btn-guide").classList.toggle("active", inGuide);
  const solving = snap.matches({ playing: "autoSolve" });
  const solveBtn = $<HTMLButtonElement>("#btn-solve");
  if (solveBtn.dataset.solving !== String(solving)) {
    solveBtn.dataset.solving = String(solving);
    solveBtn.innerHTML = solving
      ? `${icon("stop")}<span>止める</span>`
      : `${icon("sparkles")}<span>自動で解く</span>`;
    solveBtn.title = solving ? "自動解法を止める" : "ヒントの手順を最後まで自動で再生";
    solveBtn.classList.toggle("active", solving);
  }

  renderPhases(ctx.n, status?.phase ?? "solved");
  renderHint(snap, inHint, inGuide);

  const toast = $("#toast");
  toast.textContent = ctx.error ?? "";
  toast.classList.toggle("show", !!ctx.error);
  if (ctx.error) {
    clearTimeout(Number(toast.dataset.timer));
    toast.dataset.timer = String(setTimeout(() => toastDismiss(), 3200));
  }

  const solved = snap.matches({ playing: "solved" });
  $("#solved").classList.toggle("show", solved);
  $("#solved-moves").textContent = solved ? `${status?.moves ?? 0} 手` : "";
}

let toastDismiss = () => {};
export function onToastTimeout(fn: () => void) {
  toastDismiss = fn;
}

function renderPhases(n: number, current: string): void {
  const order = phaseOrder(n);
  const idx = order.indexOf(current as never);
  $("#phase-list").innerHTML = order
    .filter((p) => p !== "solved")
    .map((p, i) => {
      const state = i < idx ? "done" : i === idx ? "current" : "todo";
      return `<li class="${state}"><span class="dot">${state === "done" ? "✓" : i + 1}</span>${PHASES[p].title}</li>`;
    })
    .join("");
  const info = PHASES[current as keyof typeof PHASES];
  $("#phase-detail").innerHTML = info
    ? `<h3>${info.title}</h3><p>${info.goal}</p>${info.tips.length ? `<ul>${info.tips.map((t) => `<li>${escapeHtml(t)}</li>`).join("")}</ul>` : ""}`
    : "";
}

function renderHint(snap: Snapshot, inHint: boolean, inGuide: boolean): void {
  const card = $("#hint-card");
  const hint = snap.context.hint;
  card.classList.toggle("show", inHint && !!hint);
  card.hidden = !inHint || !hint;
  if (!inHint || !hint) {
    card.innerHTML = "";
    return;
  }
  const step = hint.step;
  const phase = PHASES[step.phase];
  const busy = snap.context.status?.busy ?? false;
  const hasMoves = !!(step.alg || step.setup);
  const plan = inGuide
    ? `<ol class="plan">${hint.plan
        .map(
          (s, i) => `<li class="${i === 0 ? "now" : ""}">
            <div class="plan-text">${pieceHtml(s)}${stepText(s)}</div>
            <div class="moves">${movesHtml(s)}</div></li>`,
        )
        .join("")}</ol>`
    : "";
  card.innerHTML = `
    <div class="hint-head">
      <span class="phase-tag">${phase.title}</span>
      <button class="ghost" data-ev="CLOSE" title="閉じる (Esc)">${icon("xMark")}</button>
    </div>
    <p class="hint-text">${pieceHtml(step)}${stepText(step)}</p>
    ${hasMoves ? `<div class="moves big">${movesHtml(step)}</div>
    <div class="hint-actions">
      <button class="primary" data-ev="PLAY_HINT" ${busy ? "disabled" : ""}>${icon("play")}<span>この手順を実行 (Space)</span></button>
      <button data-ev="${inGuide ? "BRIEF" : "GUIDE"}">${icon("listBullet")}<span>${inGuide ? "手順一覧を閉じる" : `このフェーズの残り ${hint.plan.length} ステップ`}</span></button>
    </div>` : ""}
    <p class="muted small">光っているピースが対象、金色の枠が次に回す層です。自分で回してもOK — ヒントは手に合わせて進みます。</p>
    ${plan}`;
}
