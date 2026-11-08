import { reactive, watch } from "vue"
import { api, ApiError } from "./api"
import { connectRuns } from "./socket"
import { clamp, fmtRunTime, shortId } from "./format"
import { executed, stageMeta } from "./domain"
import { applyDrafts, cannotDelete, findItem, generate, itemPrefix, items, newItem, newRequest, NOUN, stationFromSite, type GenerateSpec, type ItemKind } from "./mission"
import type { ProposedGrid } from "./draw/map"
import type { Assembly, BottomTab, Component, ComponentKind, GroundSite, MissionDocument, MissionStation, MissionTarget, RunDetail, RunSummary, Selection, PartChange, PartPreview, RequestFilter, Spacecraft, Study, WorkspaceId } from "./types"

export interface Toast {
  id: number
  message: string
  tone?: "error"
  action?: { label: string; run: () => void }
}

export interface MenuItem {
  label?: string
  kbd?: string
  heading?: string
  sep?: boolean
  disabled?: boolean
  run?: () => void
}

const narrow = window.matchMedia("(max-width: 760px)")

function stored<T>(key: string, fallback: T): T {
  try {
    const raw = localStorage.getItem(key)
    return raw ? { ...fallback, ...JSON.parse(raw) } : fallback
  } catch {
    return fallback
  }
}

function persist(key: string, value: unknown) {
  try {
    localStorage.setItem(key, JSON.stringify(value))
  } catch {
    /* storage unavailable: layout simply isn't remembered */
  }
}

export const store = reactive({
  ready: false,
  bootError: null as string | null,
  connected: false,
  libraryVersion: "",
  spacecraft: [] as Spacecraft[],
  componentKinds: [] as ComponentKind[],
  components: [] as Component[],
  groundSites: [] as GroundSite[],
  /** Catalog sites ticked in the station picker, shared with the map. */
  stationPick: [] as string[],
  /** A timeline row to bring into view; the nonce makes repeating the same request scroll again. */
  timelineFocus: null as { kind: "asset" | "request" | "requests"; id: string; nonce: number } | null,
  /** Targets the request generator would add, previewed on the map until applied or abandoned. */
  gridPreview: null as ProposedGrid | null,
  /** Catalog sites the picker's filter currently shows. */
  stationShown: [] as string[],
  studies: [] as Study[],
  runs: [] as RunSummary[],

  openStudyId: null as string | null,
  run: null as RunDetail | null,
  runLoading: false,

  /** Which workspace the rail shows. */
  workspace: (stored("owb.workspace", { value: "missions" }) as { value: WorkspaceId }).value,
  /** Spacecraft workspace: the open design and the selected bill-of-materials line. */
  designId: null as string | null,
  designLine: null as string | null,
  /** Catalog workspace view. */
  catalog: {
    kind: "battery",
    search: "",
    filters: {} as Record<string, Record<string, [string, string]>>,
    origins: { built_in: true, team: true },
    verifiedOnly: false,
    showRecorded: false,
    sort: { col: "name", dir: 1 },
    pinned: [] as string[],
    part: null as string | null,
  },
  stage: 0,
  t: 0,
  /** Visible part of the run on the timeline and battery charts, seconds from epoch; null shows it all. */
  timeView: null as { start: number; end: number } | null,
  /** Experimental timeline encoding; see TimelineStyle. */
  timelineStyle: stored("owb.timelineStyle", { service: "sun", window: "fill" }) as {
    service: "sun" | "asset" | "asset-edge" | "neutral"
    window: "fill" | "outline" | "faint"
  },
  /** Event types hidden from the timeline and map; anything not listed is shown. */
  hiddenEvents: stored("owb.hiddenEvents", {}) as Record<string, boolean>,
  /** Timeline rows: one per spacecraft or one per request, and how requests are ordered. */
  timelineRows: stored("owb.timelineRows", { mode: "assets", sort: "status" }) as { mode: "assets" | "requests"; sort: "status" | "window" | "id" },
  /** Spacecraft rows expanded past the lane limit on the timeline. */
  expandedRows: {} as Record<string, boolean>,
  playing: false,
  speed: 20,
  sel: { kind: "none" } as Selection,
  view: "map" as "map" | "diff" | "runs",
  tab: "timeline" as BottomTab,
  /**
   * Edit mode opens the current mission for changes. Otherwise a completed run is reviewed
   * read-only, and every value shown comes from that run.
   */
  editing: false,
  /** What review looked like when editing began, so returning restores it. */
  reviewReturn: null as { runId: string; sel: Selection } | null,
  /** A run started from the editor, and the run under review then: offered as its baseline. */
  baselineFor: null as { runId: string; baselineId: string } | null,
  /** The part change open in the Spacecraft workspace, and the chosen option's preview. */
  partChange: null as PartChange | null,
  partPreview: null as PartPreview | null,
  /** Which requests the Requests table lists. */
  requestFilter: "all" as RequestFilter,
  layers: stored("owb.layers", { night: true, tracks: true, beams: true, mask: true, labels: true }),
  /** Ground-track window in orbits behind and ahead of the playhead; −1 shows everything. */
  track: stored("owb.track", { trail: 1, lead: 0.5 }),
  panels: { ...stored("owb.panels", { left: true, right: true, bottom: true }), ...(narrow.matches ? { left: false, right: false } : {}) },
  sizes: stored("owb.sizes", { left: 248, right: 312, bottom: 260 }),
  theme: (stored("owb.theme", { value: "system" }) as { value: "system" | "light" | "dark" }).value,

  /** Unsaved edits, keyed "study:<id>" or "design:<id>", field → raw input text. */
  drafts: {} as Record<string, Record<string, string>>,
  saving: false,
  starting: false,
  toasts: [] as Toast[],
  palette: false,
  menu: null as { x: number; y: number; items: MenuItem[] } | null,
  compare: null as RunDetail | null,
})

