import { allActivities, requestState } from "./domain"
import { store, openStudy, reviewing, editMission, backToReview, play, setStage, setTime, select, setPanel, setTheme, runOpenStudy, openStudyById, openRun, setWorkspace, setTimeView } from "./store"
import { fmtT, shortId } from "./format"
import type { BottomTab } from "./types"

export const MOD = /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent) ? "⌘" : "Ctrl+"

export interface Command {
  group: string
  label: string
  kbd?: string
  run: () => void
}

type MapControls = { fit: () => void; focus: () => void; frame: (box: [number, number, number, number]) => void }
/** The ground-track view registers its camera controls here when mounted. */
export const mapControls: MapControls = { fit: () => {}, focus: () => {}, frame: () => {} }

export const setTab = (tab: BottomTab) => {
  store.tab = tab
  if (!store.panels.bottom) setPanel("bottom", true)
}

/**
 * Shows a span on the timeline: opens it, zooms to the span with some margin, puts the playhead at
 * its start and scrolls the given row into view.
 */
export function showSpanInTimeline(absStart: number, absEnd: number, row: { kind: "asset" | "request" | "requests"; id: string }) {
  const run = store.run
  if (!run) return
  setTab("timeline")
  const e = run.epoch_s
  const pad = Math.max(30, (absEnd - absStart) * 0.5)
  setTimeView(absStart - e - pad, absEnd - e + pad)
  setTime(absStart - e)
  store.timelineFocus = { ...row, nonce: (store.timelineFocus?.nonce ?? 0) + 1 }
}

/**
 * The one way to show a request in the timeline: selects it, then shows its service (or, if it
 * wasn't served, its window) with the row that holds it in view.
 */
export function showServiceInTimeline(reqId: string) {
  const run = store.run
  const r = run?.requests.find((x) => x.id === reqId)
  if (!run || !r) return
  select({ kind: "request", id: reqId })
  const act = requestState(run, store.stage, reqId).act
  const byRequest = store.timelineRows.mode === "requests"
  if (act) showSpanInTimeline(act.start, act.end, byRequest ? { kind: "request", id: reqId } : { kind: "asset", id: act.asset })
  else showSpanInTimeline(r.start, r.end, byRequest ? { kind: "request", id: reqId } : { kind: "requests", id: reqId })
}

/** Shows a spacecraft's row, at its next service from the playhead (or its first). */
export function showAssetInTimeline(assetId: string) {
  const run = store.run
  if (!run) return
  const acts = allActivities(run, store.stage).filter((a) => a.asset === assetId).sort((a, b) => a.start - b.start)
  const next = acts.find((a) => a.end >= run.epoch_s + store.t) ?? acts[0]
  if (store.timelineRows.mode !== "assets") store.timelineRows.mode = "assets"
  if (next) showSpanInTimeline(next.start, next.end, { kind: "asset", id: assetId })
  else {
    setTab("timeline")
    store.timelineFocus = { kind: "asset", id: assetId, nonce: (store.timelineFocus?.nonce ?? 0) + 1 }
  }
}

