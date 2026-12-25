export interface Issue { path: string; message: string }
export interface Fact {
  property: string
  type: "quantity" | "text" | "boolean" | "curve"
  unit?: string
  value?: number | string | boolean
  source: { transcription: string; document?: string; [key: string]: unknown }
  [key: string]: unknown
}
export interface PartRecord {
  kind: string
  record_revision?: string
  part: { name?: string; manufacturer: string; part_number: string }
  documents: Record<string, Record<string, string>>
  facts: Record<string, Fact>
  curation: Record<string, string>
  notes?: string
}
export interface Choice { fact: string; statistic: string; unit: string }
export type Selections = Record<string, Record<string, Choice>>
export interface Variant {
  model: { id: string; variant: string }
  candidates: Record<string, Choice[]>
  binding_parameters: Record<string, { description: string; required: boolean; unit: string }>
  status: string
  missing: string[]
  not_represented: { id: string; description: string }[]
}
export interface Options { options: Variant[]; selections: Selections }
export interface RecordPayload { record: PartRecord; selections?: Selections }
export interface Detail extends Options {
  id: string
  name: string
  origin: string
  record: PartRecord
  history: string[]
  fidelity: { bindings: { model: Variant["model"]; facts: Record<string, { usage: string }> }[] }
}

export const pretty = (v: unknown) => JSON.stringify(v, null, 2)
export function blankRecord(kind: string): PartRecord {
  return {
    kind, part: { name: "", manufacturer: "", part_number: "" }, facts: {}, documents: {},
    curation: { transcribed_by: "Workbench team", transcribed_on: new Date().toISOString().slice(0, 10) },
  }
}
export function draftFor(record: PartRecord) {
  return {
    record: JSON.parse(pretty(record)) as PartRecord,
    facts: Object.fromEntries(Object.entries(record.facts).map(([id, f]) => [id, pretty(f)])) as Record<string, string>,
    documents: pretty(record.documents), curation: pretty(record.curation),
  }
}
export type Draft = ReturnType<typeof draftFor>
export function payload(d: Draft, selections?: Selections): RecordPayload {
  function parse(text: string, field: string) {
    try { return JSON.parse(text) } catch { throw new Error("Invalid JSON in " + field) }
  }
  const record = { ...d.record, documents: parse(d.documents, "documents"), curation: parse(d.curation, "curation"),
    facts: Object.fromEntries(Object.entries(d.facts).map(([id, text]) => [id, parse(text, "fact " + id)])) }
  if (!record.notes?.trim()) delete record.notes
  if (!record.part.name?.trim()) delete record.part.name
  return { record, selections }
}
export function fieldIssues(issues: Issue[], field: string) {
  return issues.filter(i => i.path === "$." + field || i.path.startsWith("$." + field + "."))
}
