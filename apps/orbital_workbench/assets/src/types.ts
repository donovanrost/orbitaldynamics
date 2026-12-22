// Shapes served by OrbitalWorkbenchWeb.WorkbenchJSON. Times are seconds since J2000.

export type RunStatus = "queued" | "running" | "completed" | "failed"
export type StudyKind = "illumination" | "operations" | "mission"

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

/** A run in a study's history: when, the outcome, its captured inputs in brief. */
export interface RunHistoryEntry extends RunSummary {
  library_version: string | null
  captured_at: string | null
  stage_count: number
  /** Services in the first plan; null until the run completes. */
  initial_scheduled: number | null
  /** Operations runs: services the simulated execution completed. */
  completed_services: number | null
  inputs: { asset_count: number; request_count: number; duration_s: number | null; step_count: number; spacecraft_design: string | null }
  /** Input sections that differ from the previous run; null for the study's first run. */
  changed: string[] | null
}

export interface SpacecraftParams {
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
  /** Present when the design is built from catalog parts. */
  assembly: Assembly | null
  compiled: Compiled | null
  agility?: { max_accel_deg_s2: number; max_rate_deg_s: number; settling_s: number } | null
}

// ---------- component catalog ----------

export interface FieldSpec {
  id: string
  label: string
  unit: string
  min: number
  max: number
  /** False when the datasheet value is recorded but the current model ignores it. */
  used: boolean
  help: string | null
}

export interface ComponentKind {
  id: string
  label: string
  group: string
  fields: FieldSpec[]
  model: { library_model: string; record: string | null; summary: string; ignores: string }
  default_placement: Record<string, number[]> | null
}

export interface DatasheetValue {
  value: number | null
  source?: { document?: string; page?: string | number | null } | null
  verified?: boolean
}

export interface SourceDoc {
  id: string
  title: string
  revision?: string | null
  url?: string | null
}

export interface Component {
  id: string
  kind: string
  name: string
  manufacturer: string | null
  part_number: string | null
  revision: string | null
  origin: "built_in" | "team"
  datasheet: Record<string, DatasheetValue>
  sources: SourceDoc[]
  notes: string | null
  used_by: { id: string; name: string }[]
  updated_at: string
}

export interface AssemblyPart {
  id: string
  component_id: string
  quantity: number
  placement: Record<string, number[]> | null
}

export interface Assembly {
  bus: {
    structure_mass_kg: number
    principal_moments_kg_m2: number[]
    thermal: Record<string, number>
    settling_s?: number | null
    payload_axis?: number[] | null
    /** False when an uplink pass stops the spacecraft serving; absent means it can serve. */
    serve_during_uplink?: boolean | null
  }
  parts: AssemblyPart[]
  targets?: { mass_kg?: number | null }
}

/** What a design's budgets would become with a candidate part swapped in or added. */
export interface PartPreview {
  /** Absent for a removal preview. */
  component_id?: string
  budgets: Compiled["budgets"]
  new_issues: Compiled["issues"]
  /** Whether detailed planning could fly the design as it would be. */
  detailed_planning?: { ready: boolean }
  /** For an addition: where the part would go. */
  placement?: Record<string, number[]> | null
}

/** A part change being considered in the Spacecraft workspace, before it's applied. */
export interface PartChange {
  designId: string
  mode: "add" | "swap" | "remove"
  /** The line swapped or removed. */
  lineId: string | null
  /** The part kind listed when adding. */
  kind: string
  /** The candidate being previewed. */
  chosen: string | null
}

export type WorkspaceId = "missions" | "spacecraft" | "catalog"

export interface Compiled {
  budgets: {
    mass_kg: number
    mass_by_kind: Record<string, number>
    battery_capacity_wh: number
    battery_usable_wh: number
    solar_peak_w: number
    steady_load_w: number
    wheel_count: number
    wheel_momentum_nms: (number | null)[]
    targets: { mass_kg?: number | null }
  }
  payloads: Record<string, Record<string, number>>
  resource_models: { id: string; model: string; configuration: Record<string, unknown> }[]
  issues: { severity: "error" | "warning" | "info"; message: string }[]
}

