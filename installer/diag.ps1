# 특수학급 비상호출 진단 기록 v7.3 (설치기·서버·진단하기가 함께 씀)
# 하는 일
#  1) 진행 기록: 설치·서버가 단계마다 자동으로 남김 → 진단\진행기록.txt, 진단\마지막진행_*.txt
#  2) 진단 코드: 문제마다 코드(P=컴퓨터, N=전산망, A=접속)를 붙임
#  3) 진단 기록 파일: 실패하면 자동으로, 또는 진단하기.bat으로 바탕화면에 「비상호출_진단기록_날짜.txt」를 만듦
#     이 파일 하나만 보면 컴퓨터 문제·전산망 문제·접속 문제를 가를 수 있게 함

$DiagVersion = '7.4'
$DiagPort = 8080

function Diag-Dir {
    foreach ($base in @($(if ($env:ProgramData) { Join-Path $env:ProgramData '특수학급비상호출' }), $(if ($env:APPDATA) { Join-Path $env:APPDATA '특수학급비상호출' }), $(if ($env:TEMP) { Join-Path $env:TEMP '특수학급비상호출' }))) {
        if (-not $base) { continue }
        $d = Join-Path $base '진단'
        try {
            if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force -ErrorAction Stop | Out-Null }
            $t = Join-Path $d '.w'; [IO.File]::WriteAllText($t, 'ok'); Remove-Item $t -Force -ErrorAction SilentlyContinue
            return $d
        } catch {}
    }
    return $null
}
$script:DiagDirPath = Diag-Dir

# ---------- 코드표: 코드 → 분류, 정도, 뜻, 조치 ----------
$DiagCodes = [ordered]@{
    'P01' = @('컴퓨터', '오류', '관리자 권한으로 실행되지 않음', '설치 창에서 [예]를 누르거나 관리자 계정으로 설치하기.bat 실행')
    'P02' = @('컴퓨터', '오류', '압축 파일 안(임시 폴더)에서 실행함', '[모두 압축 풀기]로 꺼낸 폴더에서 다시 실행')
    'P03' = @('컴퓨터', '오류', 'PowerShell이 실행되지 않음(학교 보안 정책·백신이 막음)', '정보부서에 PowerShell 스크립트 실행 예외 요청')
    'P04' = @('컴퓨터', '오류', '프로그램 파일이 빠져 있음', '압축을 다시 풀고 설치')
    'P05' = @('컴퓨터', '오류', '기록 폴더(ProgramData)에 쓸 수 없음', '관리자 권한으로 설치하기.bat 다시 실행')
    'P06' = @('컴퓨터', '오류', '8080 포트를 다른 프로그램이 쓰고 있음', '다른 프로그램을 끄거나 정보부서 확인')
    'P07' = @('컴퓨터', '오류', '비상호출 서버 창이 두 개 이상 켜져 있음', '서버 창을 모두 닫고 [비상호출 시작]을 한 번만 실행')
    'P08' = @('컴퓨터', '오류', '학교망 접속 허용(urlacl) 등록이 안 됨', '관리자 권한으로 설치하기.bat 다시 실행')
    'P09' = @('컴퓨터', '오류', '방화벽 허용 규칙이 없음', '관리자 권한으로 설치하기.bat 다시 실행, 안 되면 정보부서')
    'P10' = @('컴퓨터', '오류', '서버가 켜져 있지 않음', '바탕화면 [비상호출 시작] 실행')
    'P11' = @('컴퓨터', '주의', '절전 설정으로 컴퓨터가 잠들 수 있음(잠들면 호출이 멈춤)', '전원 설정에서 절전 [안 함]')
    'P12' = @('컴퓨터', '오류', 'PowerShell 판이 너무 낮음', 'Windows 업데이트 또는 정보부서')
    'P13' = @('컴퓨터', '오류', '서버가 요청을 처리하다 오류가 남', '진단 기록 파일을 보내 주세요')
    'P14' = @('컴퓨터', '오류', '설치 중 예상하지 못한 오류', '진단 기록 파일을 보내 주세요')
    'P15' = @('컴퓨터', '주의', '서버 응답이 느림(1.5초 넘음)', '서버 컴퓨터에서 무거운 프로그램을 끄기, 계속되면 다른 컴퓨터로 옮기기')
    'N01' = @('전산망', '오류', '학교망 주소가 하나도 없음(랜선·와이파이 연결 안 됨)', '랜선 또는 학교 와이파이 연결 확인')
    'N02' = @('전산망', '주의', '이 컴퓨터에 와이파이 주소가 없음(유선만 있음)', '휴대폰이 유선 주소로 못 들어오면 정보부서에 유선↔와이파이 통신 허용 요청')
    'N03' = @('전산망', '참고', '네트워크가 「공용」으로 잡혀 있음', '설치기가 모든 종류에 허용해 두었으므로 보통은 문제없음')
    'N04' = @('전산망', '주의', '기본 게이트웨이가 없음(망 연결이 불완전)', '랜선·와이파이 다시 연결, 정보부서 확인')
    'N05' = @('전산망', '주의', '주소가 자동 할당(DHCP)이라 바뀔 수 있음', '정보부서에 이 컴퓨터 고정 주소 요청')
    'N06' = @('전산망', '오류', '이 컴퓨터 주소가 지난번과 달라짐(예전 링크·QR로는 안 열림)', '새 QR로 다시 들어오기, 고정 주소 요청')
    'A01' = @('접속', '오류', '이 컴퓨터에서도 자기 학교망 주소로 화면이 안 열림', '방화벽·접속 허용 확인(설치하기.bat 다시 실행)')
    'A02' = @('접속', '주의', '학교망 밖 주소(5G·LTE 등)에서 접속하려다 거부됨', '휴대폰 데이터를 끄고 학교 와이파이에 연결')
    'A03' = @('접속', '주의', '휴대폰이 서버에 닿지 못함(다른 와이파이·기기끼리 차단·서버 꺼짐)', '같은 학교 와이파이인지 확인, 계속되면 정보부서에 8080 허용 요청')
    'A04' = @('접속', '참고', '학교 코드가 맞지 않는 링크로 입장 시도', '새 QR·링크로 다시 입장')
    'A05' = @('접속', '참고', '입장 기록이 없어 다시 입장해야 했음', '다시 입장하면 됨')
    'A06' = @('접속', '주의', '인터넷 주소(https)나 학교망이 아닌 주소로 화면을 엶', '선생님께 받은 http://학교망 주소:8080 링크로 열기')
    'A07' = @('접속', '참고', '응답 전에 상대 기기가 연결을 끊음(화면 닫기·새로고침·와이파이 끊김)', '가끔은 정상. 많으면(1분 수십 건) 와이파이 품질 확인')
    'A08' = @('접속', '주의', '휴대폰이 8초 넘게 서버 응답을 받지 못함', '서버 컴퓨터 진단하기 실행(P15 확인), 와이파이 신호 확인')
}

