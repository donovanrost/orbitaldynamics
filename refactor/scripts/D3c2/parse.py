import re,sys,collections
SRC="packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence_authority.ex"
def parse(src=SRC,attach=()):
    import subprocess,os
    lines=subprocess.check_output(["git","show",os.environ.get("D3C2_REV","HEAD")+":"+src]).decode().split("\n")
    # drop module header (line0) and final 'end'
    assert lines[0].startswith("defmodule")
    end=len(lines)-1
    while lines[end].strip()!="end": end-=1
    body=lines[1:end]
    items=[]  # dict(kind,name,start,lines)
    start_re=re.compile(r'^  (@(\w+)|defp?\s+(\w+[?!]?)|#)')
    cur=None
    for i,l in enumerate(body):
        m=start_re.match(l)
        if m and not (cur and cur['kind']=='comment' and m.group(1)=='#'):
            if m.group(1)=='#': kind,name='comment',None
            elif m.group(2): kind,name='attr',m.group(2)
            else:
                kind='def' if l.startswith('  def ') else 'defp'; name=m.group(3)
            cur={'kind':kind,'name':name,'start':i+2,'lines':[l]}
            items.append(cur)
        else:
            if cur is None:
                cur={'kind':'comment','name':None,'start':i+2,'lines':[]}; items.append(cur)
            cur['lines'].append(l)
    # attach comments to following item
    out=[];pend=[]
    for it in items:
        if it['kind']=='comment' or (it['kind']=='attr' and it['name'] in attach): pend.append(it); continue
        if pend:
            it['pre']=[x for p in pend for x in p['lines']]; it['def_start']=it['start']; it['start']=pend[0]['start']
            pend=[]
        out.append(it)
    # group consecutive def runs of same name
    groups=[]
    for it in out:
        if it['kind'] in('def','defp') and groups and groups[-1]['name']==it['name'] and groups[-1]['kind'] in('def','defp'):
            g=groups[-1]
            g['items'].append(it)
        else:
            groups.append({'kind':it['kind'],'name':it['name'],'start':it['start'],'def_start':it.get('def_start',it['start']),'items':[it]})
    return groups
def text(g):
    ls=[]
    for it in g['items']:
        ls+=it.get('pre',[])+it['lines']
    # strip trailing blanks
    while ls and ls[-1].strip()=="": ls.pop()
    return "\n".join(ls)
if __name__=="__main__":
    gs=parse()
    print(len(gs), collections.Counter(g['kind'] for g in gs))
    for g in gs:
        if g['kind']=='attr' and g['start']>772: print(g['name'],g['start'])
