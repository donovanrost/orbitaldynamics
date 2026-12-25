import assert from "node:assert/strict"
import { after, test } from "node:test"
import { createServer } from "vite"
import { createSSRApp } from "vue"
import { renderToString } from "vue/server-renderer"

const server = await createServer({ server: { middlewareMode: true, hmr: false }, appType: "custom", optimizeDeps: { noDiscovery: true } })
after(() => server.close())
const { draftFor, payload, fieldIssues } = await server.ssrLoadModule("/src/records.ts")
const { default: RecordView } = await server.ssrLoadModule("/src/components/inspect/RecordView.vue")
const record = {
  kind: "battery", record_revision: "2", part: { manufacturer: "Team", part_number: "B" },
  curation: { transcribed_by: "Lab", transcribed_on: "2026-01-01" },
  documents: { lab: { title: "Capacity test", revision: "A", origin: "internal" } },
  facts: { energy: { type: "quantity", property: "energy", unit: "Wh", typ: 48, conditions: { temperature: { value: 292, unit: "K" } },
    source: { transcription: "transcribed", document: "lab", locator: { page: "12", row: "B4" } } } },
}
const selections = { ideal_energy_balance_v1: { capacity_wh: { fact: "energy", statistic: "typ", unit: "Wh" } } }
const issues = [{ path: "$.facts.energy.unit", message: "Expected Wh" }]

test("rendered inspector locates selected measurements, conditions, model omissions and validation errors", async () => {
  const detail = { record, history: ["2", "1"], selections, fidelity: { bindings: [] }, options: [
    { model: { id: "battery", variant: "ideal_energy_balance_v1" }, status: "bound", missing: [], not_represented: [{ id: "aging", description: "No aging model" }] }
  ] }
  const html = await renderToString(createSSRApp(RecordView, { detail, issues }))
  for (const text of ["Capacity test", "12", "B4", "temperature", "292", "ideal_energy_balance_v1", "capacity_wh", "typ", "No aging model", "Expected Wh"]) assert.ok(html.includes(text), text)
})

test("draft edits preserve citations and selections, reject malformed facts and locate errors by field", () => {
  const d = draftFor(record)
  d.record.part.name = "Revised battery"
  const saved = payload(d, selections)
  assert.deepEqual(saved.record.facts, record.facts)
  assert.deepEqual(saved.selections, selections)
  assert.equal(record.part.name, undefined)
  assert.deepEqual(fieldIssues(issues, "facts.energy"), issues)
  assert.deepEqual(fieldIssues(issues, "facts.en"), [])
  d.facts.energy = "{"
  assert.throws(() => payload(d), /fact energy/)
})
