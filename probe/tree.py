import re,sys
# tree.py <sample> <root regex> <min share %>: the subtrees below the first match of root, merged and pruned
lines=[l.rstrip("\n") for l in open(sys.argv[1],errors="replace")]
i=next(k for k,l in enumerate(lines) if l.startswith("Call graph")); root=re.compile(sys.argv[2]); lim=float(sys.argv[3])
class N:
    def __init__(s,name): s.name=name; s.n=0; s.c={}
top=N("ROOT"); stack=[]
for l in lines[i+1:]:
    if l.startswith("Total number"): break
    m=re.match(r"^([ +!:|]*)(\d+) (.*)$",l)
    if not m: continue
    d=len(m[1]); name=re.sub(r"\s+\[0x.*","",m[3]); name=re.sub(r" \+ [\d,.]+$","",name)
    while stack and stack[-1][0]>=d: stack.pop()
    par=stack[-1][1] if stack else None
    if par is None:
        if root.search(name): node=top; node.n+=int(m[2])
        else: node=None
    else:
        node=par.c.setdefault(name,N(name)); node.n+=int(m[2])
    stack.append((d,node))
def show(n,d):
    for c in sorted(n.c.values(),key=lambda x:-x.n):
        if c.n*100/top.n<lim: continue
        mine="(in base)" in c.name or "(in cajon)" in c.name
        print(f"{c.n*100/top.n:5.1f}% {'  '*d}{c.name[:120]}")
        if mine or d<int(sys.argv[4]) : show(c,d+1)
print(top.n,"samples"); show(top,0)