# 특수학급 비상호출 설치 v7.3 (처음 설치와 다시 설치 모두 이 파일 하나로, 관리자 권한 필요)
# 0) 이전 설치 정리  1) 학교망 접속 허용  2) 방화벽 허용(학교망 주소만)  3) 학교 이름(코드는 자동)  4) 바탕화면 바로가기
# v7: 학교 와이파이(같은 학교망) 전용. 인터넷 중계·외부 접속 없음, 관리자 승인 없음
$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$SelfPath = $MyInvocation.MyCommand.Path
$Port = 8080
$RuleName = '특수학급 비상호출 8080'
# v7.3: PowerShell이 시작됐다는 표시(시작 파일이 이 표시가 없으면 P03 진단 기록을 남김)
if ($env:SCC_RUNID -and $env:TEMP) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP ('scc_run_' + $env:SCC_RUNID + '.txt')), 'setup') } catch {} }
# v7.3: 진단 기록(진행 자동 저장, 실패 시 바탕화면에 진단 기록 파일)
$DiagOk = $false
$script:Fail = @()
try { . (Join-Path $Root 'diag.ps1'); $DiagOk = $true } catch { Write-Host '진단 도구(diag.ps1)를 읽지 못했습니다. 압축을 다시 풀어 주세요.' }
function Note-Step([string]$step, [string]$state) { if ($DiagOk) { Diag-Progress '설치' $step $state } }
function Note-Fail([string]$code, [string]$step, [string]$msg) {
    $script:Fail += $code
    if ($DiagOk) { Diag-Log '설치' $step '실패' $code $msg }
}
function Pause-Close([int]$code) {
    if ($DiagOk -and ($code -ne 0 -or $script:Fail.Count -gt 0)) {
        Note-Step '설치 끝' $(if ($code -ne 0) { '실패' } else { '일부 실패' })
        $r = Diag-Report '설치' ('설치 중 문제: ' + (($script:Fail | Select-Object -Unique) -join ', ')) $Root @($script:Fail)
        Write-Host ''
        Write-Host ('진단 코드: ' + $r.Code)
        Write-Host ('판정: ' + $r.Verdict)
        if ($r.Path) { Write-Host ('진단 기록 파일을 만들었습니다: ' + $r.Path); Write-Host '이 파일을 그대로 보내 주시면 원인을 가를 수 있습니다.' }
    } elseif ($DiagOk) { Note-Step '설치 끝' '완료' }
    Write-Host ''
    Read-Host 'Enter를 누르면 닫힙니다'
    try { Stop-Transcript | Out-Null } catch {}
    exit $code
}
if (-not (Test-Path (Join-Path $Root 'server.ps1')) -or -not (Test-Path (Join-Path (Join-Path $Root 'public') 'index.html'))) { Note-Fail 'P04' '파일 확인' '프로그램 파일이 빠져 있음' }
Note-Step '설치 시작' ('진행 · 위치 ' + $Root)

# 압축 파일 안에서 바로 실행했는지 확인 (임시 폴더에서 돌면 설치가 사라짐)
if ($Root -match '\\AppData\\Local\\Temp\\' -or $Root -match '\.zip') {
    Write-Host ''
    Write-Host '압축 파일 안에서 바로 실행하셨습니다.'
    Write-Host '압축 파일을 마우스 오른쪽 단추로 누르고 [압축 풀기] 또는 [모두 압축 풀기]로 폴더를 꺼낸 뒤,'
    Write-Host '꺼낸 [비상호출] 폴더 안의 설치하기.bat을 다시 실행해 주세요.'
    Note-Fail 'P02' '위치 확인' $Root
    Pause-Close 1
}

