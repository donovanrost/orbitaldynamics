import type { RunDetail, RunSummary, Spacecraft, SpacecraftParams, Study, StudyParams, Workspace } from "./types"

export class ApiError extends Error {}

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
  const data = await res.json().catch(() => ({}))
  if (!res.ok) throw new ApiError(data.error ?? `Request failed (${res.status})`)
  return data as T
}

type Form<T> = { [K in keyof T]?: string | number | null } & { name?: string }

export const api = {
  workspace: () => call<Workspace>("GET", "/api/workspace"),
  run: (id: string) => call<RunDetail>("GET", `/api/runs/${id}`),
  startRun: (studyId: string) => call<RunSummary>("POST", `/api/studies/${studyId}/runs`),
  createStudy: (study: Form<StudyParams>) => call<Study>("POST", "/api/studies", { study }),
  updateStudy: (id: string, study: Form<StudyParams>) => call<Study>("PUT", `/api/studies/${id}`, { study }),
  createSpacecraft: (spacecraft: Form<SpacecraftParams>) =>
    call<Spacecraft>("POST", "/api/spacecraft", { spacecraft }),
  updateSpacecraft: (id: string, spacecraft: Form<SpacecraftParams>) =>
    call<Spacecraft>("PUT", `/api/spacecraft/${id}`, { spacecraft }),
}
