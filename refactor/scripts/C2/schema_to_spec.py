#!/usr/bin/env python3 -I
"""Generate Artifact.Spec modules from an existing exported JSON Schema.

    python3 -I refactor/scripts/C2/schema_to_spec.py \
        --contract contract.json --schema schemas/NAME.schema.json \
        --module OrbitalDynamics.Foo.BarSpec --out lib/orbital_dynamics/foo/bar_spec \
        [--split 150] [--nullable null_audit.tsv]

`--nullable` (BUG-INT-4): the schemas only say a field may be null when the OLD schema did, but
many old validators accepted null for fields whose schema type was plain (`expect_optional_*`
helpers). `refactor/scripts/BF2/null_audit_compare.py` lists such fields as `contract<TAB>$.path`
lines; fields on a listed path get `nullable: true`.

`contract.json` is the legacy registry entry (see dump_contract.exs): it supplies the
required/optional field ORDER, family, version and nested_contracts. The schema supplies
types, enums, bounds and nested object shapes. Output: one `<module>.ex` per generated
module in --out (the root spec plus fragment modules for large or repeated nested objects).

The result reproduces the exported schema by construction (anything it does not understand
is carried verbatim in a field `schema:` option), but it knows nothing about the
VALIDATOR: add `semantic_checks/2`, replace literal `enum([...])` lists by producer
vocabularies, then run the equivalence harness (refactor/SPEC_GUIDE.md).
"""
import argparse, hashlib, json, os, re, sys

STABLE_ID = "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"
ROOT_KNOWN = {"$defs", "$id", "$schema", "additionalProperties", "properties", "required",
              "title", "type", "x-orbital-dynamics"}


def lit(v):
    if v is None: return "nil"
    if v is True: return "true"
    if v is False: return "false"
    if isinstance(v, float):
        r = repr(v)
        m = re.match(r"^(-?\d+)(?:\.(\d+))?e([+-]?)(\d+)$", r)
        if m:
            r = "%s.%se%s%d" % (m.group(1), m.group(2) or "0", "-" if m.group(3) == "-" else "", int(m.group(4)))
        elif "." not in r:
            r += ".0"
        return r
    if isinstance(v, int): return str(v)
    if isinstance(v, str): return json.dumps(v, ensure_ascii=False).replace("#{", "\\#{")
    if isinstance(v, list): return "[" + ", ".join(lit(x) for x in v) + "]"
    if isinstance(v, dict):
        return "%{" + ", ".join("%s => %s" % (lit(k), lit(x)) for k, x in v.items()) + "}"
    raise ValueError(v)


def camel(s):
    return "".join(p[:1].upper() + p[1:] for p in re.split(r"[^A-Za-z0-9]+", s) if p)


class Field:
    def __init__(self, name):
        self.name = name; self.expr = ":json_term"; self.opts = []; self.children = None
        self.item_object = False  # children belong to the items of a list_of / map_of
        self.wrap = None          # "list_of" | "map_of" | None when children present
        self.extra = {}


class ObjectDesc:
    def __init__(self, fields, keywords, closed):
        self.fields = fields; self.keywords = keywords; self.closed = closed


def split_extra(s, known):
    return {k: v for k, v in s.items() if k not in known}


def item_expr(ie, io):
    """Render an item type with constraints, or None if it cannot be expressed."""
    if not io: return ie
    if ie in (":integer", ":number", ":string") and all(k in ("min", "max", "pattern", "const") for k, _ in io):
        return "%s(%s)" % (ie[1:], ", ".join("%s: %s" % kv for kv in io))
    return None