watch(() => store.layers, (v) => persist("owb.layers", v), { deep: true })
watch(() => store.track, (v) => persist("owb.track", v), { deep: true })
watch(() => store.timelineStyle, (v) => persist("owb.timelineStyle", v), { deep: true })
watch(() => store.hiddenEvents, (v) => persist("owb.hiddenEvents", v), { deep: true })
watch(() => store.timelineRows, (v) => persist("owb.timelineRows", v), { deep: true })
watch(() => store.panels, (v) => persist("owb.panels", v), { deep: true })
watch(() => store.sizes, (v) => persist("owb.sizes", v), { deep: true })
watch(() => store.theme, (v) => persist("owb.theme", { value: v }))
watch(() => store.workspace, (v) => persist("owb.workspace", { value: v }))

export const isNarrow = () => narrow.matches
narrow.addEventListener("change", () => {
  store.panels.left = !narrow.matches
  store.panels.right = !narrow.matches
})

// ---------- derived lookups ----------

export const openStudy = () => store.studies.find((s) => s.id === store.openStudyId) ?? null
export const studyRuns = (studyId: string | null) => store.runs.filter((r) => r.study_id === studyId)
/** Reviewing: a completed run of the open study is open and the mission editor isn't. */
export const reviewing = () =>
  !store.editing && store.run?.status === "completed" && store.run.study_id === store.openStudyId && store.workspace === "missions"

/**
 * While editing, the run whose results still show beside the current mission (tracks, timeline,
 * request results). Null when reviewing, since then everything shown is the run's.
 */
export const referenceRun = () =>
  store.workspace === "missions" && !reviewing() && store.run?.status === "completed" && store.run.study_id === store.openStudyId ? store.run : null

/** Opens the current mission for editing, remembering the review to come back to. */
export function editMission(sel?: Selection) {
  if (store.run && !store.editing) store.reviewReturn = { runId: store.run.id, sel: store.sel }
  store.editing = true
  select(sel ?? (store.openStudyId ? { kind: "study", id: store.openStudyId } : { kind: "none" }), { inspect: true })
}

/** Back to read-only review of the open run, with the selection it had. */
export function backToReview() {
  store.editing = false
  const back = store.reviewReturn
  store.reviewReturn = null
  if (back && back.runId === store.run?.id) store.sel = back.sel
  else if (store.run) store.sel = { kind: "run", id: store.run.id }
}

