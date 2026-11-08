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

/** A run's start as an absolute local time, e.g. "Nov 6, 04:42" (with the year when it isn't this year). */
export function fmtRunTime(iso: string): string {
  const d = new Date(iso)
  const year = d.getFullYear() === new Date().getFullYear() ? undefined : "numeric"
  return d.toLocaleString(undefined, { year, month: "short", day: "numeric", hour: "2-digit", minute: "2-digit", hour12: false })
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

/** Engine units to display form: deg → °, W/m2 → " W/m²", ratio → none. */
export function fmtUnit(unit: string | null | undefined): string {
  if (!unit || unit === "ratio" || unit === "1") return ""
  return ({ deg: "°", "deg/s": "°/s", W_m2: " W/m²", "W/m2": " W/m²" } as Record<string, string>)[unit] ?? ` ${unit}`
}

/** A check id as words, without its unit suffix: "minimum_nominal_irradiance_w_m2" → "Minimum nominal irradiance". */
export const checkName = (id: string) => checkLabel(id).replace(/ \(.*\)$/, "")

/** "0.000088 W/m² against a 0.0001 W/m² minimum", or "not met" for yes/no checks. */
export function fmtCheck(b: { actual: unknown; limit: unknown; unit: string | null; comparison: string | null }): string {
  if (typeof b.actual !== "number" || typeof b.limit !== "number") return typeof b.limit === "number" ? `${fmtNum(b.limit, 2)}${fmtUnit(b.unit)} limit not met` : "not met"
  const u = fmtUnit(b.unit)
  const kind = b.comparison?.includes("min") ? "minimum" : b.comparison?.includes("max") ? "maximum" : "limit"
  return `${fmtNum(b.actual, 2)}${u} against a ${fmtNum(b.limit, 2)}${u} ${kind}`
}