def convert_type(schema, name):
    """Return (expr, opts, children, wrap, extra) for a property schema."""
    if schema is True: schema = {}  # boolean schema: any value
    s = dict(schema)
    if isinstance(s.get("type"), list) and len(s["type"]) == 2 and "null" in s["type"]:
        other = [x for x in s["type"] if x != "null"][0]
        expr, o, ch, w, ex = convert_type(dict(s, type=other), name)
        if expr != ":json_term":
            return expr, o + [("nullable", "true")], ch, w, ex
    opts = []
    desc = s.pop("description", None)
    if desc is not None: opts.append(("description", lit(desc)))
    const = s.pop("const", "__none__")
    t = s.get("type")

    def done(expr, extra=None, children=None, wrap=None):
        return expr, opts, children, wrap, extra or {}

    if "oneOf" in s and len(s) == 1:
        alts = [convert_type(a, name) for a in s["oneOf"]]
        if all(a[2] is None and not a[1] and not a[4] for a in alts):
            return done("one_of([%s])" % ", ".join(a[0] for a in alts))
        return fallback(schema, opts)
    if t == "string":
        known = {"type", "pattern", "enum", "minLength", "maxLength"}
        extra = split_extra(s, known)
        if const != "__none__": opts.append(("const", lit(const)))
        if "enum" in s: return done("enum(%s)" % lit(s["enum"]), extra)
        if s.get("pattern") == STABLE_ID: return done(":stable_id", extra)
        if "pattern" in s: opts.append(("pattern", lit(s["pattern"])))
        if "minLength" in s: opts.append(("min", lit(s["minLength"])))
        if "maxLength" in s: opts.append(("max", lit(s["maxLength"])))
        return done(":string", extra)
    if t in ("integer", "number"):
        extra = split_extra(s, {"type", "minimum", "maximum"})
        if const != "__none__": opts.append(("const", lit(const)))
        if "minimum" in s: opts.append(("min", lit(s["minimum"])))
        if "maximum" in s: opts.append(("max", lit(s["maximum"])))
        return done(":" + t, extra)
    if t == "boolean":
        if const != "__none__": opts.append(("const", lit(const)))
        return done(":boolean", split_extra(s, {"type"}))
    if t == "array":
        extra = split_extra(s, {"type", "items", "minItems", "maxItems"})
        if const != "__none__": opts.append(("const", lit(const)))
        items = s.get("items")
        if items is None and "minItems" not in s and "maxItems" not in s: return done(":list", extra)
        if items == {"type": "number"} and s.get("minItems") == s.get("maxItems") is not None:
            return done("vector(%d)" % s["minItems"], extra)
        if items is None: return fallback(schema, opts)
        ie, io, ic, iw, ix = convert_type(items, name)
        if ix or iw not in (None, "object"): return fallback(schema, opts)
        iexpr = item_expr(ie, io)
        if iexpr is None: return fallback(schema, opts)
        if "minItems" in s: opts.append(("min", lit(s["minItems"])))
        if "maxItems" in s: opts.append(("max", lit(s["maxItems"])))
        if ic is not None: return done("list_of(%s)" % iexpr, extra, ic, "list")
        return done("list_of(%s)" % iexpr, extra)
    if t == "object" or (t is None and "properties" in s):
        if const != "__none__": opts.append(("const", lit(const)))
        ap = s.get("additionalProperties", True)
        if "properties" in s:
            if isinstance(ap, dict): return fallback(schema, opts)
            kws = split_extra(s, {"type", "properties", "required", "additionalProperties"})
            return ":object", opts, (s, kws, ap is False), "object", {}
        if isinstance(ap, dict):
            extra = split_extra(s, {"type", "additionalProperties", "propertyNames"})
            ie, io, ic, iw, ix = convert_type(ap, name)
            if ix or iw not in (None, "object"): return fallback(schema, opts)
            iexpr = item_expr(ie, io)
            if iexpr is None: return fallback(schema, opts)
            pn = s.get("propertyNames")
            if pn is not None:
                if set(pn) != {"enum"}: return fallback(schema, opts)
                opts.append(("keys", lit(pn["enum"])))
            if ic is not None: return done("map_of(%s)" % iexpr, extra, ic, "map")
            return done("map_of(%s)" % iexpr, extra)
        return done(":map", split_extra(s, {"type"}))
    if not s and const == "__none__": return done(":json_term")
    return fallback(schema, opts)


def fallback(schema, opts):
    opts = [o for o in opts if o[0] != "description" and o[0] != "const"]
    return ":json_term", opts, None, None, dict(schema)


NULLABLE = set()   # {(contract, "$.a.b[0].c")}, from --nullable
CONTRACT = [None]


def build_fields(obj, order=None, path="$"):
    props = obj.get("properties", {})
    req = obj.get("required", [])
    names = list(req) + [n for n in (order or sorted(props)) if n not in req]
    names += [n for n in sorted(props) if n not in names]
    fields = []
    for n in names:
        if n not in props: continue
        f = Field(n)
        expr, opts, children, wrap, extra = convert_type(props[n], n)
        f.expr, f.opts, f.wrap, f.extra = expr, list(opts), wrap, extra
        if n in req: f.opts.insert(0, ("required", "true"))
        here = "%s.%s" % (path, n)
        if (CONTRACT[0], here) in NULLABLE and ("nullable", "true") not in f.opts:
            f.opts.append(("nullable", "true"))
        if children is not None:
            obj, kws, closed = children
            sub = here + ("[0]" if wrap == "list" else "")
            f.children = ObjectDesc(build_fields(obj, None, sub), kws, closed)
        fields.append(f)
    return fields


def sig(desc):
    return hashlib.sha1(json.dumps(describe(desc), sort_keys=True).encode()).hexdigest()


def describe(desc):
    return [desc.keywords, desc.closed] + [
        (f.name, f.expr, f.opts, f.extra and json.dumps(f.extra, sort_keys=True),
         describe(f.children) if f.children is not None else None) for f in desc.fields]


