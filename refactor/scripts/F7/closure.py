import sys,re; sys.path.insert(0,"refactor/scripts/F7")
import graph, assign
fd = {}
for f in assign.files:
    s=set()
    for r in graph.refs(graph.text[f]):
        m=graph.resolve(r)
        if m and graph.mods[m]!=f: s.add(graph.mods[m])
    fd[f]=s
def closure(seeds, stop=()):
    seen=set(); st=list(seeds)
    while st:
        x=st.pop()
        if x in seen: continue
        seen.add(x)
        for g in fd[x]:
            if g not in stop and assign.pkg_of(g) in ("timeline",): st.append(g)
    return seen
if __name__=="__main__":
    P="orbital_dynamics/timeline/"
    seeds=[P+n+".ex" for n in sys.argv[1:]]
    c=closure(seeds)
    for f in sorted(c): print(f, sum(1 for _ in open(assign.LIB+"/"+f)))
    print(len(c))
