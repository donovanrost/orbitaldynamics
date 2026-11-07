// Shapes served by OrbitalWorkbenchWeb.WorkbenchJSON. Times are seconds since J2000.

export type RunStatus = "queued" | "running" | "completed" | "failed"
export type StudyKind = "illumination" | "operations"

export interface RunSummary {
  id: string
  study_id: string
  name: string
  kind: StudyKind
  status: RunStatus
  phase: string
  error: string | null
  elapsed_ms: number | null
  inserted_at: string
}

export interface SpacecraftParams {
  altitude_km: number
  node_hour: number
  dry_mass_kg: number
  energy_wh: number
  mirror_area_m2: number
  mirror_dimension_m: number
  reflectivity: number
  tracking_rate: number
}

export interface Spacecraft {
  id: string
  name: string
  updated_at: string
  params: Partial<SpacecraftParams>
}

export interface StudyParams {
  spacecraft_id: string | null
  fleet_size: number
  duration_s: number
  sample_step_s: number
  latitude_deg: number
  longitude_deg: number
  service_duration_s: number
  minimum_irradiance: number
  target_radius_km: number
}

export interface DesignRef {
  id: string
  name: string
  updated_at: string
}

export interface Study {
  id: string
  name: string
  kind: StudyKind
  editable: boolean
  inserted_at: string
  params: StudyParams | null
  summary: {
    mission_id: string | null
    epoch_s: number | null
    duration_s: number | null
    asset_count: number
    request_count: number
    step_count: number
    spacecraft_design: DesignRef | null
  }
}

export interface Workspace {
  library_version: string
  spacecraft: Spacecraft[]
  studies: Study[]
  runs: RunSummary[]
}

export interface Asset {
  id: string
  altitude_km: number
  dry_mass_kg: number | null
  initial_argument_of_latitude_deg: number | null
  local_time_ascending_node_h: number | null
  mirror_area_m2: number | null
  mirror_max_dimension_m: number | null
  reflectivity: number | null
  max_tracking_rate_deg_s: number | null
  max_mirror_incidence_deg: number | null
  budgets: Record<string, number>
}

export interface Request {
  id: string
  target: string
  lat: number
  lon: number
  start: number
  end: number
  duration: number
  value: number | null
  min_el: number | null
  max_sun_el: number | null
  min_irr: number | null
  radius_km: number | null
}

export interface Outage {
  id: string
  asset: string
  start: number
  end: number
  scope: string[]
}

export interface Step {
  id: string
  kind: string
  as_of: number | null
  outages: Outage[]
}

/** [t, lon, lat, sun_lon, sun_lat] */
export type TrackPoint = [number, number, number, number, number]

export interface Track {
  id: string
  p: TrackPoint[]
}

export interface Activity {
  asset: string
  req: string
  start: number
  end: number
  value: number | null
}

export interface StageRequest {
  id: string
  status: string
  reasons: string[]
  opps: number | null
  duration: number | null
}

export interface Opportunity {
  asset: string
  req: string
  start: number
  end: number
}

/** One check a request model evaluates at every sample. */
export interface CheckSpec {
  id: string
  limit: number | boolean | null
  unit: string | null
  comparison: "min" | "max" | "strict_min" | "strict_max" | null
}

/** A failed check's actual value at a near-miss sample: [index into the analysis's checks, actual]. */
export type NearCheck = [number, number | boolean | null]

/**
 * [t, feasible, nominal irradiance W/m², elevation °, failed-check bitmask over `checks`,
 *  actual values of the failed checks when there were only a few, else null]
 */
export type Sample = [number, 0 | 1, number | null, number | null, number?, (NearCheck[] | null)?]

export interface Analysis {
  asset: string
  req: string
  status: string
  failed: Record<string, number>
  ok: number
  n: number
  checks?: CheckSpec[]
  s: Sample[]
}

export interface Resource {
  asset: string
  reserve: number | null
  p: [number, number][]
}

export interface Stage {
  name: string
  status: string | null
  budgets: Record<string, Record<string, number>>
  limits: string[]
  activities: Activity[]
  requests: StageRequest[]
  opps: Opportunity[]
  analyses: Analysis[]
  resources: Resource[]
}

export interface Operations {
  verification: string | null
  run_status: string | null
  execution: Record<string, number>
  closed: { id: string; status: string; asset: string | null; reported_at: number | null }[]
}

/** Catalog entry for one kind of event in a run; the client renders from this, never by id. */
export interface EventType {
  id: string
  label: string
  description?: string
  shape: "interval" | "instant"
  subject: "asset" | "asset_station" | "asset_target" | "target" | "request" | "mission"
  category: string
  source: "computed" | "declared"
  /** Palette name mapped to a theme token, e.g. "shadow" → --ev-shadow. */
  color: string
  /** Timeline placement hint; see eventDisplay. */
  display?: "condition" | "lane" | "marker"
  limits: string[]
  roles?: { orbit_counter?: string }
  status: string
  count: number
}

/** One event. `end` is null for instants. Times are seconds since J2000. */
export interface OrbitEvent {
  type: string
  asset: string | null
  station: string | null
  target: string | null
  start: number
  end: number | null
  direction: string | null
  uncertainty_s: number | null
  attrs: Record<string, unknown>
}

export interface RunDetail extends RunSummary {
  library_version: string | null
  captured_at: string | null
  epoch_s: number
  duration_s: number
  mission: {
    mission_id?: string
    max_step_s?: number
    max_sample_gap_s?: number
    sample_step_s?: number
    asset_separation_s?: number
  }
  spacecraft_design: DesignRef | null
  assets: Asset[]
  requests: Request[]
  steps: Step[]
  tracks: Track[]
  stages: Stage[]
  operations: Operations | null
  event_types: EventType[]
  events: OrbitEvent[]
}

export type Selection =
  | { kind: "study"; id: string }
  | { kind: "asset"; id: string }
  | { kind: "request"; id: string }
  | { kind: "run"; id: string }
  | { kind: "design"; id: string }
  | { kind: "none" }

export type BottomTab = "timeline" | "requests" | "battery" | "checks" | "events" | "log"
