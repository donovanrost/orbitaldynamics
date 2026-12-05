"""Delete private encode_value / numeric_or_nil / maybe_put copies in candidate_refresh in favour of Artifact.Encoding."""
import re
def drop_defp(s,name):
    # remove all consecutive `defp name(` clauses (one-liners or do/end blocks), with trailing blank line
    out=[];lines=s.split("\n");i=0
    while i<len(lines):
        l=lines[i]
        if re.match(r"  defp "+re.escape(name)+r"\(",l):
            # consume clause
            if l.rstrip().endswith(" do") or re.search(r"\bdo$",l.rstrip()):
                while lines[i]!="  end": i+=1
                i+=1
            else:
                # one-liner possibly continued with `do:` next line
                while not re.search(r"(do: .*|\bend)$",lines[i]) or lines[i].rstrip().endswith(","): i+=1
                i+=1
            while i<len(lines) and lines[i]=="" and (i+1<len(lines) and (re.match(r"  defp "+re.escape(name)+r"\(",lines[i+1]) or lines[i+1]=="" or lines[i+1]=="end")): i+=1
            continue
        out.append(l); i+=1
    return "\n".join(out)
def ensure_alias(s):
    if re.search(r"alias Orbital\.Artifact\.Encoding\b",s): return s
    m=re.search(r"(defmodule [^\n]+ do\n(?:  @moduledoc (?:false|\"\"\".*?\"\"\")\n)?)",s,re.S)
    return s[:m.end()]+"\n  alias Orbital.Artifact.Encoding\n"+s[m.end():]
for f,names in {"downlink_station_context.ex":["numeric_or_nil","encode_value"],"observation_candidate.ex":["encode_value"],"refreshed_windows.ex":["encode_value"],
                "station_calendar_report_station_feedback.ex":["maybe_put","stable_id_or_nil","compact_map","numeric_or_nil"]}.items():
    s=open(f).read()
    for n in names: s=drop_defp(s,n)
    for n in names:
        tgt={"maybe_put":"maybe_put"}.get(n,n)
        s=re.sub(r"(?<![\w.])"+n+r"\(","Encoding."+tgt+"(",s)
        s=re.sub(r"&"+n+r"/","&Encoding."+tgt+"/",s)
    s=ensure_alias(s)
    open(f,"w").write(s)
# second pass (run by hand): downlink_candidate.ex and candidate_activities.ex got the same encode_value treatment.