function Diag-Now { (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }

# 진행 기록 한 줄 남기기(1MB가 넘으면 이전 기록으로 돌림)
function Diag-Log([string]$src, [string]$step, [string]$result, [string]$code, [string]$msg) {
    if (-not $script:DiagDirPath) { return }
    try {
        $f = Join-Path $script:DiagDirPath '진행기록.txt'
        if ((Test-Path $f) -and ((Get-Item $f).Length -gt 1MB)) { Move-Item $f (Join-Path $script:DiagDirPath '진행기록_이전.txt') -Force }
        $line = (Diag-Now) + ' | ' + $src + ' | ' + $step + ' | ' + $result + ' | ' + $(if ($code) { $code } else { '-' }) + ' | ' + ($msg -replace '[\r\n]+', ' ')
        [IO.File]::AppendAllText($f, $line + "`r`n", [Text.Encoding]::UTF8)
    } catch {}
}

# 마지막 진행 단계 저장(덮어쓰기) — 중간에 멈추면 어디서 멈췄는지 남음
function Diag-Progress([string]$src, [string]$step, [string]$state) {
    if (-not $script:DiagDirPath) { return }
    try {
        $f = Join-Path $script:DiagDirPath ('마지막진행_' + $src + '.txt')
        [IO.File]::WriteAllText($f, ((Diag-Now) + ' | ' + $step + ' | ' + $state + ' | v' + $DiagVersion), [Text.Encoding]::UTF8)
        Diag-Log $src $step $state '' ''
    } catch {}
}

# ---------- 점검 ----------
function Diag-PrivateIPs {
    try {
        return @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.IPAddress -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)' } |
            ForEach-Object { [pscustomobject]@{ ip = [string]$_.IPAddress; alias = [string]$_.InterfaceAlias; kind = $(if ($_.InterfaceAlias -match 'Wi-?Fi|무선|WLAN') { '와이파이' } else { '유선' }); dhcp = ([string]$_.PrefixOrigin -eq 'Dhcp') } })
    } catch {
        # Get-NetIPAddress가 막힌 PC: .NET으로 대신
        $list = @()
        try {
            foreach ($ni in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
                if ($ni.OperationalStatus -ne 'Up') { continue }
                foreach ($ua in $ni.GetIPProperties().UnicastAddresses) {
                    $a = $ua.Address.ToString()
                    if ($a -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)') {
                        $list += [pscustomobject]@{ ip = $a; alias = $ni.Name; kind = $(if ($ni.NetworkInterfaceType -eq 'Wireless80211') { '와이파이' } else { '유선' }); dhcp = $false }
                    }
                }
            }
        } catch {}
        return $list
    }
}

