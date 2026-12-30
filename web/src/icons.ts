// Heroicons (24px outline) inlined as SVG markup.
import arrowPath from "heroicons/24/outline/arrow-path.svg" with { type: "text" };
import arrowUturnLeft from "heroicons/24/outline/arrow-uturn-left.svg" with { type: "text" };
import lightBulb from "heroicons/24/outline/light-bulb.svg" with { type: "text" };
import play from "heroicons/24/outline/play.svg" with { type: "text" };
import xMark from "heroicons/24/outline/x-mark.svg" with { type: "text" };
import listBullet from "heroicons/24/outline/list-bullet.svg" with { type: "text" };
import cube from "heroicons/24/outline/cube.svg" with { type: "text" };
import cubeTransparent from "heroicons/24/outline/cube-transparent.svg" with { type: "text" };
import sparkles from "heroicons/24/outline/sparkles.svg" with { type: "text" };
import viewfinder from "heroicons/24/outline/viewfinder-circle.svg" with { type: "text" };
import home from "heroicons/24/outline/home.svg" with { type: "text" };
import check from "heroicons/24/outline/check-circle.svg" with { type: "text" };
import academicCap from "heroicons/24/outline/academic-cap.svg" with { type: "text" };
import trash from "heroicons/24/outline/trash.svg" with { type: "text" };
import stop from "heroicons/24/outline/stop.svg" with { type: "text" };

export const icons = {
  arrowPath, arrowUturnLeft, lightBulb, play, xMark, listBullet, cube, cubeTransparent,
  sparkles, viewfinder, home, check, academicCap, trash, stop,
} as const;

export type IconName = keyof typeof icons;

export function icon(name: IconName, cls = "icon"): string {
  return icons[name].replace("<svg", `<svg class="${cls}" aria-hidden="true"`);
}