/** Studies that fly a design: illumination studies by their spacecraft, missions by any fleet group. */
export const designUsers = (designId: string) =>
  store.studies.filter((s) => s.params?.spacecraft_id === designId || !!s.document?.fleet.some((g) => g.design_id === designId))

/** The open study's newest run. */
export const latestRun = () => studyRuns(store.openStudyId)[0] ?? null
export const isSelected = (kind: Selection["kind"], id?: string) =>
  store.sel.kind === kind && (id === undefined || ("id" in store.sel && store.sel.id === id))
export const hasDraft = (key: string) => Object.keys(store.drafts[key] ?? {}).length > 0
export const currentStage = () => store.run?.stages[store.stage]

// ---------- toasts & menus ----------

let toastId = 0
export function toast(message: string, opts: Omit<Toast, "id" | "message"> = {}) {
  const id = ++toastId
  store.toasts.push({ id, message, ...opts })
  setTimeout(() => dismissToast(id), opts.tone === "error" ? 8000 : 5000)
}
export const dismissToast = (id: number) => (store.toasts = store.toasts.filter((t) => t.id !== id))
export const showMenu = (x: number, y: number, items: MenuItem[]) => (store.menu = { x, y, items })
export const closeMenu = () => (store.menu = null)

function fail(e: unknown) {
  toast(e instanceof ApiError ? e.message : "Something went wrong. Check the server log for details.", { tone: "error" })
}

// ---------- selection, time, stages ----------

export function setWorkspace(ws: WorkspaceId) {
  store.workspace = ws
  if (ws === "spacecraft" && !store.spacecraft.some((s) => s.id === store.designId)) store.designId = store.spacecraft[0]?.id ?? null
}

/**
 * `reveal` moves the playhead to a request's service; `inspect` says the user asked to see the
 * item's details (a table row), so narrow layouts open the inspector over the panel.
 */
export function select(sel: Selection, opts: { reveal?: boolean; inspect?: boolean } = {}) {
  // Designs and parts have their own workspaces; selecting one opens it there.
  if (sel.kind === "design") {
    store.designId = sel.id
    store.designLine = null
    return setWorkspace("spacecraft")
  }
  if (sel.kind === "component") {
    const c = store.components.find((x) => x.id === sel.id)
    if (c) store.catalog.kind = c.kind
    store.catalog.part = sel.id
    return setWorkspace("catalog")
  }
  store.sel = sel
  if (opts.reveal && sel.kind === "request" && store.run) {
    const act = currentStage()?.activities.find((a) => a.req === sel.id)
    if (act) setTime(act.start - store.run.epoch_s)
  }
  if (narrow.matches) {
    store.panels.left = false
    if (opts.inspect) store.panels.right = true
  }
}

export function setTime(t: number) {
  store.t = clamp(t, 0, store.run?.duration_s ?? 0)
}

export function setStage(i: number) {
  if (!store.run?.stages.length) return
  store.stage = clamp(i, 0, store.run.stages.length - 1)
  const asOf = stageMeta(store.run, store.stage).asOf
  if (asOf != null && store.t < asOf - store.run.epoch_s) setTime(asOf - store.run.epoch_s)
}

// ---------- time window ----------

/** Zooming stops at a span where a 1 s step is still a few pixels wide. */
const MIN_SPAN_S = 20

export const timeWindow = () => store.timeView ?? { start: 0, end: store.run?.duration_s ?? 1 }

export function setTimeView(start: number, end: number) {
  const total = store.run?.duration_s ?? 0
  if (!total) return
  const span = clamp(end - start, Math.min(MIN_SPAN_S, total), total)
  const from = clamp(start, 0, total - span)
  store.timeView = span >= total ? null : { start: from, end: from + span }
}

/** Zooms by `factor` (>1 zooms in) keeping time `at` under the same point. */
export function zoomTime(factor: number, at?: number) {
  const v = timeWindow()
  const anchor = at ?? (v.start + v.end) / 2
  const f = (anchor - v.start) / (v.end - v.start)
  const span = (v.end - v.start) / factor
  setTimeView(anchor - f * span, anchor - f * span + span)
}