export function commands(): Command[] {
  const run = store.run
  const study = openStudy()
  const list: Command[] = []
  if (study) list.push({ group: "Run", label: `Run ${study.name}`, kbd: `${MOD}↵`, run: runOpenStudy })
  if (study && (study.document || study.editable)) {
    if (reviewing()) list.push({ group: "Run", label: "Edit mission", run: () => editMission() })
    else if (store.editing) list.push({ group: "Run", label: "Back to review", run: backToReview })
  }
  if (run?.tracks.length) {
    list.push(
      { group: "Playback", label: store.playing ? "Pause" : "Play", kbd: "Space", run: () => play() },
      { group: "Playback", label: "Jump to start", kbd: "Home", run: () => setTime(0) },
    )
  }
  if (run && run.stages.length > 1) {
    list.push(
      { group: "Stage", label: "Next stage", kbd: "]", run: () => setStage(store.stage + 1) },
      { group: "Stage", label: "Previous stage", kbd: "[", run: () => setStage(store.stage - 1) },
      ...run.stages.map((s, i) => ({ group: "Stage", label: `Go to stage ${i + 1}: ${s.name}`, run: () => setStage(i) })),
    )
  }
  if (run) {
    list.push(
      ...run.assets.map((a) => ({ group: "Inspect", label: `Spacecraft ${a.id}`, run: () => (select({ kind: "asset", id: a.id }), mapControls.focus()) })),
      ...run.requests.map((r) => ({ group: "Inspect", label: `Request ${r.id} · ${r.target}`, run: () => select({ kind: "request", id: r.id }, { reveal: true }) })),
      { group: "Inspect", label: `Run ${shortId(run.id)}`, run: () => select({ kind: "run", id: run.id }) },
    )
  }
  if (study) list.push({ group: "Inspect", label: "Study settings", run: () => select({ kind: "study", id: study.id }) })
  if (study?.document) {
    list.push(
      { group: "Mission", label: "Generate requests…", run: () => select({ kind: "generate" }) },
      { group: "Mission", label: "Choose ground stations…", run: () => select({ kind: "pick-stations" }) },
      ...study.document.targets.map((t) => ({ group: "Mission", label: `Target ${t.name}`, run: () => (select({ kind: "target", id: t.id }), mapControls.focus()) })),
      ...(study.document.stations ?? []).map((st) => ({ group: "Mission", label: `Ground station ${st.name}`, run: () => (select({ kind: "station", id: st.id }), mapControls.focus()) })),
      ...study.document.fleet.map((g) => ({ group: "Mission", label: `Fleet group ${g.id}`, run: () => select({ kind: "fleet", id: g.id }) })),
    )
  }
  list.push(
    ...store.studies.map((s) => ({ group: "Open", label: `Study ${s.name}`, run: () => openStudyById(s.id) })),
    ...store.runs.slice(0, 12).map((r) => ({ group: "Open", label: `Run ${shortId(r.id)} · ${r.name} · ${r.status}`, run: () => openRun(r.id, { push: true }) })),
    { group: "Workspace", label: "Missions", run: () => setWorkspace("missions") },
    { group: "Workspace", label: "Spacecraft", run: () => setWorkspace("spacecraft") },
    { group: "Workspace", label: "Catalog", run: () => setWorkspace("catalog") },
    ...store.spacecraft.map((c) => ({ group: "Design", label: c.name, run: () => select({ kind: "design", id: c.id }) })),
    ...store.components.map((c) => ({ group: "Part", label: c.name, run: () => select({ kind: "component", id: c.id }) })),
    { group: "View", label: "Ground track", run: () => (store.view = "map") },
    { group: "View", label: "Plan changes", run: () => (store.view = "diff") },
    { group: "View", label: "Fit map to mission", kbd: "F", run: () => mapControls.fit() },
    ...(["timeline", "requests", "battery", "checks", "log"] as BottomTab[]).map((t) => ({ group: "Panel", label: `Show ${t}`, run: () => setTab(t) })),
    { group: "Layout", label: "Toggle explorer", kbd: `${MOD}B`, run: () => setPanel("left") },
    { group: "Layout", label: "Toggle bottom panel", kbd: `${MOD}J`, run: () => setPanel("bottom") },
    { group: "Layout", label: "Toggle inspector", kbd: `${MOD}I`, run: () => setPanel("right") },
    { group: "Layout", label: "Switch light / dark theme", run: () => setTheme() },
    ...(Object.keys(store.layers) as (keyof typeof store.layers)[]).map((k) => ({
      group: "Layer",
      label: `${store.layers[k] ? "Hide" : "Show"} ${LAYER_LABELS[k].toLowerCase()}`,
      run: () => (store.layers[k] = !store.layers[k]),
    })),
  )
  return list
}

export const LAYER_LABELS = { night: "Night side", tracks: "Ground tracks", beams: "Service beams", mask: "Visibility mask", labels: "Labels" }

export function handleKey(e: KeyboardEvent) {
  const target = e.target as HTMLElement
  const typing = target.matches("input, select, textarea")
  const mod = e.metaKey || e.ctrlKey
  const key = e.key.toLowerCase()
  if (mod && key === "k") return e.preventDefault(), (store.palette = true)
  if (mod && e.key === "Enter") return e.preventDefault(), runOpenStudy()
  if (e.key === "Escape") {
    store.menu = null
    if (typing) target.blur()
    return
  }
  // Dialogs own their keys; a focused control keeps Space for activating itself.
  if (typing || store.palette || target.closest("[role=dialog]")) return
  if (mod && key === "b") return e.preventDefault(), setPanel("left")
  if (mod && key === "j") return e.preventDefault(), setPanel("bottom")
  if (mod && key === "i") return e.preventDefault(), setPanel("right")
  if (mod || e.altKey) return
  const step = e.shiftKey ? 60 : 10
  switch (e.key) {
    case " ":
      if (target.closest("button, a[href], summary, [role=button], [role=menuitem], [role=tab]")) return
      e.preventDefault()
      return play()
    case "]":
      return setStage(store.stage + 1)
    case "[":
      return setStage(store.stage - 1)
    case "ArrowRight":
      e.preventDefault()
      return setTime(store.t + step)
    case "ArrowLeft":
      e.preventDefault()
      return setTime(store.t - step)
    case "Home":
      return setTime(0)
    case "f":
    case "F":
      return mapControls.focus()
  }
}

export const clockLabel = () => (store.run ? `${fmtT(store.t)} / ${fmtT(store.run.duration_s).slice(2)}` : "T+00:00")
