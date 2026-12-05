"""D2e: the planner modules each carried a copy of the availability token lists and a
`*normalization_callbacks` keyword list threaded into OperationalFeedbackNormalization.
Drop both: the shared Normalization declares the tokens and calls its helpers directly."""
import re, subprocess
root = "packages/orbital_dynamics/lib"
files = subprocess.check_output(["grep", "-rlE", "resource_availability_true_tokens", root], text=True).split()
for p in files:
    if "/contracts/" in p or p.endswith("candidate_refresh/capabilities.ex"):
        continue
    s = open(p).read()
    o = s
    s = re.sub(r"^  @resource_availability_(true|false)_tokens .*\n", "", s, flags=re.M)
    cb = r"[a-z_]*normalization_callbacks"
    # Normalization.fun(arg, callbacks()) -> Normalization.fun(arg)
    s = re.sub(r"Normalization\.(\w+)\(\s*([^,()]+?),\s*" + cb + r"\(\)\s*\)", r"Normalization.\1(\2)", s)
    # |> Normalization.fun(callbacks()) -> |> Normalization.fun()
    s = re.sub(r"Normalization\.(\w+)\(\s*" + cb + r"\(\)\s*\)", r"Normalization.\1()", s)
    # drop the keyword-list defp
    s = re.sub(r"\n  defp " + cb + r",\n    do: \[.*?\n    \]\n", "\n", s, flags=re.S)
    if s != o:
        open(p, "w").write(s)
        print("edited", p)