export function panTime(seconds: number) {
  const v = timeWindow()
  setTimeView(v.start + seconds, v.end + seconds)
}

/** Frames every opportunity and service in the current stage. */
export function fitServices() {
  const run = store.run
  const stage = run?.stages[store.stage]
  if (!run || !stage) return
  const spans = [...stage.opps, ...stage.activities, ...executed(run, store.stage)]
  if (!spans.length) return (store.timeView = null)
  const lo = Math.min(...spans.map((s) => s.start)) - run.epoch_s
  const hi = Math.max(...spans.map((s) => s.end)) - run.epoch_s
  const pad = Math.max(10, (hi - lo) * 0.06)
  setTimeView(lo - pad, hi + pad)
}

// Keep the playhead in view while it plays or steps past the edge.
watch(
  () => store.t,
  (t) => {
    const v = store.timeView
    if (!v || (t >= v.start && t <= v.end)) return
    const span = v.end - v.start
    setTimeView(t - span * 0.1, t + span * 0.9)
  },
)

let lastFrame = 0
function tick(ts: number) {
  if (!store.playing || !store.run) return
  const dt = lastFrame ? (ts - lastFrame) / 1000 : 0
  lastFrame = ts
  store.t = Math.min(store.run.duration_s, store.t + dt * store.speed)
  if (store.t >= store.run.duration_s) store.playing = false
  else requestAnimationFrame(tick)
}

export function play(on = !store.playing) {
  if (!store.run?.tracks.length) return
  store.playing = on
  lastFrame = 0
  if (on) {
    if (store.t >= store.run.duration_s) store.t = 0
    requestAnimationFrame(tick)
  }
}

// ---------- loading ----------

function firstServiceTime(run: RunDetail) {
  const starts = run.stages[0]?.activities.map((a) => a.start) ?? []
  return starts.length ? Math.max(0, Math.min(...starts) - run.epoch_s + 4) : 0
}

export async function openRun(id: string, opts: { push?: boolean } = {}) {
  store.runLoading = true
  try {
    const run = await api.run(id)
    const sameRun = store.run?.id === id
    store.run = run
    store.openStudyId = run.study_id
    store.compare = null
    if (!sameRun) {
      // Opening another run means reviewing it.
      store.editing = false
      store.reviewReturn = null
      store.playing = false
      store.timeView = null
      store.expandedRows = {}
      store.stage = 0
      store.t = firstServiceTime(run)
      if (!["asset", "request"].includes(store.sel.kind) || !run.assets.length) select({ kind: "study", id: run.study_id })
    }
    const path = `/runs/${id}`
    if (location.pathname !== path) history[opts.push ? "pushState" : "replaceState"](null, "", path)
  } catch (e) {
    fail(e)
  } finally {
    store.runLoading = false
  }
}

export async function openStudyById(id: string) {
  store.openStudyId = id
  store.editing = false
  store.reviewReturn = null
  select({ kind: "study", id })
  const runs = studyRuns(id)
  const best = runs.find((r) => r.status === "completed") ?? runs[0]
  if (best) await openRun(best.id, { push: true })
  else {
    store.run = null
    store.playing = false
    if (location.pathname !== "/") history.pushState(null, "", "/")
  }
}

export async function boot() {
  try {
    const ws = await api.workspace()
    store.libraryVersion = ws.library_version
    store.spacecraft = ws.spacecraft
    store.componentKinds = ws.component_kinds ?? []
    store.components = ws.components ?? []
    store.groundSites = ws.ground_sites ?? []
    store.studies = ws.studies
    store.runs = ws.runs
    const fromUrl = location.pathname.match(/^\/runs\/([0-9a-f-]{36})$/)?.[1]
    if (fromUrl) await openRun(fromUrl)
    else if (ws.runs.find((r) => r.status === "completed")) await openRun(ws.runs.find((r) => r.status === "completed")!.id)
    else if (ws.studies.length) await openStudyById(ws.studies.find((s) => s.kind === "operations")?.id ?? ws.studies[0].id)
    store.ready = true
  } catch (e) {
    store.bootError = e instanceof ApiError ? e.message : String(e)
  }
  connectRuns(onRunUpdated, (connected) => (store.connected = connected))
  window.addEventListener("popstate", () => {
    const id = location.pathname.match(/^\/runs\/([0-9a-f-]{36})$/)?.[1]
    if (id && id !== store.run?.id) openRun(id)
  })
}