function Diag-Http([string]$url) {
    # 학교 PC의 프록시 설정을 타지 않도록 직접 연결로 확인
    try {
        $rq = [Net.HttpWebRequest]::Create($url)
        $rq.Proxy = $null; $rq.Timeout = 4000; $rq.ReadWriteTimeout = 4000
        $rs = $rq.GetResponse(); $c = [int]$rs.StatusCode; $rs.Close(); return $c
    } catch [Net.WebException] {
        try { if ($_.Exception.Response) { $c = [int]$_.Exception.Response.StatusCode; $_.Exception.Response.Close(); return $c } } catch {}
        return 0
    } catch { return 0 }
}

# 모든 점검을 돌려 결과 목록을 돌려줌: @{ code; hit($true면 해당 문제 있음); detail }
function Diag-Checks([string]$root) {
    function Add-R($c, $hit, $d) { $script:__r += , @{ code = $c; hit = [bool]$hit; detail = [string]$d } }
    $script:__r = @()

    # 컴퓨터
    Add-R 'P02' ($root -match '\\AppData\\Local\\Temp\\' -or $root -match '\.zip') ('프로그램 위치: ' + $root)
    $miss = @('server.ps1', 'setup.ps1', 'diag.ps1', 'public/index.html', 'public/app.js') | Where-Object { -not (Test-Path (Join-Path $root ($_ -replace '/', [IO.Path]::DirectorySeparatorChar))) }
    Add-R 'P04' (@($miss).Count -gt 0) ('빠진 파일: ' + $(if (@($miss).Count) { $miss -join ', ' } else { '없음' }))
    Add-R 'P05' (-not $script:DiagDirPath -or $script:DiagDirPath -notmatch 'ProgramData') ('기록 위치: ' + $script:DiagDirPath)
    Add-R 'P12' ($PSVersionTable.PSVersion.Major -lt 5) ('PowerShell ' + $PSVersionTable.PSVersion.ToString())

    $srv = @()
    try { $srv = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction Stop | Where-Object { $_.CommandLine -match 'server\.ps1' -and $_.ProcessId -ne $PID }) } catch {}
    $local = Diag-Http ("http://localhost:" + $DiagPort + "/api/info")
    $ours = $false
    if ($local -eq 200) { $ours = $true }
    Add-R 'P10' ($local -eq 0) ('http://localhost:' + $DiagPort + ' 응답 ' + $(if ($local) { $local } else { '없음' }) + ', 서버 창 ' + $srv.Count + '개')
    Add-R 'P07' ($srv.Count -gt 1) ('서버 창 ' + $srv.Count + '개')
    $listen = $null
    try { $listen = @(Get-NetTCPConnection -LocalPort $DiagPort -State Listen -ErrorAction Stop) } catch {}
    Add-R 'P06' ($listen -and @($listen).Count -gt 0 -and -not $ours -and $local -ne 403) ('8080 대기 ' + @($listen).Count + '건, 비상호출 응답 ' + $ours)

    $acl = ''
    try { $acl = (netsh http show urlacl "url=http://+:$DiagPort/" 2>&1 | Out-String) } catch {}
    Add-R 'P08' ($acl -notmatch [string]$DiagPort) ('urlacl: ' + $(if ($acl -match [string]$DiagPort) { '있음' } else { '없음' }))
    $fw = $null
    try { $fw = Get-NetFirewallRule -DisplayName '특수학급 비상호출 8080' -ErrorAction Stop } catch {}
    if (-not $fw) {
        try { $t = (netsh advfirewall firewall show rule "name=특수학급 비상호출 8080" 2>&1 | Out-String); if ($t -match '8080') { $fw = 'netsh' } } catch {}
    }
    Add-R 'P09' (-not $fw) ('방화벽 규칙: ' + $(if ($fw) { '있음' } else { '없음' }))

    $sleepAc = $null
    try {
        $q = (powercfg /query SCHEME_CURRENT SUB_SLEEP STANDBYIDLE 2>&1 | Out-String)
        $m = [regex]::Matches($q, '0x([0-9a-fA-F]{8})')
        if ($m.Count -ge 2) { $sleepAc = [Convert]::ToInt32($m[$m.Count - 2].Groups[1].Value, 16) }
    } catch {}
    Add-R 'P11' ($sleepAc -and $sleepAc -gt 0) ('전원 연결 시 절전까지 ' + $(if ($null -eq $sleepAc) { '확인 못 함' } elseif ($sleepAc -eq 0) { '안 함' } else { [string]([int]($sleepAc / 60)) + '분' }))

    # 전산망
    $ips = @(Diag-PrivateIPs)
    Add-R 'N01' ($ips.Count -eq 0) ('학교망 주소: ' + $(if ($ips.Count) { ($ips | ForEach-Object { $_.kind + ' ' + $_.ip }) -join ', ' } else { '없음' }))
    Add-R 'N02' ($ips.Count -gt 0 -and -not ($ips | Where-Object { $_.kind -eq '와이파이' })) '유선만 있음 여부'
    $prof = ''
    try { $prof = (@(Get-NetConnectionProfile -ErrorAction Stop) | ForEach-Object { [string]$_.NetworkCategory }) -join ',' } catch {}
    Add-R 'N03' ($prof -match 'Public') ('네트워크 종류: ' + $(if ($prof) { $prof } else { '확인 못 함' }))
    $gw = $null
    try { $gw = @(Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway }) } catch { $gw = 'skip' }
    Add-R 'N04' ($gw -ne 'skip' -and @($gw).Count -eq 0 -and $ips.Count -gt 0) ('기본 게이트웨이: ' + $(if ($gw -eq 'skip') { '확인 못 함' } elseif (@($gw).Count) { '있음' } else { '없음' }))
    Add-R 'N05' (@($ips | Where-Object { $_.dhcp }).Count -gt 0) ('자동 할당 주소: ' + ((@($ips | Where-Object { $_.dhcp }) | ForEach-Object { $_.ip }) -join ', '))
    $lastFile = if ($script:DiagDirPath) { Join-Path $script:DiagDirPath '지난주소.txt' } else { $null }
    $prev = if ($lastFile -and (Test-Path $lastFile)) { (Get-Content $lastFile -Raw -Encoding UTF8).Trim() } else { '' }
    $nowIps = (($ips | ForEach-Object { $_.ip }) | Sort-Object) -join ','
    Add-R 'N06' ($prev -and $nowIps -and $prev -ne $nowIps) ('지난번 ' + $(if ($prev) { $prev } else { '기록 없음' }) + ' / 지금 ' + $nowIps)

    # 접속(이 컴퓨터에서 자기 주소로)
    $selfFail = @()
    if ($local -ne 0) {
        foreach ($i in $ips) { $c = Diag-Http ("http://" + $i.ip + ":" + $DiagPort + "/"); if ($c -ne 200) { $selfFail += ($i.ip + '(' + $c + ')') } }
    }
    Add-R 'A01' ($selfFail.Count -gt 0) ('자기 주소로 열기 실패: ' + $(if ($selfFail.Count) { $selfFail -join ', ' } else { '없음' }))

    # 접속(서버 진행 기록에서 최근 24시간 집계)
    $since = (Get-Date).AddHours(-24)
    $cnt = @{ A02 = 0; A03 = 0; A04 = 0; A05 = 0; A06 = 0; A07 = 0; A08 = 0; P13 = 0; P15 = 0 }
    if ($script:DiagDirPath) {
        foreach ($fn in @('진행기록_이전.txt', '진행기록.txt')) {
            $f = Join-Path $script:DiagDirPath $fn
            if (-not (Test-Path $f)) { continue }
            foreach ($ln in (Get-Content $f -Encoding UTF8 -ErrorAction SilentlyContinue)) {
                $p = $ln -split ' \| '
                if ($p.Count -lt 5) { continue }
                $t = [datetime]::MinValue; [void][datetime]::TryParse($p[0], [ref]$t)
                if ($t -lt $since) { continue }
                $n = 1; if ($p.Count -ge 6 -and $p[5] -match '×(\d+)') { $n = [int]$Matches[1] }
                if ($cnt.ContainsKey($p[4])) { $cnt[$p[4]] += $n }
            }
        }
    }
    Add-R 'A02' ($cnt.A02 -gt 0) ('최근 24시간 학교망 밖 접속 거부 ' + $cnt.A02 + '건')
    Add-R 'A03' ($cnt.A03 -gt 0) ('최근 24시간 휴대폰이 서버에 닿지 못한 기록 ' + $cnt.A03 + '건(다시 연결된 뒤 휴대폰이 올려 준 것)')
    Add-R 'A04' ($cnt.A04 -gt 0) ('최근 24시간 학교 코드 틀림 ' + $cnt.A04 + '건')
    Add-R 'A05' ($cnt.A05 -gt 0) ('최근 24시간 다시 입장 필요 ' + $cnt.A05 + '건')
    Add-R 'A06' ($cnt.A06 -gt 0) ('최근 24시간 학교망 밖 주소로 화면을 연 기록 ' + $cnt.A06 + '건')
    Add-R 'A07' ($cnt.A07 -ge 100) ('최근 24시간 응답 전 연결 끊김 ' + $cnt.A07 + '건(100건 이상이면 표시)')
    Add-R 'A08' ($cnt.A08 -gt 0) ('최근 24시간 휴대폰 응답 지연(8초 넘음) ' + $cnt.A08 + '건')
    Add-R 'P13' ($cnt.P13 -gt 0) ('최근 24시간 서버 처리 오류 ' + $cnt.P13 + '건')
    Add-R 'P15' ($cnt.P15 -gt 0) ('최근 24시간 느린 응답 ' + $cnt.P15 + '건')
    return $script:__r
}

