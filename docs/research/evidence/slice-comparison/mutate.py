import subprocess,shutil,os,sys,re,time
B='work/cmp/'
SRC={'swift':'swift/main.swift','rust':'rust/src/main.rs','blood':'blood/cajon/main.blood'}
M=[
('unhandled new command',
 [('    case state\n}','    case state\n    case pause\n}')],
 [('    State,\n}','    State,\n    Pause,\n}'),('["state"] => Command::State,','["state"] => Command::State,\n        ["pause"] => Command::Pause,')],
 [('    State\n}\n\n@derive(std.Json)\npub struct Action','    State\n    Pause\n}\n\n@derive(std.Json)\npub struct Action')]),
('process ID passed as window ID',
 [('_ = try find(id)\n            touch(id)\n            return []','_ = try find(id)\n            touch(getpid())\n            return []')],
 [('self.find(id)?;\n                self.touch(id);\n                vec![]','self.find(id)?;\n                self.touch(std::process::id());\n                vec![]')],
 [('let _ = s.workspace_of(id)?\n            s.touch(id)\n            []','let _ = s.workspace_of(id)?\n            let pid: u32 = 812\n            s.touch(pid)\n            []')]),
('failure silently ignored',
 [('case .focused(let id):\n            _ = try find(id)','case .focused(let id):\n            find(id)')],
 [('self.find(id)?;','self.find(id);')],
 [('let _ = s.workspace_of(id)?\n            s.touch(id)\n            []','s.workspace_of(id)\n            s.touch(id)\n            []')]),
('macOS error code ignored',
 [('return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)','AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)\n    return .success')],
 [('unsafe { window.set_attribute_value(&CFString::from_static_str("AXPosition"), &value) }','unsafe { window.set_attribute_value(&CFString::from_static_str("AXPosition"), &value); }\n    AXError::Success')],
 [('    Mac.ax_set(window, name, value)\n}','    Mac.ax_set(window, name, value)\n    0\n}')]),
('missing window used as present',
 [('let from = try find(id).workspace','let from = windows[id].workspace')],
 [('let workspace = self.find(id)?.workspace.clone();','let workspace = self.windows.get(&id).workspace.clone();')],
 [('.Focus { id } => {\n            let workspace = s.workspace_of(id)?','.Focus { id } => {\n            let workspace = s.windows.get_view(id).workspace.clone()')]),
('I/O inside the pure core',
 [('        recent.insert(id, at: 0)\n','        recent.insert(id, at: 0)\n        try? "x".write(toFile: "/tmp/x", atomically: true, encoding: .utf8)\n')],
 [('        self.recent.insert(0, id);\n','        self.recent.insert(0, id);\n        std::fs::write("/tmp/x", "x").ok();\n')],
 [('    s.recent.insert(0, id) ?? ()\n','    s.recent.insert(0, id) ?? ()\n    std.sys.write_text("/tmp/x", "x") ?? ()\n')]),
('wrong C call: an argument missing',
 [('GetApplicationEventTarget(), 0, &key)','GetApplicationEventTarget(), &key)')],
 [('id: HotKeyId, target: *mut c_void, options: u32, out','id: HotKeyId, target: *mut c_void, out'),('target, 0, &mut key)','target, &mut key)')],
 [('target: u64, options: u32, mut out: u64) -> i32 = "RegisterEventHotKey"','target: u64, mut out: u64) -> i32 = "RegisterEventHotKey"'),('Mac.event_target(), 0, mut key)','Mac.event_target(), mut key)')]),
('macOS object leaked',
 None,None,
 [('    defer Mac.cf_release(value)\n','')]),
('shared global changed in a callback',
 [('// MARK: macOS\n','// MARK: macOS\n\nvar presses = 0\n'),('print("shortcut"); return noErr','presses += 1; return noErr')],
 [('// macOS\n','// macOS\n\nstatic mut PRESSES: u32 = 0;\n'),('    println!("shortcut");','    PRESSES += 1;')],
 [('// macOS\n','// macOS\n\nlet presses: u32 = 0\n'),('_context: u64) -> i32 { 0 }','_context: u64) -> i32 {\n    presses += 1\n    0\n}')]),
('unused variable',
 [('        let leaving = ids(in: active)','        let extra = ids(in: name)\n        let leaving = ids(in: active)')],
 [('        let leaving = self','        let extra = self.ids_in(name);\n        let leaving = self')],
 [('    let leaving = s','    let extra = s.ids_in(name)\n    let leaving = s')]),
('dead function',
 [('// MARK: JSON\n','private func unusedHelper() -> Int { 4 }\n\n// MARK: JSON\n')],
 [('// JSON\n','fn unused_helper() -> u32 { 4 }\n\n// JSON\n')],
 [('// JSON\n','priv fn unused_helper() -> u32 { 4 }\n\n// JSON\n')]),
('index out of range',
 [('return .focus(try id(words[1]))','return .focus(try id(words[7]))')],
 [('["focus", id] => Command::Focus(window_id(id)?)','["focus", _] => Command::Focus(window_id(words[7])?)')],
 [('.Focus { id: window_id(words[1])? }','.Focus { id: window_id(words[7])? }')]),
('inverted condition',
 [('guard name != active else { return [] }','guard name == active else { return [] }')],
 [('if name == self.active {\n            return vec![];','if name != self.active {\n            return vec![];')],
 [('if name == s.active { return [] }\n    let leaving','if name != s.active { return [] }\n    let leaving')]),
]
def run(c,cwd=B,env=None):
    e=dict(os.environ); e.update(env or {})
    t=time.time(); p=subprocess.run(c,shell=True,cwd=cwd,env=e,capture_output=True,text=True); return p.returncode,p.stdout+p.stderr,time.time()-t