function onRunUpdated(summary: RunSummary) {
  const i = store.runs.findIndex((r) => r.id === summary.id)
  const before = i >= 0 ? store.runs[i] : null
  if (i >= 0) store.runs[i] = summary
  else store.runs.unshift(summary)

  if (store.run?.id === summary.id) {
    Object.assign(store.run, summary)
    if (summary.status === "completed" && before?.status !== "completed") openRun(summary.id).then(() => offerBaseline(summary.id))
  }
  if (before && before.status !== summary.status) {
    if (summary.status === "completed")
      toast(`Run ${shortId(summary.id)} finished in ${((summary.elapsed_ms ?? 0) / 1000).toFixed(1)} s`, {
        action: store.run?.id === summary.id ? undefined : { label: "Open", run: () => openRun(summary.id, { push: true }) },
      })
    if (summary.status === "failed") toast(`Run ${shortId(summary.id)} failed: ${summary.error ?? summary.phase}`, { tone: "error" })
  }
}

// ---------- editing ----------

export function setDraft(key: string, field: string, value: string, original: string) {
  const draft = { ...(store.drafts[key] ?? {}) }
  if (value === original) delete draft[field]
  else draft[field] = value
  store.drafts[key] = draft
}

export const revertDraft = (key: string) => delete store.drafts[key]

const asForm = (params: object) =>
  Object.fromEntries(Object.entries(params).map(([k, v]) => [k, v == null ? "" : String(v)])) as Record<string, string>

export async function saveStudy(id: string): Promise<boolean> {
  const study = store.studies.find((s) => s.id === id)
  if (study?.kind === "mission") return saveMission(id)
  if (!study?.params) return false
  const draft = store.drafts[`study:${id}`] ?? {}
  const params: Record<string, string> = { name: study.name, ...asForm(study.params), ...draft }
  if (!params.spacecraft_id) params.spacecraft_id = store.spacecraft[0]?.id ?? ""
  store.saving = true
  try {
    const saved = await api.updateStudy(id, params)
    store.studies = store.studies.map((s) => (s.id === id ? saved : s))
    revertDraft(`study:${id}`)
    return true
  } catch (e) {
    fail(e)
    return false
  } finally {
    store.saving = false
  }
}

export async function saveDesign(id: string) {
  const craft = store.spacecraft.find((s) => s.id === id)
  if (!craft) return
  const params = { name: craft.name, ...asForm(craft.params), ...(store.drafts[`design:${id}`] ?? {}) }
  store.saving = true
  try {
    const saved = await api.updateSpacecraft(id, params)
    store.spacecraft = store.spacecraft.map((s) => (s.id === id ? saved : s))
    revertDraft(`design:${id}`)
    toast(`Saved ${saved.name}. Studies keep the copy they captured; edit a study to pick up the change.`)
  } catch (e) {
    fail(e)
  } finally {
    store.saving = false
  }
}

const DESIGN_DEFAULTS = {
  altitude_km: 600,
  node_hour: 18,
  dry_mass_kg: 250,
  energy_wh: 100,
  mirror_area_m2: 400,
  mirror_dimension_m: 20,
  reflectivity: 0.9,
  tracking_rate: 2,
}

export async function createDesign(from?: Spacecraft) {
  try {
    const craft = from
      ? await api.duplicateSpacecraft(from.id)
      : await api.createSpacecraft({ ...asForm(DESIGN_DEFAULTS), name: "New mirror spacecraft" })
    store.spacecraft.push(craft)
    select({ kind: "design", id: craft.id })
  } catch (e) {
    fail(e)
  }
}

// ---------- missions ----------

/**
 * Saves a mission study's pending edits, after applying `edit` to the edited document. `edit`
 * may return a message to cancel the save. The server compiles and checks the result.
 */
