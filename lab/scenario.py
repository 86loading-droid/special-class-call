import asyncio, os, subprocess, sys, time, shutil, json, glob, urllib.request
from playwright.async_api import async_playwright
ZIP=sys.argv[1]; LAB=sys.argv[2]; MODE=sys.argv[3] if len(sys.argv)>3 else "running-delete"
TOOLS="/home/claude/winlab-tools"
HOME=f"{LAB}/Users/teacher"; DESK=f"{HOME}/Desktop"
env=dict(os.environ, POWERSHELL_TELEMETRY_OPTOUT="1", HOME=HOME, APPDATA=f"{HOME}/AppData/Roaming", LOCALAPPDATA=f"{HOME}/AppData/Local", ProgramData=f"{LAB}/ProgramData", LAB=LAB, LABTOOLS=TOOLS)
R=[]
def rep(*a): s=" ".join(str(x) for x in a); print(s); R.append(s)
def sh(c,t=120): return subprocess.run(c,shell=True,capture_output=True,text=True,env=env,timeout=t)
TGT=[DESK]
def extract(where=None):
    if where: TGT[0]=where
    os.makedirs(TGT[0],exist_ok=True); sh(f'cd "{TGT[0]}" && unzip -oq "{ZIP}"')
def setup(answers):
    open(f"{LAB}/answers.txt","w").write("\n".join(answers)+"\n")
    p=sh(f'pwsh -NoProfile -File {TOOLS}/run-setup.ps1 "{TGT[0]}/비상호출/setup.ps1"')
    return p.stdout+p.stderr
def servers():
    return [l for l in sh("ps -eo pid,args").stdout.splitlines() if "run-server.ps1" in l and "grep" not in l]
def up(t=20):
    for _ in range(t*2):
        try: urllib.request.urlopen("http://127.0.0.1:8080/api/info",timeout=1); return True
        except Exception: time.sleep(0.5)
    return False
INIT="window.__beeps=0;const O=window.AudioContext;window.AudioContext=function(){const c=new O();const co=c.createOscillator.bind(c);c.createOscillator=()=>{window.__beeps++;return co();};return c;};window.confirm=()=>true;"
async def join(b,code,name,role,room):
    ctx=await b.new_context(); p=await ctx.new_page(); await p.add_init_script(INIT)
    await p.goto(f"http://127.0.0.1:8080/?code={code}"); await p.fill("#user-name",name); await p.select_option("#user-role",role); await p.fill("#room",room); await p.click("#join-btn")
    await p.wait_for_selector("#call-panel:not(.hidden)",timeout=10000); return p
async def st(p): return await p.evaluate("({joined:!document.getElementById('call-panel').classList.contains('hidden'),status:document.getElementById('status').textContent,alarm:!document.getElementById('alarm').classList.contains('hidden'),beeps:window.__beeps,sent:!document.getElementById('sent-box').classList.contains('hidden')})")
async def clear(ps):
    for p in ps:
        s=await st(p)
        if s['alarm']: await p.click("#ack-btn")
        if s['sent']: await p.click("#sent-ack")
async def main():
    shutil.rmtree(LAB,ignore_errors=True); os.makedirs(DESK); os.makedirs(env["APPDATA"]); os.makedirs(env["ProgramData"])
    rep("== 1. 처음 설치: 바탕화면에 압축 풀기 → 설치하기.bat ==")
    extract(); out=setup(["현석학교",""])
    rep("설치 화면 마지막 줄:", [l for l in out.splitlines() if l.strip()][-6:])
    rep("서버 뜸:", up(), "/ 서버 창 수:", len(servers()))
    code=json.load(open(f"{DESK}/비상호출/schools.json",encoding="utf-8-sig"))["schools"][0]["code"]; rep("학교 코드:", code)
    rep("바로가기:", open(f"{DESK}/비상호출 시작.lnk").read().strip() if os.path.exists(f"{DESK}/비상호출 시작.lnk") else "없음")
    async with async_playwright() as pw:
        b=await pw.chromium.launch()
        A=await join(b,code,"김교사","특수교사","1학년 1반"); B=await join(b,code,"박보조","보조인력","1학년1반")
        C=await join(b,code,"최보조","보조인력","1반 보조"); D=await join(b,code,"이교사","특수교사","2학년 3반")
        await asyncio.sleep(2.5); await C.click("#member-list label:has-text('김교사') input"); await asyncio.sleep(2.5)
        await A.click("#call-others-btn"); await asyncio.sleep(3)
        rep("설치 직후 우리반제외: B",(await st(B))['alarm'],"C",(await st(C))['alarm'],"D",(await st(D))['alarm']); await clear([A,B,C,D])
        rep("== 2. 바탕화면에서 [비상호출] 폴더 삭제 (",MODE,") ==")
        if MODE=="running-delete":
            # Windows: 서버 창이 켜져 있으면 폴더 자체는 '사용 중'이라 남고 안의 파일만 휴지통으로 감
            sh(f'cd "{DESK}/비상호출" && find . -mindepth 1 -delete')
        else:
            sh("pkill -f run-server.ps1"); time.sleep(1); shutil.rmtree(f"{DESK}/비상호출")
        await asyncio.sleep(4)
        rep("삭제 뒤 서버 창 수:", len(servers()), "/ A 화면:", (await st(A))['status'])
        try: urllib.request.urlopen("http://127.0.0.1:8080/",timeout=2); rep("삭제 뒤 새로 여는 사람: 화면 열림")
        except Exception as e: rep("삭제 뒤 새로 여는 사람:", str(e)[:60])
        rep("바로가기 대상 존재:", os.path.exists(f"{DESK}/비상호출/시작하기.bat"))
        rep("== 3. 다시 압축 풀기 → 설치하기.bat (학교 그대로 Enter) ==")
        extract(f"{HOME}/Downloads/비상호출_설치파일" if MODE=="other-place" else DESK); out=setup(["",""])
        rep("설치 화면 학교 줄:", [l.strip() for l in out.splitlines() if "학교:" in l or "등록된 학교" in l])
        rep("서버 뜸:", up(), "/ 서버 창 수:", len(servers()))
        rep("바로가기 대상:", open(f"{DESK}/비상호출 시작.lnk").read().strip())
        code2=json.load(open(f"{TGT[0]}/비상호출/schools.json",encoding="utf-8-sig"))["schools"][0]["code"]; rep("학교 코드 같음:", code==code2)
        await asyncio.sleep(5)
        for n,p in zip("ABCD",[A,B,C,D]):
            s=await st(p); rep(f"재설치 뒤 {n} 입장 유지:", s['joined'], "/", s['status'])
        if (await st(A))['joined'] and (await st(C))['joined']:
            rep("재설치 뒤 A 목록:", (await A.inner_text("#member-list")).replace("\n"," | "))
            await A.click("#call-others-btn"); await asyncio.sleep(3)
            rep("재설치 뒤 우리반제외: B",(await st(B))['alarm'],"C",(await st(C))['alarm'],"D",(await st(D))['alarm'])
        await b.close()
    rep("남은 파일(설치 폴더):", sorted(os.listdir(f"{TGT[0]}/비상호출")))
    rep("데이터 폴더:", sorted(glob.glob(f"{HOME}/AppData/Roaming/**/*",recursive=True)+glob.glob(f"{LAB}/ProgramData/**/*",recursive=True)))
    sh("pkill -f run-server.ps1")
    open(f"{LAB}/결과.txt","w").write("\n".join(R))
asyncio.run(main())
