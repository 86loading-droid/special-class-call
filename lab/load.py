# 휴대폰 N대가 동시에 붙었을 때 서버 부하 시험
import threading, time, json, urllib.request, sys, statistics, socket
N=int(sys.argv[1]); MODE=sys.argv[2]; DUR=int(sys.argv[3])
BASE="http://127.0.0.1:8080"
def join(i):
    d=json.dumps({"schoolCode":"TESTSC01","name":f"교사{i}","role":"특수교사","room":f"{i%12}반"}).encode()
    return json.loads(urllib.request.urlopen(urllib.request.Request(BASE+"/api/join",data=d,headers={"Content-Type":"application/json"}),timeout=60).read())["token"]
t0=time.time(); toks=[join(i) for i in range(N)]; print(f"입장 {N}대: {time.time()-t0:.1f}초")
MV={}
def _st(tok):
    d=json.loads(urllib.request.urlopen(BASE+'/api/state?token='+tok+'&mv='+MV.get(tok,''),timeout=8).read())
    if 'mv' in d: MV[tok]=d['mv']
    return d
lat=[]; fail=[0]; timeouts=[0]; lock=threading.Lock(); stop=time.time()+DUR
def once(tok):
    s=time.time()
    try:
        urllib.request.urlopen(BASE+"/api/state?token="+tok+"&mv="+MV.get(tok,""),timeout=8).read() if False else _st(tok)
        with lock: lat.append(time.time()-s)
    except socket.timeout:
        with lock: timeouts[0]+=1
    except Exception as e:
        with lock:
            if 'timed out' in str(e): timeouts[0]+=1
            else: fail[0]+=1
def phone(tok, off):
    time.sleep(off)
    while time.time()<stop:
        if MODE=="v73":   # 앞 요청과 상관없이 1.5초마다 새 요청
            threading.Thread(target=once,args=(tok,),daemon=True).start(); time.sleep(1.5)
        else:             # 앞 요청이 끝난 뒤 다음 요청
            s=time.time(); once(tok); time.sleep(max(0,1.5-(time.time()-s)))
ths=[threading.Thread(target=phone,args=(t,i*1.5/N)) for i,t in enumerate(toks)]
[t.start() for t in ths]; [t.join() for t in ths]; time.sleep(9)
lat.sort()
p=lambda q: lat[int(len(lat)*q)-1] if lat else 0
print(f"[{MODE}] {N}대 {DUR}초: 성공 {len(lat)}건({len(lat)/DUR:.1f}/초), 8초 넘김 {timeouts[0]}건, 실패 {fail[0]}건, 응답 중간값 {p(0.5)*1000:.0f}ms, 95% {p(0.95)*1000:.0f}ms, 최대 {p(1.0)*1000:.0f}ms")
