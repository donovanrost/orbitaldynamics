"""Independent compact JSON profile and artifact identity checks. Run with python3 -I."""
import argparse
import hashlib
import json
import math
import struct
import sys
from decimal import Decimal
from pathlib import Path

HERE = Path(__file__).resolve().parent
PACKAGES = HERE.parents[1]
sys.path.insert(0, str(HERE))
from canonical_term import Atom, Map, encode


def number(x):
    if not math.isfinite(x):
        raise ValueError("non-finite float")
    if x == 0:
        return "-0.0" if math.copysign(1, x) < 0 else "0.0"
    d = Decimal(repr(abs(x))).normalize()
    fixed = format(d, "f")
    if "." not in fixed:
        fixed += ".0"
    digits = "".join(map(str, d.as_tuple().digits))
    sci = digits[0] + "." + (digits[1:] or "0") + "e" + str(d.adjusted())
    return ("-" if x < 0 else "") + (sci if abs(x) >= 2**53 else min((fixed, sci), key=len))


def canonical(x):
    if isinstance(x, dict):
        return "{" + ",".join(canonical(k) + ":" + canonical(x[k]) for k in sorted(x)) + "}"
    if isinstance(x, list):
        return "[" + ",".join(map(canonical, x)) + "]"
    if isinstance(x, float):
        return number(x)
    if isinstance(x, str):
        escapes = dict(zip('\b\t\n\f\r"\\', ['\\b', '\\t', '\\n', '\\f', '\\r', '\\"', '\\\\']))
        return '"' + "".join(escapes.get(c, f"\\u{ord(c):04X}" if ord(c) < 32 else c) for c in x) + '"'
    return json.dumps(x)


def float_vectors():
    # Deterministic bit patterns, independent of the host PRNG and decimal parser.
    bits = [hashlib.sha256(f"orbital.json.v1/{i}".encode()).digest()[:8] for i in range(256)]
    bits.extend([bytes.fromhex(h) for h in ("0000000000000001", "8000000000000002",
                                           "000fffffffffffff", "0010000000000000")])
    for x in [2**53, 1e-16, *(float(f"1e{k}") for k in range(-10, 23))]:
        center = int.from_bytes(struct.pack(">d", x), "big")
        bits.extend((center + offset).to_bytes(8, "big") for offset in (-1, 0, 1))
    pairs = [(b.hex(), struct.unpack(">d", b)[0]) for b in bits]
    pairs = [(h, x) for h, x in pairs if math.isfinite(x)]
    wire = canonical([x for _, x in pairs])
    return dict(binary64=[h for h, _ in pairs], wire=wire,
                sha256=hashlib.sha256(wire.encode()).hexdigest())


def vectors():
    cases = [
        [0.0, -0.0, 1.0, 1, 2**100, 5e-324, 1.7976931348623157e308],
        [9007199254740991.0, 9007199254740992.0, -9007199254740994.0],
        [1e-5, 1e-4, 1e-3, 1e3, 1e4, 123456.0, 1.2345678901234567e19, 1e21],
        {"𐀀": "λ", "\ue000": "a", "a": [True, False, None], "é": "e\u0301"},
        "".join(map(chr, range(32))) + '/"\\\u2028\u2029',
    ]
    return [dict(value=v, wire=canonical(v), sha256=hashlib.sha256(canonical(v).encode()).hexdigest())
            for v in cases] + [float_vectors()]


def term(x, null=None):
    if x is None:
        return null
    if isinstance(x, dict):
        return Map([(k, term(v, null)) for k, v in x.items()])
    if isinstance(x, list):
        return [term(v, null) for v in x]
    if isinstance(x, tuple):
        return tuple(term(v, null) for v in x)
    return x


def digest(x, null=None):
    return hashlib.sha256(b"orbital.term.v1\0" + encode(term(x, null))).hexdigest()


def strip_limits(x):
    if isinstance(x, dict):
        return {k: strip_limits(v) for k, v in x.items()
                if k != "model_limits" or x.get("schema_contract") != "realized_state_snapshot.v3"}
    if isinstance(x, list):
        return list(map(strip_limits, x))
    return x


def identities(x):
    if isinstance(x, list):
        for row in x:
            yield from identities(row)
    if not isinstance(x, dict):
        return
    if "registry" in x and "parameters" in x:
        for key, values in x["parameters"].items():
            identity = x["registry"]["entries"][key]["parameter_content_identity"]
            yield identity, {"algorithm": "orbital.term.v1", "sha256": digest(values)}
    for v in x.values():
        yield from identities(v)
    if x.get("schema_contract") == "authority_context.v2" and "authority_context_id" in x:
        fields = "schema_contract authority_source source_revision effective_from valid_until evaluation_time"
        yield x["authority_context_id"], "authority_context:" + digest(tuple(x[k] for k in fields.split()))
    if "repair_metadata" in x and "realized_state_snapshot" in x:
        meta = x["repair_metadata"]
        data = (x["source_plan_id"], strip_limits(x["realized_state_snapshot"]),
                x["current_epoch_s"], meta["candidate_source"])
        yield meta["repair_id"], digest(data)
    if "identity_matches_content" in x:
        return  # Observation summaries omit fields covered by the full artifact digest.
    for family in ("resource_state_trace", "downlink_link_budget", "local_search_source_evidence_registry"):
        if str(x.get("id", "")).startswith(family + ":"):
            null = None if family == "downlink_link_budget" else Atom("null")
            core = {k: v for k, v in x.items() if k != "id"}
            yield x["id"], family + ":" + digest(core, null)
    if "strategy_metadata" in x and "branches" in x:
        data = [x["source_plan_id"], strip_limits(x["mission_state_snapshot"]), x["strategy_policy"],
                x["approval_policy"], strip_limits(x["branches"])]
        if "recommendation_eligibility" in x:
            data.append(x["recommendation_eligibility"])
        yield x["strategy_metadata"]["strategy_id"], digest(data)


def fixtures():
    return [
        *sorted((PACKAGES / "orbital_fixtures/study_results").glob("leo_constellation_campaign_strategy*.json")),
        PACKAGES / "orbital_fixtures/study_results/leo_constellation_campaign_repair_v2.json",
        PACKAGES / "orbital_fixtures/study_results/campaign_repair_readiness_source_handoff_v2.json",
        PACKAGES / "orbital_campaign/test/fixtures/portable_registry.json",
        PACKAGES / "orbital_governance/test/fixtures/base_artifacts/authority_context.v2.json",
        PACKAGES / "orbital_campaign/test/fixtures/base_artifacts/downlink_link_budget.v1.json",
        PACKAGES / "orbital_resources/test/fixtures/study_results/resource_artifacts.json",
        PACKAGES / "orbital_resources/test/fixtures/study_results/resource_state_traces.json",
        PACKAGES / "orbital_evidence/priv/reference_fixtures/level5_contract_artifacts.json",
    ]


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--generate", action="store_true")
    args = parser.parse_args()
    path = HERE / "canonical_json.json"
    data = json.dumps(vectors(), indent=2) + "\n"
    if args.generate:
        path.write_text(data, encoding="utf-8")
    if path.read_text(encoding="utf-8") != data:
        raise SystemExit("canonical JSON vectors differ")
    for fixture in fixtures():
        checks = list(identities(json.loads(fixture.read_bytes())))
        if not checks or any(actual != expected for actual, expected in checks):
            raise SystemExit(f"{fixture.name}: missing or mismatched identities")
        print(f"{fixture.name}: {len(checks)} identities OK")
