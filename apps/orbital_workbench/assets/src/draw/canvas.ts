import { ref } from "vue"

const TOKENS = [
  "--bg", "--panel", "--raised", "--fg", "--fg2", "--fg3", "--line", "--line-soft", "--sun", "--ok", "--warn",
  "--bad", "--focus", "--land", "--land-line", "--grid", "--night-rgb", "--night-a",
  "--a1", "--a2", "--a3", "--a4", "--a5", "--a6", "--font-ui", "--font-mono",
  "--ev-shadow", "--ev-night", "--ev-orbit", "--ev-comm", "--ev-geo", "--ev-ops",
] as const

/** Theme tokens resolved for canvas drawing; refreshed when the theme changes. */
export const C: Record<(typeof TOKENS)[number], string> = Object.fromEntries(TOKENS.map((t) => [t, ""])) as never
/** Bumped after every palette refresh so canvases know to redraw. */
export const paletteVersion = ref(0)

export function readPalette() {
  const style = getComputedStyle(document.documentElement)
  for (const t of TOKENS) C[t] = style.getPropertyValue(t).trim()
  paletteVersion.value++
}

/** Sizes a canvas to its CSS box at device resolution and returns a context in CSS pixels. */
export function sizeCanvas(cv: HTMLCanvasElement): [number, number, CanvasRenderingContext2D] {
  const r = cv.getBoundingClientRect()
  const dpr = window.devicePixelRatio || 1
  const w = Math.max(1, Math.round(r.width))
  const h = Math.max(1, Math.round(r.height))
  if (cv.width !== w * dpr || cv.height !== h * dpr) {
    cv.width = w * dpr
    cv.height = h * dpr
  }
  const g = cv.getContext("2d")!
  g.setTransform(dpr, 0, 0, dpr, 0, 0)
  return [w, h, g]
}

/** Appends a two-digit hex alpha to a #rrggbb token. */
export const alpha = (hex: string, a: number) =>
  hex.startsWith("#") && hex.length === 7 ? hex + Math.round(a * 255).toString(16).padStart(2, "0") : hex

export const mono = (size = 10, weight = 400) => `${weight} ${size}px ${C["--font-mono"]}`
export const ui = (size = 11.5, weight = 400) => `${weight} ${size}px ${C["--font-ui"]}`
