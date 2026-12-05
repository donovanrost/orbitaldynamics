import re,subprocess,sys
out=subprocess.run(["mix","compile","--force"],capture_output=True,text=True).stderr
items=re.findall(r"unused alias (\w+)\n.*?└─ (\S+?):(\d+):\d+",out,re.S)
for name,f,line in items:
    s=open(f).read()
    # remove from group alias
    n=re.sub(r"(\{[^}]*?)\b%s\b,\s*"%name,r"\1",s,count=1) if re.search(r"\{[^}]*\b%s\b,"%name,s) else s
    if n==s: n=re.sub(r"(,\s*)%s(\s*\})"%name,r"\2",s,count=1)
    if n==s: n=re.sub(r"\n\s*alias [\w.]+\.%s\n"%name,"\n",s,count=1)
    if n==s: print("MANUAL",f,name)
    open(f,"w").write(n)
print(len(items))