export async function saveMission(id: string, edit?: (doc: MissionDocument) => string | void, message?: string): Promise<boolean> {
  const study = store.studies.find((s) => s.id === id)
  if (!study?.document) return false
  const key = `study:${id}`
  const drafts = store.drafts[key] ?? {}
  let applied
  try {
    applied = applyDrafts(study.document, drafts)
    const problem = edit?.(applied.doc)
    if (problem) return toast(problem, { tone: "error" }), false
  } catch (e) {
    return toast((e as Error).message, { tone: "error" }), false
  }
  store.saving = true
  try {
    const saved = await api.updateMission(id, applied.doc, drafts.name ?? study.name)
    store.studies = store.studies.map((s) => (s.id === id ? saved : s))
    revertDraft(key)
    // Keep a renamed item selected under its new name.
    const sel = store.sel
    const renamed = applied.renames.find(([k, from]) => sel.kind === k && "id" in sel && sel.id === from)
    if (renamed) store.sel = { kind: renamed[0], id: renamed[2] }
    if (message) toast(message)
    return true
  } catch (e) {
    fail(e)
    return false
  } finally {
    store.saving = false
  }
}

/** Drops pending edits to one fleet group, target or request. */
export function revertItem(studyId: string, kind: ItemKind, id: string) {
  const key = `study:${studyId}`
  const draft = Object.fromEntries(Object.entries(store.drafts[key] ?? {}).filter(([k]) => !k.startsWith(itemPrefix(kind, id))))
  if (Object.keys(draft).length) store.drafts[key] = draft
  else revertDraft(key)
}


/** Adds a fleet group, target or request (a copy of `sourceId` when given) and selects it. */
export async function addMissionItem(studyId: string, kind: ItemKind, opts: { from?: string; target?: string } = {}) {
  let id = ""
  const ok = await saveMission(studyId, (doc) => {
    const item = kind === "request" && opts.target ? newRequest(doc, opts.target) : newItem(doc, kind, opts.from ? findItem(doc, kind, opts.from) : undefined)
    id = item.id
    ;(items(doc, kind) as unknown[]).push(item)
  })
  if (ok) {
    select({ kind, id })
    toast(`Added ${NOUN[kind]} ${id}.`)
  }
}

/** Adds a target where the user clicked on the map, optionally with a request at it. */
export async function addTargetAt(studyId: string, lon: number, lat: number, withRequest = false) {
  let id = ""
  const ok = await saveMission(studyId, (doc) => {
    const t = newItem(doc, "target") as MissionTarget
    id = t.id
    Object.assign(t, { latitude_deg: +lat.toFixed(4), longitude_deg: +lon.toFixed(4) })
    doc.targets.push(t)
    if (withRequest) doc.requests.push(newRequest(doc, id))
  })
  if (ok) select({ kind: "target", id })
  return ok
}

/** Adds a ground station where the user clicked on the map. */
export async function addStationAt(studyId: string, lon: number, lat: number) {
  let id = ""
  const ok = await saveMission(studyId, (doc) => {
    const st = newItem(doc, "station") as MissionStation
    id = st.id
    Object.assign(st, { latitude_deg: +lat.toFixed(4), longitude_deg: +lon.toFixed(4) })
    items(doc, "station").push(st)
  })
  if (ok) select({ kind: "station", id })
  return ok
}

/** Adds the chosen catalog sites as mission stations in one save, with any pending edits. */
export async function addCatalogStations(studyId: string, siteIds: string[]) {
  const sites = siteIds.map((id) => store.groundSites.find((s) => s.id === id)).filter((s): s is GroundSite => !!s)
  let added: string[] = []
  const ok = await saveMission(studyId, (doc) => {
    added = sites.map((site) => {
      const st = stationFromSite(doc, site)
      items(doc, "station").push(st)
      return st.id
    })
  })
  if (ok) {
    store.stationPick = []
    select(added.length === 1 ? { kind: "station", id: added[0] } : { kind: "study", id: studyId })
    toast(`Added ${added.length} ground ${added.length === 1 ? "station" : "stations"}.`)
  }
  return ok
}

