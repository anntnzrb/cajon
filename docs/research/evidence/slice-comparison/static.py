import tiktoken,re
B='work/cmp/'; enc=tiktoken.get_encoding('o200k_base')
for l,p,cm in [('swift','swift/main.swift','// MARK: macOS'),('rust','rust/src/main.rs','// macOS'),('blood','blood/cajon/main.blood','// macOS')]:
    s=open(B+p).read(); a,b=s.split(cm)
    strip=lambda t:'\n'.join(x for x in t.splitlines() if x.strip() and not x.strip().startswith('//'))
    for n,t in [('all',s),('core+json',a),('macos+main',b)]:
        t=strip(t); print(l,n,'lines',len(t.splitlines()),'nonspace chars',len(re.sub(r'\s','',t)),'tokens',len(enc.encode(t)))
S='work/bl/x/share/skill/'
for f in ['SKILL.md','references/language.md','references/traps.md','references/errors.md','std.sig']:
    print('blood docs',f,len(enc.encode(open(S+f).read(),disallowed_special=())))