# ---------- 진단 기록 파일 ----------
function Diag-Verdict($codes) {
    $err = @($codes | Where-Object { $DiagCodes[$_][1] -eq '오류' })
    $warn = @($codes | Where-Object { $DiagCodes[$_][1] -eq '주의' })
    if (-not $err.Count) {
        if (-not $warn.Count) { return '오류 없음 — 컴퓨터·전산망·접속 모두 정상으로 보입니다' }
        $aw = @($warn | Where-Object { $_ -like 'A*' }); $ow = @($warn | Where-Object { $_ -notlike 'A*' })
        $tail = if ($ow.Count) { ' / 그 밖의 주의: ' + (($ow | ForEach-Object { $_ + '(' + $DiagCodes[$_][0] + ') ' + $DiagCodes[$_][2] }) -join ' / ') } else { '' }
        if ($aw.Count) { return '접속 문제(서버 컴퓨터·전산망은 오류 없음) — ' + (($aw | ForEach-Object { $_ + ' ' + $DiagCodes[$_][2] }) -join ' / ') + $tail }
        return '오류 없음(작동 가능) — 주의할 것: ' + (($ow | ForEach-Object { $_ + '(' + $DiagCodes[$_][0] + ') ' + $DiagCodes[$_][2] }) -join ' / ')
    }
    $cats = @($err | ForEach-Object { $DiagCodes[$_][0] } | Select-Object -Unique)
    $order = @(@('컴퓨터', '전산망', '접속') | Where-Object { $cats -contains $_ })
    $head = $order[0] + ' 문제'
    if ($order.Count -gt 1) { $head += '(함께: ' + (($order | Select-Object -Skip 1) -join ', ') + ' 문제)' }
    return ($head + ' — ' + (($err | ForEach-Object { $_ + ' ' + $DiagCodes[$_][2] }) -join ' / '))
}