/** Adds generated targets and requests in one save. */
export async function generateRequests(studyId: string, spec: GenerateSpec) {
  let made = { targets: 0, requests: 0 }
  const ok = await saveMission(studyId, (doc) => {
    const out = generate(doc, spec)
    if (!out.requests.length) return "Those settings produce no requests: check the windows fit the service duration."
    doc.targets.push(...out.targets)
    doc.requests = spec.replace ? out.requests : [...doc.requests, ...out.requests]
    made = { targets: out.targets.length, requests: out.requests.length }
  })
  if (ok) {
    select({ kind: "study", id: studyId })
    toast(`Added ${made.requests} requests${made.targets ? ` at ${made.targets} new targets` : ""}${spec.replace ? ", replacing the previous requests" : ""}.`)
  }
  return ok
}

export async function deleteMissionItem(studyId: string, kind: ItemKind, id: string) {
  const ok = await saveMission(studyId, (doc) => {
    const problem = cannotDelete(doc, kind, id)
    if (problem) return problem
    const list = items(doc, kind) as { id: string }[]
    list.splice(list.findIndex((x) => x.id === id), 1)
  })
  if (ok) {
    if (store.sel.kind === kind && store.sel.id === id) select({ kind: "study", id: studyId })
    toast(`Deleted ${NOUN[kind]} ${id}.`)
  }
}

export async function createMission(design: Spacecraft) {
  try {
    const study = await api.createMission({ design_id: design.id, name: `${design.name.split(" ·")[0]} mission`.slice(0, 80) })
    store.studies.push(study)
    setWorkspace("missions")
    await openStudyById(study.id)
    toast(`Created ${study.name}. Add spacecraft, targets and requests in the explorer, then run it.`)
  } catch (e) {
    fail(e)
  }
}

/** Turns an illumination study into an editable mission in place; its past runs are kept. */
export async function convertToMission(studyId: string, designId: string) {
  try {
    const saved = await api.convertStudy(studyId, designId)
    store.studies = store.studies.map((s) => (s.id === studyId ? saved : s))
    revertDraft(`study:${studyId}`)
    toast(`${saved.name} is now a mission. Its spacecraft use ${store.spacecraft.find((c) => c.id === designId)?.name}.`)
  } catch (e) {
    fail(e)
  }
}

/** Runs the open study, saving its pending edits first. */
export async function runOpenStudy() {
  const study = openStudy()
  if (!study || store.starting) return
  store.starting = true
  // The run being reviewed (or edited against) becomes the new run's suggested baseline.
  const reference = store.run?.study_id === study.id && store.run.status === "completed" ? store.run : null
  try {
    if (hasDraft(`study:${study.id}`) && !(await saveStudy(study.id))) return
    const run = await api.startRun(study.id)
    if (!store.runs.some((r) => r.id === run.id)) store.runs.unshift(run)
    store.baselineFor = reference ? { runId: run.id, baselineId: reference.id } : null
    store.editing = false
    store.reviewReturn = null
    await openRun(run.id, { push: true })
  } catch (e) {
    fail(e)
  } finally {
    store.starting = false
  }
}

/** A run started from review or the editor compares against the run reviewed before it. */
async function offerBaseline(runId: string) {
  const b = store.baselineFor
  if (!b || b.runId !== runId || store.run?.id !== runId) return
  store.baselineFor = null
  const from = store.runs.find((r) => r.id === b.baselineId)
  await loadComparison(b.baselineId)
  toast(`Comparing with the run you were reviewing${from ? ` (${fmtRunTime(from.inserted_at)})` : ""}`, {
    action: { label: "Show changes", run: () => (store.view = "diff") },
  })
}

export async function loadComparison(id: string | null) {
  if (!id) return (store.compare = null)
  try {
    store.compare = await api.run(id)
  } catch (e) {
    fail(e)
  }
}

// ---------- component catalog ----------

export const kindOf = (id: string) => store.componentKinds.find((k) => k.id === id)
export const componentById = (id: string) => store.components.find((c) => c.id === id)

