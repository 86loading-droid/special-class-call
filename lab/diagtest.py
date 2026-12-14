# v7.3 진단 기록 시험: 정상 / 컴퓨터 문제 / 전산망 문제 / 접속 문제
import asyncio, os, subprocess, sys, time, shutil, json, glob, urllib.request
from playwright.async_api import async_playwright
ZIP=sys.argv[1]; LAB=sys.argv[2]; MODE=sys.argv[3]
TOOLS="/home/claude/winlab-tools"; HOME=f"{LAB}/Users/teacher"; DESK=f"{HOME}/Desktop"
env=dict(os.environ, POWERSHELL_TELEMETRY_OPTOUT="1", HOME=HOME, APPDATA=f"{HOME}/AppData/Roaming", ProgramData=f"{LAB}/ProgramData", TEMP=f"{HOME}/AppData/Local/Temp", LAB=LAB, LABTOOLS=TOOLS, SCC_RUNID="777")
if MODE=="computer": env["LAB_FAIL_URLACL"]="1"
if MODE=="network": env["LAB_NO_IP"]="1"
def sh(c,t=150): return subprocess.run(c,shell=True,capture_output=True,text=True,env=env,timeout=t)
def up(t=20):
    for _ in range(t*2):
        try: urllib.request.urlopen("http://127.0.0.1:8080/api/info",timeout=1); return True
        except Exception: time.sleep(0.5)
    return False
def reports(): return sorted(glob.glob(f"{DESK}/비상호출_진단기록_*.txt"))
def show(path, n=14):
    t=open(path,encoding="utf-8-sig").read().splitlines()
    print("  ┌ "+os.path.basename(path)); [print("  │ "+l) for l in t[:n]]
async def phone_problems(code):
    async with async_playwright() as pw:
        b=await pw.chromium.launch()
        p=await (await b.new_context()).new_page()
        await p.goto(f"http://127.0.0.1:8080/?code={code}"); await p.fill("#user-name","김교사"); await p.select_option("#user-role","특수교사"); await p.fill("#room","1학년 1반"); await p.click("#join-btn")
        await p.wait_for_selector("#call-panel:not(.hidden)")
        sh("pkill -f run-server.ps1"); await asyncio.sleep(4)
        print("  휴대폰 상태(서버 끔):", await p.inner_text("#status"))
        sh(f'cd "{DESK}/비상호출" && {{ SERVERLOG={LAB}/s2.log setsid pwsh -NoProfile -File {TOOLS}/run-server.ps1 "{DESK}/비상호출/server.ps1" > /dev/null 2>&1 < /dev/null & }}'); up(); await asyncio.sleep(4)
        print("  휴대폰 상태(서버 다시 켬):", await p.inner_text("#status"))
        await p.click("#diag-btn"); print("  휴대폰 진단 기록:"); [print("   │ "+l) for l in (await p.inner_text("#diag-text")).splitlines()[:9]]
        # 학교망 밖 주소에서 접속(이 작업 공간 주소 192.0.2.x는 사설 주소가 아님)
        ext=sh("hostname -I").stdout.split()[0]
        q=await (await b.new_context()).new_page(); await q.goto(f"http://{ext}:8080/?code={code}"); await asyncio.sleep(1)
        print("  학교망 밖에서 연 화면:", (await q.inner_text("body"))[:60].replace("\n"," "))
        await b.close()
    await asyncio.sleep(61)  # 서버가 1분마다 묶어 기록
    urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8080/api/state?token=x"))if False else None
def main():
    shutil.rmtree(LAB,ignore_errors=True); [os.makedirs(d) for d in (DESK,env["APPDATA"],env["ProgramData"],env["TEMP"])]
    sh(f'cd "{DESK}" && unzip -oq "{ZIP}"')
    open(f"{LAB}/answers.txt","w").write("현석학교\n\n")
    out=sh(f'pwsh -NoProfile -File {TOOLS}/run-setup.ps1 "{DESK}/비상호출/setup.ps1"').stdout
    print("[설치] 마지막 줄:", [l.strip() for l in out.splitlines() if l.strip()][-5:])
    print("[설치] PowerShell 시작 표시(P03 판별용):", os.path.exists(f"{env['TEMP']}/scc_run_777.txt"))
    print("[설치] 서버 응답:", up(8))
    print("[설치] 자동 진단 기록 파일:", [os.path.basename(x) for x in reports()])
    for r in reports(): show(r)
    code=json.load(open(f"{DESK}/비상호출/schools.json",encoding="utf-8-sig"))["schools"][0]["code"]
    if MODE=="access": asyncio.run(phone_problems(code)); 
    if MODE=="access":
        # 1분 묶음 기록을 남기도록 요청 한 번
        try: urllib.request.urlopen("http://127.0.0.1:8080/api/state?token=x")
        except Exception: pass
        time.sleep(1)
    for f in glob.glob(f"{DESK}/비상호출_진단기록_*.txt"): os.remove(f)
    open(f"{LAB}/answers.txt","w").write("\n")
    o=sh(f'pwsh -NoProfile -File {TOOLS}/run-setup.ps1 "{DESK}/비상호출/diagnose.ps1"').stdout
    print("[진단하기] 화면:", [l.strip() for l in o.splitlines() if l.strip().startswith(("진단 코드","판정"))])
    for r in reports(): show(r, 40)
    print("[마지막 진행]", [open(f,encoding='utf-8').read() for f in glob.glob(f"{env['ProgramData']}/특수학급비상호출/진단/마지막진행_*.txt")])
    sh("pkill -f run-server.ps1")
main()