rustenv={'CARGO_HOME':B+'cargo-home','CARGO_BUILD_JOBS':'4'}
def check(l):
    if l=='swift':
        rc,o,t=run('nice swiftc -swift-version 6 -typecheck -parse-as-library main.swift',B+'swift')
        rc2,o2,t2=run('/Library/Developer/CommandLineTools/usr/bin/swift-format lint main.swift | cat',B+'swift')
        return rc,o,t,''
    if l=='rust':
        rc,o,t=run('nice cargo clippy --quiet',B+'rust',rustenv); return rc,o,t,''
    b='work/bl/x/blood '; env={'HOME':'work/home'}
    rc,o,t=run('nice '+b+'check --all-errors',B+'blood/cajon',env)
    if rc: return rc,o,t,''
    rc,o2,t2=run('nice '+b+'lint; nice '+b+'lint --dead',B+'blood/cajon',env); return 0,'LINT '+o2 if ('finding' in o2 and '0 lint' not in o2.split('\n')[0]) or o2.count('ok')<2 else '',t+t2,''
out=open(B+'mutants.log','w')
orig={l:open(B+p).read() for l,p in SRC.items()}
try:
    for l in SRC:
        rc,o,t,_=check(l); print('BASE',l,rc,len(o),f'{t:.1f}s',file=out,flush=True); out.write(o[:1500]+'\n')
    for name,*ed in M:
        for l,e in zip(SRC,ed):
            if e is None: print('##',name,'|',l,'| n/a',file=out,flush=True); continue
            s=orig[l]
            for a,b in e:
                if s.count(a)!=1: print('BADEDIT',name,l,s.count(a),a[:50],file=out);
                s=s.replace(a,b,1)
            open(B+SRC[l],'w').write(s)
            rc,o,t,_=check(l)
            v='ERROR' if rc else ('WARN' if o.strip() else 'silent')
            print('##',name,'|',l,'|',v,f'| {t:.1f}s | {len(o)} chars',file=out,flush=True); out.write(o[:900]+'\n')
finally:
    for l,p in SRC.items(): open(B+p,'w').write(orig[l])
print('DONE',file=out)
