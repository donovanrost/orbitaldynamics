import type { Detail, Issue, Options, PartRecord, RecordPayload } from "./records"
import type { Assembly, MissionDocument, PartPreview, RunDetail, RunHistoryEntry, RunSummary, Spacecraft, SpacecraftParams, Study, StudyParams, Workspace } from "./types"

export class ApiError extends Error {
  constructor(message: string, public issues: Issue[] = []) { super(message) }
}

async function call<T>(method: string, path: string, body?: unknown): Promise<T> {
  let res: Response
  try {
    res = await fetch(path, {
      method,
      headers: { accept: "application/json", ...(body ? { "content-type": "application/json" } : {}) },
      body: body ? JSON.stringify(body) : undefined,
    })
  } catch {
    throw new ApiError("Can't reach the workbench server. Check that `mix phx.server` is running.")
  }
  const data = res.status === 204 ? {} : await res.json().catch(() => ({}))
  if (!res.ok) throw new ApiError(data.error ?? `Request failed (${res.status})`, data.issues)
  return data as T
}

type Form<T> = { [K in keyof T]?: string | number | null } & { name?: string }

export const api = {
  workspace: () => call<Workspace>("GET", "/api/workspace"),
  run: (id: string) => call<RunDetail>("GET", `/api/runs/${id}`),
  runHistory: (studyId: string) => call<RunHistoryEntry[]>("GET", `/api/studies/${studyId}/runs`),
  startRun: (studyId: string) => call<RunSummary>("POST", `/api/studies/${studyId}/runs`),
  createStudy: (study: Form<StudyParams>) => call<Study>("POST", "/api/studies", { study }),
  updateStudy: (id: string, study: Form<StudyParams>) => call<Study>("PUT", `/api/studies/${id}`, { study }),
  createMission: (mission: { design_id: string; name?: string }) => call<Study>("POST", "/api/missions", { mission }),
  updateMission: (id: string, document: MissionDocument, name?: string) =>
    call<Study>("PUT", `/api/missions/${id}/document`, { document, name }),
  convertStudy: (id: string, designId: string) => call<Study>("POST", `/api/studies/${id}/convert`, { design_id: designId }),
  createSpacecraft: (spacecraft: Form<SpacecraftParams>) =>
    call<Spacecraft>("POST", "/api/spacecraft", { spacecraft }),
  updateSpacecraft: (id: string, spacecraft: Form<SpacecraftParams>) =>
    call<Spacecraft>("PUT", `/api/spacecraft/${id}`, { spacecraft }),
  duplicateSpacecraft: (id: string) => call<Spacecraft>("POST", `/api/spacecraft/${id}/duplicate`),
  saveAssembly: (id: string, assembly: Assembly) => call<Spacecraft>("PUT", `/api/spacecraft/${id}/assembly`, { assembly }),
  previewParts: (id: string, lineId: string | null, componentIds: string[]) =>
    call<PartPreview[]>("POST", `/api/spacecraft/${id}/preview_parts`, { line_id: lineId, component_ids: componentIds }),
  previewRemoval: (id: string, lineId: string) => call<PartPreview>("POST", `/api/spacecraft/${id}/preview_parts`, { remove_line_id: lineId }),
  buildFromParts: (id: string) => call<Spacecraft>("POST", `/api/spacecraft/${id}/build_from_parts`),
  component: (id: string) => call<Detail>("GET", `/api/components/${id}`),
  options: (record: PartRecord) => call<Options>("POST", "/api/components/options", { record }),
  allocateMass: (id: string, component_id: string, kg: number) => call<Spacecraft>("POST", `/api/spacecraft/${id}/allocate_mass`, { component_id, kg }),
  createComponent: (component: RecordPayload) => call<Detail>("POST", "/api/components", { component }),
  updateComponent: (id: string, component: RecordPayload) => call<Detail>("PUT", `/api/components/${id}`, { component }),
  duplicateComponent: (id: string) => call<Detail>("POST", `/api/components/${id}/duplicate`),
  deleteComponent: (id: string) => call<Record<string, never>>("DELETE", `/api/components/${id}`),
}