# 관리자 권한
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host '관리자 권한으로 다시 실행합니다. 나오는 창에서 [예]를 누르세요.'
    try {
        Start-Process powershell.exe -Verb RunAs -WorkingDirectory $Root -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$SelfPath`"") -ErrorAction Stop
    } catch {
        Write-Host ''
        Write-Host '관리자 권한을 받지 못했습니다. [예]를 누르거나, 관리자 계정으로 다시 실행해 주세요.'
        Note-Fail 'P01' '관리자 권한' $_.Exception.Message
        Pause-Close 1
    }
    Note-Step '관리자 권한' '관리자 창으로 넘김'
    exit
}

# 설치 화면 기록(진단 폴더에 남겨 폴더를 지워도 보존)
$tdir = if ($DiagOk -and $script:DiagDirPath) { $script:DiagDirPath } else { $Root }
try { Start-Transcript -Path (Join-Path $tdir ('설치화면_' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.txt')) -Force | Out-Null } catch {}
Note-Step '관리자 권한' '확인'
trap {
    Write-Host ''
    Write-Host ('예상하지 못한 오류: ' + $_.Exception.Message)
    Note-Fail 'P14' '예상 못 한 오류' ($_.Exception.Message + ' @ ' + $_.InvocationInfo.ScriptLineNumber + '행')
    Pause-Close 1
}

Write-Host ''
Write-Host '=== 특수학급 비상호출 설치 (v7.3, 학교 와이파이 전용) ==='
Write-Host ''

# ---------- 0. 이전 설치 정리 ----------
Write-Host '[0/4] 이전에 켜 둔 서버와 외부 접속 도구를 정리합니다(v7은 외부 접속을 쓰지 않습니다)...'
$stopped = 0
try {
    $old = Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction Stop |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'server\.ps1' }
    foreach ($p in $old) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue; $stopped++ }
    $tun = Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" -ErrorAction Stop |
        Where-Object { $_.CommandLine -match "localhost:$Port" }
    foreach ($p in $tun) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue; $stopped++ }
} catch {
    Get-Process cloudflared -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}
foreach ($f in @('tunnel.pid', 'tunnel.log', 'cloudflared.exe', '외부접속_켜기.txt', 'settings.json')) {
    $p = Join-Path $Root $f
    if (Test-Path $p) { Remove-Item $p -Force -ErrorAction SilentlyContinue }
}
# 인터넷에서 받은 파일 표시를 지워 실행 차단을 막음
Get-ChildItem -Path $Root -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
if ($stopped -gt 0) { Start-Sleep -Seconds 1; Write-Host ('      켜져 있던 것 ' + $stopped + '개를 껐습니다') } else { Write-Host '      정리할 것이 없습니다' }
Note-Step '0 이전 설치 정리' ('완료 · 끈 것 ' + $stopped + '개')

# ---------- 1. 내부망 접속 허용 ----------
Write-Host '[1/4] 학교망 접속 허용 설정 중...'
netsh http delete urlacl "url=http://+:$Port/" 2>&1 | Out-Null
$out = netsh http add urlacl "url=http://+:$Port/" 'sddl=D:(A;;GX;;;S-1-1-0)' 2>&1
if ($LASTEXITCODE -eq 0) { Write-Host '      완료'; Note-Step '1 접속 허용' '완료' }
else { Write-Host ('      설정하지 못했습니다: ' + (($out | Out-String).Trim())); Note-Fail 'P08' '1 접속 허용' (($out | Out-String).Trim()) }

# ---------- 2. 방화벽 ----------
Write-Host '[2/4] 방화벽 허용 설정 중...'
$fwDone = $false
try {
    Get-NetFirewallRule -DisplayName $RuleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
    New-NetFirewallRule -DisplayName $RuleName -Direction Inbound -Protocol TCP -LocalPort $Port -Action Allow -Profile Any -RemoteAddress @('LocalSubnet','10.0.0.0/8','172.16.0.0/12','192.168.0.0/16') -ErrorAction Stop | Out-Null
    $fwDone = $true
} catch {
    # 일부 학교 PC는 위 명령이 막혀 있어 netsh로 다시 시도
    netsh advfirewall firewall delete rule "name=$RuleName" 2>&1 | Out-Null
    $fw = netsh advfirewall firewall add rule "name=$RuleName" dir=in action=allow protocol=TCP "localport=$Port" profile=any "remoteip=localsubnet,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16" 2>&1
    if ($LASTEXITCODE -eq 0) { $fwDone = $true } else { Write-Host ('      방화벽 설정 실패: ' + (($fw | Out-String).Trim())) }
}
if ($fwDone) { Write-Host '      완료'; Note-Step '2 방화벽' '완료' } else { Note-Fail 'P09' '2 방화벽' '규칙 등록 실패' }

# ---------- 3. 학교 정보 ----------
Write-Host '[3/4] 학교 정보'
# v7.2: 학교 정보와 입장 기록을 모든 사용자 공용 폴더(ProgramData)에 둠
#  → 바탕화면 폴더를 지우거나, 관리자 계정·선생님 계정이 달라도 같은 학교 코드와 입장 기록을 씀
$userDir = if ($env:APPDATA) { Join-Path $env:APPDATA '특수학급비상호출' } else { Join-Path $HOME '.scc' }
$cfgDir = if ($env:ProgramData) { Join-Path $env:ProgramData '특수학급비상호출' } else { $userDir }
try { New-Item -ItemType Directory -Path $cfgDir -Force -ErrorAction Stop | Out-Null } catch { $cfgDir = $userDir; New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null; Note-Fail 'P05' '3 학교 정보' 'ProgramData에 만들지 못해 사용자 폴더 사용' }
# 서버 창은 선생님 계정으로도 켜지므로 일반 사용자도 기록을 쓸 수 있게 허용(Users 그룹 수정 권한)
try { icacls $cfgDir /grant '*S-1-5-32-545:(OI)(CI)M' 2>&1 | Out-Null } catch {}
$cfgFile = Join-Path $cfgDir '설정.json'
$cfg = $null
foreach ($cf in @($cfgFile, (Join-Path $userDir '설정.json'))) {
    if (-not $cfg -and (Test-Path $cf)) { try { $cfg = Get-Content $cf -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $cfg = $null } }
}
# 예전 판이 프로그램 폴더에 남긴 입장 기록이 있으면 공용 폴더로 옮김
foreach ($n in @('sessions.json', 'links.json')) {
    $o = Join-Path $Root $n; $d = Join-Path $cfgDir $n
    if ((Test-Path $o) -and -not (Test-Path $d)) { Copy-Item $o $d -ErrorAction SilentlyContinue }
}
$alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
function New-Code([int]$n) { -join (1..$n | ForEach-Object { $alphabet[(Get-Random -Maximum $alphabet.Length)] }) }
function New-Key { -join (1..32 | ForEach-Object { 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'[(Get-Random -Maximum 56)] }) }
$newSchool = $true
if ($cfg -and $cfg.code -and $cfg.name) {
    Write-Host ('      이 컴퓨터에 등록된 학교: ' + $cfg.name)
    $ans = (Read-Host '      그대로 쓰려면 Enter, 다른 학교로 새로 만들려면 N 입력 후 Enter').Trim().ToUpper()
    if ($ans -ne 'N') { $newSchool = $false }
}
if ($newSchool) {
    $name = ''
    for ($try = 1; $try -le 3 -and -not $name; $try++) { $name = (Read-Host '      학교 이름(예: 현석학교)을 입력하고 Enter').Trim() }
    if (-not $name) { Write-Host '      학교 이름이 없어 설치를 멈춥니다. 설치하기.bat을 다시 실행해 주세요.'; Note-Step '3 학교 정보' '학교 이름 없음으로 중단'; Pause-Close 2 }
    $cfg = [pscustomobject]@{ name = $name; code = (New-Code 8); key = (New-Key); mode = 'school' }
}
if ($newSchool) { Write-Host ('      학교: ' + $cfg.name + ' (학교 코드 ' + $cfg.code + ', 자동으로 만들었습니다)') } else { Write-Host ('      학교: ' + $cfg.name + ' (학교 코드 ' + $cfg.code + ', 그대로 씁니다 — 입장한 휴대폰은 다시 입장할 필요 없음)') }

$cfg.mode = 'school'
$cfg | ConvertTo-Json | Set-Content -Path $cfgFile -Encoding UTF8
# 학교망 직접 방식이 쓰는 학교 목록(이 학교 하나)
@{ schools = @([pscustomobject]@{ name = $cfg.name; code = $cfg.code; createdAt = (Get-Date).ToString('s') }) } | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $Root 'schools.json') -Encoding UTF8
Note-Step '3 학교 정보' ('완료 · ' + $(if ($newSchool) { '새 학교' } else { '기존 학교 그대로' }))

# ---------- 4. 바탕화면 바로가기 ----------
Write-Host '[4/4] 바탕화면에 [비상호출 시작] 만드는 중...'
$desktop = [Environment]::GetFolderPath('Desktop')
try {
    foreach ($o in @('비상호출 관리 화면.url', '비상호출 관리 화면.lnk', '비상호출 서버 시작.lnk')) {
        $p = Join-Path $desktop $o; if (Test-Path $p) { Remove-Item $p -Force -ErrorAction SilentlyContinue }
    }
    $ws = New-Object -ComObject WScript.Shell
    $sc = $ws.CreateShortcut((Join-Path $desktop '비상호출 시작.lnk'))
    $sc.TargetPath = Join-Path $Root '시작하기.bat'
    $sc.WorkingDirectory = $Root
    $sc.Save()
    Write-Host '      완료'
    Note-Step '4 바로가기' '완료'
} catch { Write-Host ('      바로가기를 만들지 못했습니다: ' + $_.Exception.Message); if ($DiagOk) { Diag-Log '설치' '4 바로가기' '실패' '' $_.Exception.Message } }

Write-Host ''
Write-Host '설치가 끝났습니다. 이제 서버가 켜지고 [링크 나누기] 화면이 열립니다.'
Write-Host '휴대폰·태블릿을 학교 와이파이에 연결하고 QR을 찍어 이름과 교실을 적으면 바로 쓸 수 있습니다(관리자 승인 없음).'
Write-Host '같은 반 선생님·보조인력은 각자 화면의 [우리 반 연결]에서 서로 체크합니다.'
Write-Host '다음부터는 바탕화면의 [비상호출 시작]을 더블클릭하세요.'
Write-Host '문제가 생기면 [비상호출] 폴더의 진단하기.bat을 실행해 만들어지는 진단 기록 파일을 보내 주세요.'
Write-Host '이 [비상호출] 폴더를 지우면 [비상호출 시작]이 열리지 않습니다. 지웠다면 압축을 다시 풀고 설치하기.bat을 실행하세요(학교 코드·입장 기록은 그대로).'
try { Start-Process -FilePath (Join-Path $Root '시작하기.bat') -WorkingDirectory $Root } catch {}
Note-Step '5 서버 켜기' '서버 창 열기'
# v7.3: 서버가 실제로 켜졌는지 확인하고, 안 켜졌으면 진단 기록 파일을 자동으로 남김
$up = $false
if ($DiagOk) {
    for ($k = 0; $k -lt 20 -and -not $up; $k++) { Start-Sleep -Milliseconds 750; if ((Diag-Http ('http://localhost:' + $Port + '/api/info')) -eq 200) { $up = $true } }
    if (@(Diag-PrivateIPs).Count -eq 0) { Write-Host ''; Write-Host '이 컴퓨터에 학교망 주소가 없습니다. 랜선이나 학교 와이파이 연결을 확인하세요.'; Note-Fail 'N01' '5 서버 켜기' '학교망 주소 없음' }
    if ($up) { Note-Step '5 서버 켜기' '완료 · 응답 확인' } else { Write-Host ''; Write-Host '서버가 15초 안에 응답하지 않았습니다. 진단 기록을 남깁니다.'; Note-Fail 'P10' '5 서버 켜기' '15초 안에 응답 없음' }
}
Pause-Close 0
