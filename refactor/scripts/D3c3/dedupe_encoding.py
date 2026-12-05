"""D3c3: delete the private encode/compact/maybe_put/numeric/stable_id copies of the operator review,
operational readiness and cadence import modules in favour of Orbital.Artifact.Encoding / RowSupport."""
import re, glob
LIB = "packages/orbital_dynamics/lib/orbital_dynamics/"
SIF = re.compile(r"  defp stable_id_fragment\(nil\).*?  defp stable_id_fragment\(value\), do: encode_value\(value\)\n\n?", re.S)
CM = re.compile(r"  defp compact_map\((\w+)\) do\n    \1\n    \|> Enum\.reject\(fn \{_key, value\} -> is_nil\(value\) end\)\n    \|> Map\.new\(\)\n  end\n\n?")
MP = re.compile(r"  defp maybe_put\(map, _key, nil\), do: map\n  defp maybe_put\(map, key, value\), do: Map\.put\(map, key, value\)\n\n?")
NUM = re.compile(r"  defp numeric_or_nil\(value\) when is_integer\(value\) or is_float\(value\), do: value \* 1\.0\n\n  defp numeric_or_nil\(value\) when is_binary\(value\) do\n    case Float\.parse\(String\.trim\(value\)\) do\n      \{number, \"\"\} -> number\n      _other -> nil\n    end\n  end\n\n  defp numeric_or_nil\(_value\), do: nil\n\n?")
ENC = re.compile(r"  defp encode_value\(nil\), do: nil\n(?:  defp encode_value\(.*\n)+\n?")

def add_alias(s):
    if "alias Orbital.Artifact.Encoding\n" in s: return s
    return s.replace("  @moduledoc false\n\n", "  @moduledoc false\n\n  alias Orbital.Artifact.Encoding\n", 1) if "  @moduledoc false\n\n" in s else s

for f in glob.glob(LIB + "operator_review/*.ex") + glob.glob(LIB + "operational_readiness/*.ex"):
    if f.endswith(("row_support.ex", "value_encoding.ex")): continue
    s = open(f).read(); o = s
    if f.startswith(LIB + "operator_review") and SIF.search(s):
        s = SIF.sub("", s)
        m = re.search(r"(  import OrbitalDynamics\.OperatorReview\.RowSupport,\s*only: \[)", s)
        if m: s = s[:m.end()] + "stable_id_fragment: 1, " + s[m.end():]
    for rx, fn, repl in ((CM, "compact_map", "Encoding.compact_map"), (MP, "maybe_put", "Encoding.maybe_put"), (NUM, "numeric_or_nil", "Encoding.numeric_or_nil")):
        if rx.search(s):
            s = rx.sub("", s)
            s = re.sub(r"(?<![\w.:])%s\(" % fn, repl + "(", s)
            s = re.sub(r"&%s/(\d)" % fn, r"&%s/\1" % repl, s)
            s = add_alias(s)
    if s != o: open(f, "w").write(s); print("edited", f.split("/")[-1])
