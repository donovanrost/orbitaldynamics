const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert/strict");
const Ajv = require("ajv/dist/2020");
const root = path.resolve(__dirname, "../../packages/orbital_fixtures");
const read = file => JSON.parse(fs.readFileSync(path.join(root, file)));
const index = read("schemas/manifest.json").schemas;
const { cases, negatives, vectors } = JSON.parse(fs.readFileSync(0, "utf8"));
const ajv = new Ajv({ allErrors: true, strict: false, validateFormats: false, inlineRefs: false });

for (const entry of Object.values(index)) ajv.addSchema(read("schemas/" + entry.file));
const validators = new Map();
for (const [name, entry] of Object.entries(index)) {
  const validate = ajv.getSchema(entry.$id);
  assert.ok(validate, name);
  validators.set(name, validate);
}

for (const { pattern, valid, invalid } of vectors) {
  const regex = new RegExp(pattern, "u");
  const validate = ajv.compile({ type: "string", pattern });
  for (const value of [...valid, ...invalid]) {
    assert.equal(regex.test(value), valid.includes(value), pattern);
    assert.equal(validate(value), valid.includes(value), pattern);
  }
}

function instance([file, ...keys]) {
  return keys.reduce((obj, key) => obj[key], read(file));
}

for (const [name, location] of cases) {
  const validate = validators.get(name);
  assert.ok(validate(instance(location)), name + " " + ajv.errorsText(validate.errors));
}

const examples = new Map(cases);
for (const { fixture, path, value, keyword, remove, at = path } of negatives) {
  const obj = instance(examples.get(fixture));
  const parent = path.slice(0, -1).reduce((obj, key) => obj[key], obj);
  if (remove) delete parent[path.at(-1)];
  else parent[path.at(-1)] = value;
  const validate = validators.get(fixture);
  assert.equal(validate(obj), false, fixture);
  assert.ok(validate.errors.some(e => e.keyword === keyword && e.instancePath === at.map(k => "/" + k).join("")), fixture);
}