class Emitter:
    def __init__(self, root_module, split, catalog):
        self.root = root_module; self.split = split; self.catalog = catalog
        self.modules = {}; self.shared = {}; self.counts = {}; self.used = set()

    def count(self, fields):
        for f in fields:
            if f.children is not None:
                s = sig(f.children)
                self.counts[s] = self.counts.get(s, 0) + 1
                self.count(f.children.fields)

    def size(self, desc):
        return sum(1 + (self.size(f.children) + 1 if f.children is not None else 0) for f in desc.fields)

    def fragment(self, desc, hint):
        s = sig(desc)
        if s in self.shared: return self.shared[s]
        base = self.root + "." + camel(hint)
        name = base; i = 2
        while name in self.used: name = "%s%d" % (base, i); i += 1
        self.used.add(name)
        self.shared[s] = name
        opts = ["fragment: true"]
        if desc.closed: opts.append("closed: true")
        if desc.keywords: opts.append("schema_keywords: %s" % lit_kw(desc.keywords))
        lines = self.render(desc.fields, 1)
        self.modules[name] = (
            "defmodule %s do\n  @moduledoc false\n\n  use Orbital.Artifact.Spec, %s\n\n%s\nend\n"
            % (name, ", ".join(opts), "\n".join(lines)))
        return name

    def render(self, fields, level):
        out = []
        for f in fields: out += self.render_field(f, level)
        return out

    def opts_str(self, f):
        o = list(f.opts)
        if f.extra: o.append(("schema", lit(f.extra)))
        return ", ".join("%s: %s" % kv for kv in o)

    def render_field(self, f, level):
        pad = "  " * level
        name = ":" + f.name if re.match(r"^[a-z_][A-Za-z0-9_]*[?!]?$", f.name) else lit(f.name)
        expr = f.expr
        block = None
        if f.children is not None:
            d = f.children
            s = sig(d)
            if d.keywords or (d.closed and f.wrap != "object") or self.size(d) > self.split or (self.counts.get(s, 0) > 1 and self.size(d) > 6):
                frag = self.fragment(d, f.name)
                expr = expr.replace(":object", "nested(%s)" % frag)
            else:
                block = self.render(d.fields, level + 1)
                if d.closed: f.opts = f.opts + [("closed", "true")]
        o = self.opts_str(f)
        head = "%sfield %s, %s" % (pad, name, expr)
        if o: head += ", " + o
        if block is None: return [head]
        return [head + " do"] + block + ["%send" % pad]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--contract", required=True); ap.add_argument("--schema", required=True)
    ap.add_argument("--module", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--catalog"); ap.add_argument("--split", type=int, default=150)
    ap.add_argument("--nullable")
    a = ap.parse_args()
    contract = json.load(open(a.contract)); schema = json.load(open(a.schema))
    CONTRACT[0] = contract["schema_contract"]
    if a.nullable:
        for line in open(a.nullable):
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 2 and not line.startswith("#"): NULLABLE.add((parts[0], parts[1]))
    order = list(contract["required_fields"]) + list(contract.get("optional_fields", []))
    root_schema = {"properties": schema["properties"], "required": schema.get("required", [])}
    fields = build_fields(root_schema, order)
    # keep registry order exactly
    em = Emitter(a.module, a.split, a.catalog); em.count(fields)
    kws = {k: v for k, v in schema.items() if k not in ROOT_KNOWN}
    name = contract["schema_contract"]
    head = ["contract: %s" % lit(name), "family: %s" % lit(contract["artifact_family"]),
            "version: %s" % lit(contract["schema_version"]),
            "nested_contracts: %s" % lit(contract["nested_contracts"])]
    if schema.get("additionalProperties") is False: head.append("closed: true")
    if kws: head.append("schema_keywords: %s" % lit_kw(kws))
    body = []
    for f in fields:
        if f.name == "schema_contract" and ("const", lit(name)) in f.opts:
            body.append("  schema_contract_field(%s)" % ("" if ("required", "true") in f.opts else "required: false")); continue
        if f.name == "schema_version" and ("const", lit(contract["schema_version"])) in f.opts and ("required", "true") in f.opts and not f.extra:
            body.append("  schema_version_field()"); continue
        if f.name == "artifact_type" and ("const", lit(contract["artifact_family"])) in f.opts and ("required", "true") in f.opts:
            body.append("  artifact_type_field()"); continue
        body += em.render_field(f, 1)
    src = "defmodule %s do\n  @moduledoc false\n\n  use Orbital.Artifact.Spec,\n    %s\n\n%s\nend\n" % (
        a.module, ",\n    ".join(head), "\n".join(body))
    em.modules[a.module] = src
    os.makedirs(a.out, exist_ok=True)
    for mod, text in em.modules.items():
        path = os.path.join(a.out, re.sub(r"(?<!^)(?=[A-Z])", "_", mod.split(".")[-1]).lower() + ".ex")
        open(path, "w").write(text)
        print(path, text.count("\n"), "lines")


def lit_kw(d):
    return "[" + ", ".join("%s: %s" % (json.dumps(k) if not re.match(r"^[a-z_]+$", k) else k, lit(v)) if re.match(r"^[a-z_]+$", k) else "{%s, %s}" % (lit(k), lit(v)) for k, v in d.items()) + "]"


main()
