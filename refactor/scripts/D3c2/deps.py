import re,sys,collections
sys.path.insert(0,"refactor/scripts/D3c2")
from parse import parse,text
gs=parse()
RANGES=[(0,771,'Spec'),(772,846,'Api'),(847,1843,'TxAccum'),(1844,3390,'TxRecord'),(3391,3543,'Segments'),(3544,3917,'TxScan'),(3918,4409,'Summary'),(4410,5580,'CovState'),(5581,6130,'Embedded'),(6131,6899,'Preflight'),(6900,99999,'Helpers')]
def mod_of(line):
    for a,b,m in RANGES:
        if a<=line<=b: return m
owner={}
for g in gs:
    if g['kind']!='attr': 
        owner.setdefault(g['name'],mod_of(g['start']))
names=set(owner)
edges=collections.Counter()
for g in gs:
    if g['kind']=='attr': continue
    t=text(g); m=owner[g['name']]
    for n in set(re.findall(r'(?<![\w.:@])(\w+[?!]?)\(|&(\w+[?!]?)/',t)  and [a or b for a,b in re.findall(r'(?<![\w.:@])(\w+[?!]?)\(|&(\w+[?!]?)/',t)]):
        if n in owner and owner[n]!=m: edges[(m,owner[n])]+=1
for k,v in sorted(edges.items()): print(k,v)
sizes=collections.Counter()
for g in gs:
    if g['kind']!='attr': sizes[owner[g['name']]]+=text(g).count("\n")+1
print(sizes)
if len(sys.argv)>1:
    src,dst=sys.argv[1],sys.argv[2]
    c=collections.Counter()
    for g in gs:
        if g['kind']=='attr' or owner[g['name']]!=src: continue
        t=text(g)
        for a,b in re.findall(r'(?<![\w.:@])(\w+[?!]?)\(|&(\w+[?!]?)/',t):
            n=a or b
            if n in owner and owner[n]==dst: c[n]+=1
    print(c)
    ac=collections.Counter()
    for g in gs:
        if g['kind']=='attr' or owner[g['name']]!=src: continue
        for a in re.findall(r'@(\w+)',text(g)): ac[a]+=1
    print(ac)
