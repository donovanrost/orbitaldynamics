// Mission epochs are seconds since J2000, shown on a UTC clock as the engine's studies are authored.
const J2000_MS = Date.UTC(2000, 0, 1, 12, 0, 0)

export const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v))
export const wrap = (deg: number) => deg - 360 * Math.floor((deg + 180) / 360)
export const norm = (deg: number) => ((((deg % 360) + 540) % 360) - 180)

export function fmtT(seconds: number): string {
  const s = Math.max(0, Math.round(seconds))
  const h = Math.floor(s / 3600)
  const mm = String(Math.floor((s % 3600) / 60)).padStart(2, "0")
  const ss = String(s % 60).padStart(2, "0")
  return h ? `T+${h}:${mm}:${ss}` : `T+${mm}:${ss}`
}

export const fmtClock = (seconds: number) => fmtT(seconds).slice(2)

export const fmtUTC = (abs: number) =>
  new Date(J2000_MS + abs * 1000).toISOString().replace("T", " ").slice(0, 19) + " UTC"

export function fmtNum(v: number | null | undefined, digits = 1): string {
  if (v == null || Number.isNaN(v)) return "—"
  if (v !== 0 && Math.abs(v) < 0.01) return v.toExponential(1)
  return (+v).toFixed(digits).replace(/\.0+$/, "").replace(/(\.\d*?)0+$/, "$1")
}

export const fmtLat = (v: number) => `${Math.abs(v).toFixed(2)}°${v >= 0 ? "N" : "S"}`
export const fmtLon = (v: number) => `${Math.abs(v).toFixed(2)}°${v >= 0 ? "E" : "W"}`
export const humanize = (s: string) => s.replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase())
export const shortId = (id: string) => id.slice(0, 8)

export function fmtElapsed(ms: number | null | undefined): string {
  if (ms == null) return "—"
  return ms < 1000 ? `${ms} ms` : `${(ms / 1000).toFixed(1)} s`
}

export function fmtAgo(iso: string): string {
  const s = (Date.now() - new Date(iso).getTime()) / 1000
  if (s < 60) return "just now"
  if (s < 3600) return `${Math.floor(s / 60)} min ago`
  if (s < 86400) return `${Math.floor(s / 3600)} h ago`
  return new Date(iso).toLocaleDateString(undefined, { month: "short", day: "numeric" })
}

/** "minimum_nominal_irradiance_w_m2" → "Minimum nominal irradiance (W/m²)" */
export function checkLabel(key: string): string {
  const units: [RegExp, string][] = [
    [/_deg$/, " (°)"],
    [/_w_m2$/, " (W/m²)"],
    [/_deg_s$/, " (°/s)"],
    [/_s$/, " (s)"],
  ]
  for (const [re, unit] of units) if (re.test(key)) return humanize(key.replace(re, "")) + unit
  return humanize(key)
}