function Diag-Report([string]$src, [string]$reason, [string]$root, [string[]]$extraCodes) {
    $checks = @(Diag-Checks $root)
    $hits = @($checks | Where-Object { $_.hit } | ForEach-Object { $_.code })
    foreach ($c in @($extraCodes)) { if ($c -and $hits -notcontains $c) { $hits += $c } }
    $hits = @($hits | Sort-Object { @($DiagCodes.Keys).IndexOf($_) })
    $e = @($hits | Where-Object { $DiagCodes[$_][1] -eq '오류' }); $w = @($hits | Where-Object { $DiagCodes[$_][1] -eq '주의' }); $i = @($hits | Where-Object { $DiagCodes[$_][1] -eq '참고' })
    $codeLine = 'SCC74-E:' + $(if ($e.Count) { $e -join '.' } else { '0' }) + '-W:' + $(if ($w.Count) { $w -join '.' } else { '0' }) + '-I:' + $(if ($i.Count) { $i -join '.' } else { '0' })
    $verdict = Diag-Verdict $hits
    $sb = New-Object Text.StringBuilder
    function L([string]$t) { [void]$sb.AppendLine($t) }
    L '===== 특수학급 비상호출 진단 기록 ====='
    L ('만든 시각: ' + (Diag-Now) + '   만든 곳: ' + $src + '   판: v' + $DiagVersion)
    L ('까닭: ' + $reason)
    L ''
    L ('진단 코드: ' + $codeLine)
    L ('판정: ' + $verdict)
    L '  (코드 첫 글자 P=컴퓨터 문제, N=전산망 문제, A=접속 문제 / E=오류, W=주의, I=참고)'
    L ''
    L '--- 해당하는 문제와 조치 ---'
    if (-not $hits.Count) { L '  없음' }
    foreach ($c in $hits) { $d = $DiagCodes[$c]; L ('  ' + $c + ' [' + $d[0] + '·' + $d[1] + '] ' + $d[2] + ' → ' + $d[3]) }
    L ''
    L '--- 점검표(전체) ---'
    foreach ($ck in $checks) { L ('  ' + $(if ($ck.hit) { '[해당]' } else { '[정상]' }) + ' ' + $ck.code + ' ' + $DiagCodes[$ck.code][2] + ' | ' + $ck.detail) }
    L ''
    L '--- 컴퓨터 정보 ---'
    try { $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; L ('  Windows: ' + $os.Caption + ' ' + $os.Version) } catch { L ('  Windows: ' + [Environment]::OSVersion.VersionString) }
    L ('  PowerShell: ' + $PSVersionTable.PSVersion.ToString() + '   관리자 실행: ' + $(try { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { '확인 못 함' }))
    L ('  프로그램 위치: ' + $root)
    L ('  기록 위치: ' + $script:DiagDirPath)
    L ''
    if ($script:DiagDirPath) {
        foreach ($s in @('설치', '서버')) {
            $f = Join-Path $script:DiagDirPath ('마지막진행_' + $s + '.txt')
            if (Test-Path $f) { L ('--- 마지막 진행(' + $s + '): ' + (Get-Content $f -Raw -Encoding UTF8).Trim()) }
        }
        $f = Join-Path $script:DiagDirPath '진행기록.txt'
        if (Test-Path $f) {
            L ''
            L '--- 최근 진행 기록(최대 80줄) ---'
            foreach ($ln in @(Get-Content $f -Encoding UTF8 -Tail 80)) { L ('  ' + $ln) }
        }
    }
    L ''
    L '===== 이 파일을 그대로 보내 주시면 됩니다 ====='
    $text = $sb.ToString()
    $name = '비상호출_진단기록_' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.txt'
    $saved = @()
    $desk = $null
    try { $desk = [Environment]::GetFolderPath('Desktop') } catch {}
    foreach ($d in @($desk, $script:DiagDirPath, $root)) {
        if (-not $d) { continue }
        try { [IO.File]::WriteAllText((Join-Path $d $name), $text, (New-Object Text.UTF8Encoding($true))); $saved += (Join-Path $d $name); if ($saved.Count -ge 2) { break } } catch {}
    }
    Diag-Log $src '진단 기록' '저장' ($hits -join '.') ($codeLine + ' ' + $verdict)
    return [pscustomobject]@{ Path = $(if ($saved.Count) { $saved[0] } else { $null }); Code = $codeLine; Verdict = $verdict; Hits = $hits }
}