export interface StudyParams {
  altitude_km: number
  node_hour: number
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

// ---------- mission documents (OrbitalWorkbench.Missions) ----------

export type Fidelity = "geometric" | "detailed"

export interface FleetGroup {
  operating_conditions?: Record<string, number | number[] | null>
  id: string
  design_id: string
  count: number
  altitude_km: number
  ltan_h: number
  phase_deg: number
  /** Phase step between spacecraft in the group; null spaces them 2° apart, or evenly when that won't fit. */
  spacing_deg?: number | null
}

export interface MissionTarget {
  id: string
  name: string
  latitude_deg: number
  longitude_deg: number
  altitude_km: number
  minimum_elevation_deg: number
}

/** A ground station; contact windows with every spacecraft are found each run. */
export interface MissionStation {
  id: string
  name: string
  latitude_deg: number
  longitude_deg: number
  altitude_km: number
  minimum_elevation_deg: number
  /** The catalog site this station was chosen from, if any. */
  site_id?: string | null
  /** False for a receive-only station: it counts for coverage but can't carry commands. Null or absent: unknown, treated as able. */
  uplink?: boolean | null
  /** In a run's captured inputs: how planning treated the uplink. */
  uplink_basis?: "can_uplink" | "receive_only" | "assumed_can_uplink"
}

/** A known commercial ground station site, from the workbench's catalog. */
export interface GroundSite {
  id: string
  provider: string
  name: string
  country: string | null
  latitude_deg: number
  longitude_deg: number
  altitude_m: number | null
  /** "site": the antenna farm itself; "city": only the nearby town is published. */
  precision: "site" | "city"
  bands: { band: string; uplink: boolean | null; downlink: boolean | null }[]
  status: string | null
  sources: string[]
  notes: string | null
}

export interface MissionRequest {
  id: string
  model: string
  activity_type?: string
  target: string
  starts_at_s: number
  ends_at_s: number
  duration_s: number
  value: number
  parameters: Record<string, number | string | boolean | null | {
    region: { kind: "disk"; radius_km: number }
    target: { statistic: "region_mean"; value: number; unit: "W/m2" }
  }> | null
  resource_costs: Record<string, number>
  /** Absent means true: the service waits for an uplink when the mission's commanding is on. */
  needs_uplink?: boolean
  /** When the order exists (epoch seconds); null or absent means before the horizon starts. */
  booked_at_s?: number | null
}

/** How commands reach spacecraft. Only direct ground-station uplinks exist so far. */
export interface Commanding {
  routing: "direct"
  lead_time_s: number
  minimum_contact_s: number
}

export interface MissionDocument {
  format: "workbench_mission.v1"
  mission_id: string
  epoch_s: number
  duration_s: number
  sample_step_s: number
  asset_separation_s?: number
  fidelity: Fidelity
  fleet: FleetGroup[]
  targets: MissionTarget[]
  requests: MissionRequest[]
  exclusion_regions: unknown[]
  stations?: MissionStation[]
  /** Null or absent: services don't wait for an uplink. */
  commanding?: Commanding | null
}

export interface Study {
  id: string
  name: string
  kind: StudyKind
  editable: boolean
  /** Present for mission studies; the authored source the run compiles from. */
  document: MissionDocument | null
  inserted_at: string
  updated_at: string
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
  component_kinds: ComponentKind[]
  components: Component[]
  ground_sites?: GroundSite[]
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
  /** The uplink gate's verdict for this spacecraft, when the run planned uplinks. */
  cmd?: { reason: "eligible_declared_contact" | "no_eligible_command_contact"; ready_at_s: number | null; eligible_count: number } | null
}

/** A ground station pass the run allocated (or not) for carrying commands. */
export interface UplinkPass {
  id: string
  asset: string
  station: string
  start: number
  end: number
  status: "allocated" | "deferred" | "blocked"
  /** For a deferred pass, the allocated pass it overlapped at the same station or spacecraft. */
  conflict: string | null
}

export interface UplinkRequirement {
  request_id: string
  booked_at_s: number | null
  deadline_s: number
  lead_time_s: number
  minimum_contact_s: number
}

export interface RunCommanding {
  settings: Commanding
  blocking_asset_ids: string[]
  passes: UplinkPass[]
  requirements: UplinkRequirement[]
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
  /** The mission document the run compiled from (missions only). */
  document?: MissionDocument | null
  /** Ground stations the run captured (missions only). */
  stations?: MissionStation[]
  assets: Asset[]
  requests: Request[]
  steps: Step[]
  tracks: Track[]
  stages: Stage[]
  operations: Operations | null
  event_types: EventType[]
  events: OrbitEvent[]
  /** Uplink planning, when the mission's services waited for commands. */
  commanding?: RunCommanding | null
}

export type Selection =
  | { kind: "study"; id: string }
  | { kind: "asset"; id: string }
  | { kind: "request"; id: string }
  | { kind: "fleet"; id: string }
  | { kind: "target"; id: string }
  | { kind: "station"; id: string }
  | { kind: "generate" }
  | { kind: "pick-stations" }
  | { kind: "run"; id: string }
  | { kind: "design"; id: string }
  | { kind: "component"; id: string }
  | { kind: "none" }

export type BottomTab = "timeline" | "requests" | "battery" | "checks" | "events" | "log"
/** Requests-table filter: scheduled includes requests already executed in an earlier stage. */
export type RequestFilter = "all" | "scheduled" | "unscheduled"
