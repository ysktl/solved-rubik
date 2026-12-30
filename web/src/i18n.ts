// Japanese UI texts: phase guides and step explanations.
import type { CubeColor, PhaseId, Step } from "./engine";

export const COLOR_NAMES: Record<CubeColor, string> = {
  white: "白", yellow: "黄", red: "赤", orange: "オレンジ", blue: "青", green: "緑",
};

export const COLOR_CSS: Record<CubeColor, string> = {
  white: "#f5f5f5", yellow: "#ffd500", red: "#c82030", orange: "#ff7814", blue: "#1450c8", green: "#00a05a",
};

export interface PhaseInfo {
  title: string;
  goal: string;
  tips: string[];
}

export const PHASES: Record<PhaseId, PhaseInfo> = {
  centers: {
    title: "センター",
    goal: "各面の中央ブロック（センター）を1色にそろえる。",
    tips: [
      "まず白と黄色（向かい合う2面）のセンターを作ると残りが楽になります。",
      "内側の層（例: 2R, 2-3R）を回してピースを運び、外側の面を回して逃がす、を繰り返します。",
      "偶数キューブは色の配置にも注意: 白の向かいは黄、緑の右は赤（標準配色）。",
    ],
  },
  edges: {
    title: "エッジペアリング",
    goal: "同じ2色のエッジピースを1列につなげて、3x3のエッジのようにする。",
    tips: [
      "ペアにしたいピースを同じ高さの左右に置き、内側の層を回してくっつけます。",
      "そろったペアは上下の面へ逃がして、内側の層を元に戻します（センターを崩さない）。",
      "5x5で最後の2本が合わないときは「エッジパリティ」です。",
    ],
  },
  orient: {
    title: "持ち方",
    goal: "白のセンターを下（D）、黄色のセンターを上（U）にして持つ。",
    tips: ["x や z でキューブ全体を持ち替えます。以降のヒントはこの向きを基準にします。"],
  },
  cross: {
    title: "白い十字",
    goal: "下面に白い十字を作り、エッジの横の色を側面のセンターとそろえる。",
    tips: [
      "白い十字は「白と側面の色」が両方合っていないと完成ではありません。",
      "エッジを1本ずつ、すでにそろえた分を崩さないように入れます。",
    ],
  },
  first_layer: {
    title: "1段目のコーナー",
    goal: "下面の4つのコーナーを入れて、1段目を完成させる。",
    tips: [
      "入れたいコーナーを目標位置の真上（上段）に持ってきます。",
      "R U R' U'（トリガー）を、そろうまで繰り返します（最大5回）。",
      "下段の違う場所にあるときは、一度トリガーで上段に出します。",
    ],
  },
  second_layer: {
    title: "2段目のエッジ",
    goal: "中段の4本のエッジを入れて、2段目まで完成させる。",
    tips: [
      "黄色を含まない上段のエッジを探し、側面の色をセンターと合わせます。",
      "右へ: U R U' R' U' F' U F ／ 左へ: U' L' U L U F U' F'",
      "入れられるエッジが上にないときは、同じ手順で間違ったエッジを取り出します。",
    ],
  },
  yellow_cross: {
    title: "黄色い十字",
    goal: "上面に黄色い十字を作る（エッジの向きをそろえる）。",
    tips: [
      "F R U R' U' F' を使います。点 → L字 → 線 → 十字 と進みます。",
      "L字は左奥、線は横向きにしてから手順を行います。",
    ],
  },
  yellow_face: {
    title: "黄色い面",
    goal: "上面をすべて黄色にする（コーナーの向きをそろえる）。",
    tips: ["Sune: R U R' U R U2 R' を、U で向きを調整しながら繰り返します。"],
  },
  ll_corners: {
    title: "上段コーナーの位置",
    goal: "上段の4つのコーナーを正しい位置に置く。",
    tips: [
      "側面で同じ色が2つ並んだ「ヘッドライト」を探し、奥（B）に向けます。",
      "R' F R' B2 R F' R' B2 R2（A-perm）を行います。",
    ],
  },
  ll_edges: {
    title: "上段エッジの位置",
    goal: "上段のエッジを入れ替えて完成させる。",
    tips: [
      "1面そろっている側を奥にして U-perm を使います。",
      "R U' R U R U R U' R' U' R2 （逆回りは R2 U R U R' U' R' U' R' U R'）",
    ],
  },
  solved: { title: "完成", goal: "おめでとうございます！", tips: [] },
};

export const PHASE_ORDER_3: PhaseId[] = [
  "orient", "cross", "first_layer", "second_layer", "yellow_cross", "yellow_face", "ll_corners", "ll_edges", "solved",
];

export function phaseOrder(n: number): PhaseId[] {
  return n >= 4 ? ["centers", "edges", ...PHASE_ORDER_3] : PHASE_ORDER_3;
}

function piece(step: Step): string {
  return step.piece.map((c) => COLOR_NAMES[c]).join("・");
}

export function stepText(step: Step): string {
  const p = piece(step);
  switch (step.kind) {
    case "rotate":
      return "キューブ全体を持ち替えて、白のセンターを下（D）にします。";
    case "cross_edge":
      return `${p}のエッジを、下面の白い十字の正しい位置へ入れます。`;
    case "corner_eject":
      return `${p}のコーナーが下段の違う位置（または向き）にあります。トリガーで上段に取り出します。`;
    case "corner_insert":
      return step.setup
        ? `${p}のコーナーを U で目標の真上へ動かし、トリガーを ${step.repeat} 回繰り返して入れます。`
        : `${p}のコーナーは目標の真上にあります。トリガーを ${step.repeat} 回繰り返して入れます。`;
    case "edge_eject":
      return "上段に入れられるエッジがありません。中段の間違ったエッジを上段へ取り出します。";
    case "edge_insert_right":
      return `${p}のエッジを側面のセンターとそろえて、右下の中段へ入れます。`;
    case "edge_insert_left":
      return `${p}のエッジを側面のセンターとそろえて、左下の中段へ入れます。`;
    case "yellow_cross_alg":
      return "F R U R' U' F' で上面の黄色い十字に近づけます。";
    case "sune":
      return "Sune（R U R' U R U2 R'）で上面の黄色をそろえていきます。";
    case "corner_cycle":
      return "A-perm で上段コーナーを正しい位置へ回します。";
    case "edge_cycle":
      return "U-perm で上段エッジを3本入れ替えます。";
    case "final_turn":
      return "最後に上面を回してそろえます！";
    case "oll_parity":
      return "OLLパリティ: エッジが1本だけ裏返っています。前面上のエッジに対してパリティ手順を行います。";
    case "pll_parity":
      return "PLLパリティ: 向かい合う2本のエッジを入れ替えるパリティ手順を行います。";
    case "centers_guide":
      return "光っているセンターピースがまだそろっていません。内側の層を回して同じ色を集めましょう（自動の手順ヒントは今後対応予定）。";
    case "edges_guide":
      return "光っているエッジがまだペアになっていません。同じ色の組を1列にそろえましょう（自動の手順ヒントは今後対応予定）。";
    case "unsupported":
      return "このサイズのヒントはまだ対応していません。";
    case "stuck":
      return "ヒントを計算できませんでした。少し回してからもう一度試してください。";
    case "none":
      return "完成しています！";
  }
}

export function stepMoves(step: Step): { setup: string; alg: string; repeat: number } {
  return { setup: step.setup, alg: step.alg, repeat: step.repeat };
}
