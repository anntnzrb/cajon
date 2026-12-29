import subprocess,time,re,random,statistics as st,os,shutil
B='work/cmp/'; os.chdir(B)
random.seed(4); L=['open %d app.%d Window %d'%(i,i%9,i) for i in range(50)]
for _ in range(20000):
    L.append(random.choice(['workspace %d'%random.randrange(10),'send %d'%random.randrange(10),'focus %d'%random.randrange(50),'workspace previous']))
open('work.txt','w').write('\n'.join(L)+'\n'); open('one.txt','w').write('state\n')
langs=['swift','rust','blood']
print('== 20,050 commands with 50 windows, 5 interleaved runs')
D={l:[] for l in langs}
for _ in range(5):
    for l in langs:
        o=subprocess.run(['/usr/bin/time','-l','./out-'+l],stdin=open('work.txt'),stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,text=True).stderr
        g=lambda k:int(re.search(r'(\d+)\s+'+k,o).group(1))
        c=re.search(r'([\d.]+) user\s+([\d.]+) sys',o)
        D[l].append((g('instructions retired'),float(c[1])+float(c[2]),g('peak memory footprint')))
for l in langs: print(l,'instr/cmd %d cpu %.3fs peak %.2fMB'%(st.median(x[0] for x in D[l])/20050,st.median(x[1] for x in D[l]),st.median(x[2] for x in D[l])/1e6))
outs=[]
for l in langs:
    a=subprocess.run(['./out-'+l],stdin=open('work.txt'),capture_output=True,text=True).stdout
    outs.append(subprocess.run(['jq','-cS','walk(if type=="object" then with_entries(select(.value!=null)) else . end)'],input=a,capture_output=True,text=True).stdout)
print('identical results on random workload:',outs[0]==outs[1]==outs[2],len(outs[0].splitlines()))
print('== startup + one command, ms, 40 interleaved')
T={l:[] for l in langs}
for _ in range(42):
    for l in langs:
        t=time.perf_counter(); subprocess.run(['./out-'+l],stdin=open('one.txt'),stdout=subprocess.DEVNULL); T[l].append((time.perf_counter()-t)*1000)
for l in langs: print(l,'median %.1f'%st.median(T[l][2:]))
print('== idle shell with AppKit, observer, shortcut')
F={l:[] for l in langs}
for _ in range(3):
    for l in langs:
        p=subprocess.Popen(['./out-'+l,'--shell','20'],stdout=subprocess.DEVNULL); time.sleep(3)
        f=subprocess.run(['footprint','-p',str(p.pid)],capture_output=True,text=True).stdout
        c=subprocess.run(['ps','-o','time=','-p',str(p.pid)],capture_output=True,text=True).stdout.strip()
        F[l].append((re.search(r'Footprint: ([\d.]+ \w+)',f)[1],c)); p.kill(); p.wait()
for l in langs: print(l,F[l])
print('== leaks at exit, test script')
for l in langs:
    o=subprocess.run('leaks --atExit -- ./out-%s < spec/input.txt'%l,shell=True,capture_output=True,text=True);
    print(l,[x for x in (o.stdout+o.stderr).splitlines() if 'nodes malloced' in x or 'leaks for' in x or 'rror' in x and 'ok' not in x][:4])
print('== build seconds: full own code, release')
def tm(c,env={}):
    t=time.time(); r=subprocess.run(c,shell=True,capture_output=True,text=True,env={**os.environ,**env}); return round(time.time()-t,1),r.returncode
print('swift',tm('cd swift && swiftc -swift-version 6 -Osize -wmo -parse-as-library main.swift -o work/cmp/t-swift'))
os.utime('rust/src/main.rs'); print('rust, dependencies cached',tm('bash rust.sh build --release'))
open('blood/cajon/main.blood','a').write('\npriv fn zz() -> u32 { 4 }\n')
print('blood after an edit',tm('bash bl.sh build cajon.main -o work/cmp/t-blood'))
s=open('blood/cajon/main.blood').read(); open('blood/cajon/main.blood','w').write(s.replace('\npriv fn zz() -> u32 { 4 }\n',''))
print('sizes', {x:os.path.getsize(x) for x in ['out-swift','out-rust','out-blood']})
print('END')