/** Designs compile against the catalog, so a part change can change any design; reload both. */
export async function refreshCatalog() {
  const ws = await api.workspace()
  store.spacecraft = ws.spacecraft
  store.components = ws.components
  store.componentKinds = ws.component_kinds
}

export async function createComponent(kind: string) {
  try {
    const label = kindOf(kind)?.label ?? "Component"
    const c = await api.createComponent({ kind, name: `New ${label.toLowerCase()}`, datasheet: {}, sources: [] })
    await refreshCatalog()
    select({ kind: "component", id: c.id })
  } catch (e) {
    fail(e)
  }
}

export async function updateComponent(id: string, patch: Partial<Component>, message?: string) {
  store.saving = true
  try {
    await api.updateComponent(id, patch)
    await refreshCatalog()
    if (message) toast(message)
    return true
  } catch (e) {
    fail(e)
    return false
  } finally {
    store.saving = false
  }
}

export async function duplicateComponent(id: string) {
  try {
    const c = await api.duplicateComponent(id)
    await refreshCatalog()
    select({ kind: "component", id: c.id })
    toast(`Created ${c.name}. It's yours to edit.`)
  } catch (e) {
    fail(e)
  }
}

export async function deleteComponent(id: string) {
  try {
    const name = componentById(id)?.name
    await api.deleteComponent(id)
    await refreshCatalog()
    store.sel = { kind: "none" }
    toast(`Deleted ${name}.`)
  } catch (e) {
    fail(e)
  }
}

/** Applies an edit to a design's parts list and saves it straight away. */
export async function editAssembly(designId: string, edit: (a: Assembly) => void) {
  const craft = store.spacecraft.find((s) => s.id === designId)
  if (!craft?.assembly) return
  const next: Assembly = JSON.parse(JSON.stringify(craft.assembly))
  edit(next)
  try {
    const saved = await api.saveAssembly(designId, next)
    store.spacecraft = store.spacecraft.map((s) => (s.id === designId ? saved : s))
    return true
  } catch (e) {
    fail(e)
    return false
  }
}

/** Adds a part to a design and selects the new line. */
/** Adds a part; `placement` comes from its preview, so the result matches what was shown. */
export async function addPartToDesign(designId: string, componentId: string, placement?: Record<string, number[]> | null) {
  const c = componentById(componentId)
  const kind = c && kindOf(c.kind)
  const id = `p${Date.now().toString(36)}`
  const place = placement !== undefined ? placement : kind?.default_placement
  const ok = await editAssembly(designId, (a) => {
    a.parts.push({ id, component_id: componentId, quantity: 1, placement: place ? JSON.parse(JSON.stringify(place)) : null })
  })
  if (ok) {
    store.designLine = id
    toast(`Added ${c?.name} to ${store.spacecraft.find((s) => s.id === designId)?.name}`)
  }
  return ok
}

export async function removeDesignLine(designId: string, lineId: string) {
  const ok = await editAssembly(designId, (a) => {
    a.parts = a.parts.filter((x) => x.id !== lineId)
  })
  if (ok && store.designLine === lineId) store.designLine = null
  return ok
}

/** Opens the part panel in the Spacecraft workspace, optionally with a candidate already chosen. */
export function openPartChange(change: Omit<PartChange, "chosen"> & { chosen?: string | null }) {
  store.designId = change.designId
  store.partPreview = null
  store.partChange = { chosen: null, ...change }
  setWorkspace("spacecraft")
}
export const closePartChange = () => ((store.partChange = null), (store.partPreview = null))

export async function buildFromParts(designId: string) {
  try {
    await api.buildFromParts(designId)
    await refreshCatalog()
    toast("This design is now built from parts. Its mirror became a team part you can edit.")
  } catch (e) {
    fail(e)
  }
}

// ---------- layout ----------

export function setPanel(which: "left" | "right" | "bottom", on = !store.panels[which]) {
  store.panels[which] = on
  if (narrow.matches && on && which !== "bottom") store.panels[which === "left" ? "right" : "left"] = false
}

export function setTheme(theme?: "light" | "dark") {
  const darkNow = getComputedStyle(document.documentElement).colorScheme.includes("dark")
  store.theme = theme ?? (darkNow ? "light" : "dark")
}
