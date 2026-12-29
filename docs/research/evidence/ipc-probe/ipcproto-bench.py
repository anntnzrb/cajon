import socket,sys,time,subprocess,statistics as st
p,b=sys.argv[1:]
def r(n,f):
    t=[]
    for _ in range(n):
        a=time.perf_counter();f();t.append((time.perf_counter()-a)*1e3)
    return f'median {st.median(t):.2f} ms, max {max(t):.2f} ms'
def s():
    c=socket.socket(socket.AF_UNIX);c.connect(p);c.sendall(b'{"id":1,"method":"window.list"}');assert b'"ok":true' in c.recv(4096);c.close()
print('raw socket   ',r(149,s))
print('blood cli    ',r(50,lambda:subprocess.run([b,p],capture_output=True,check=True)))
print('aerospace cli',r(50,lambda:subprocess.run(['aerospace','list-windows','--all','--json'],capture_output=True,check=True)))
