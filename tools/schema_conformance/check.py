"""Validate the published distribution without any network resolution."""

import hashlib
import json
import subprocess
from pathlib import Path

import re2
from jsonschema import Draft202012Validator, ValidationError, validators
from referencing import Registry, Resource

HERE = Path(__file__).resolve().parent
FIXTURES = HERE.parents[1] / "packages/orbital_fixtures"
SCHEMAS = FIXTURES / "schemas"


def read(path):
    return json.loads(path.read_bytes())


def pattern(validator, regex, value, schema):
    if isinstance(value, str) and not re2.search(regex, value):
        yield ValidationError(f"{value!r} does not match {regex!r}")


Strict = validators.extend(Draft202012Validator, {"pattern": pattern})


def walk(value):
    if isinstance(value, dict):
        yield value
        for child in value.values():
            yield from walk(child)
    elif isinstance(value, list):
        for child in value:
            yield from walk(child)


def examples():
    for path in sorted((FIXTURES.parent / "orbital_evidence/priv/reference_fixtures").glob("*.json")):
        for fixture in read(path).values():
            inputs = fixture["inputs"]
            if not fixture["model_id"].startswith("artifact.") or "artifact_path" not in inputs:
                continue
            name = inputs["contract"]
            source = inputs["artifact_path"]
            keys = [inputs["artifact_key"]] if "artifact_key" in inputs else []
            yield name, [source, *keys]
    yield from read(HERE / "examples.json").items()


def instance(location):
    value = read(FIXTURES / location[0])
    for key in location[1:]:
        value = value[key]
    return value


def main():
    index = read(SCHEMAS / "manifest.json")["schemas"]
    assert sum(path.stat().st_size for path in SCHEMAS.glob("*.json")) <= 8_000_000
    docs = {}
    patterns = set()
    for name, entry in index.items():
        data = (SCHEMAS / entry["file"]).read_bytes()
        assert hashlib.sha256(data).hexdigest() == entry["sha256"], name
        doc = docs[name] = json.loads(data)
        assert doc["$id"] == entry["$id"]
        assert entry["file"] == name + ".schema.json"
        Draft202012Validator.check_schema(doc)
        for node in walk(doc):
            if "$ref" in node:
                ref = node["$ref"]
                assert ref.startswith("#/$defs/") and ref[8:] in doc["$defs"], (name, ref)
            if isinstance(node.get("pattern"), str):
                patterns.add(node["pattern"])
    registry = Registry().with_resources((d["$id"], Resource.from_contents(d)) for d in docs.values())
    assert len(registry) == len(index)
    vectors = read(HERE / "tokens.json")
    assert patterns == {v["pattern"] for v in vectors}, patterns.symmetric_difference(v["pattern"] for v in vectors)
    for vector in vectors:
        regex = vector["pattern"]
        engine = re2.compile(regex)
        for group in ("valid", "invalid"):
            for value in vector[group]:
                valid = group == "valid"
                assert bool(engine.search(value)) == valid, (regex, value)
                stock = Draft202012Validator({"pattern": regex})
                assert stock.is_valid(value) == (valid or (value.endswith("\n") and stock.is_valid(value[:-1]))), (regex, value)

    cases = list(examples())
    covered = dict(cases)
    assert {"scheduler_handoff_manifest.v2", "timeline_feedback_report.v2"} <= covered.keys()
    missing = set(index) - set(covered)
    assert missing == set(read(HERE / "uncovered.json")), sorted(missing)
    for name, location in cases:
        Draft202012Validator(docs[name], registry=registry).validate(instance(location))

    negatives = read(HERE / "negatives.json")
    for case in negatives:
        name = case["fixture"]
        value = instance(covered[name])
        parent = value
        for key in case["path"][:-1]:
            parent = parent[key]
        if case.get("remove"):
            del parent[case["path"][-1]]
        else:
            parent[case["path"][-1]] = case["value"]
        lf = isinstance(case.get("value"), str) and case["value"].endswith("\n")
        validator = Strict if lf else Draft202012Validator
        errors = validator(docs[name], registry=registry).iter_errors(value)
        assert any(e.validator == case["keyword"] and list(e.path) == case.get("at", case["path"]) for e in errors), case

    subprocess.run(["node", str(HERE / "check.cjs")], check=True, text=True,
                   input=json.dumps({"cases": cases, "negatives": negatives, "vectors": vectors}))
    print(f"{len(index)} schemas, {len(covered)} covered by {len(cases)} examples, "
          f"{len(negatives)} mutations, {len(patterns)} patterns")


if __name__ == "__main__":
    main()
