# 특수학급 비상호출 중계 서버 v7.5 (Windows 기본 PowerShell 사용, 별도 설치 없음)
# 학교 내부망(10., 192.168., 172.16~31.)에서 온 요청만 받습니다.
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$PublicDir = Join-Path $Root 'public'
$DataFile = Join-Path $Root 'schools.json'
$Port = 8080
$CallTtlMs = 10 * 60 * 1000

$Sessions = @{}
$Calls = @{}
# v7.3: PowerShell이 시작됐다는 표시(시작 파일이 이 표시가 없으면 P03 진단 기록을 남김)
if ($env:SCC_RUNID -and $env:TEMP) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP ('scc_run_' + $env:SCC_RUNID + '.txt')), 'server') } catch {} }
# v7.3: 진단 기록 — 진행 자동 저장, 접속 문제 집계, 실패 시 진단 기록 파일
$DiagOk = $false
try { . (Join-Path $Root 'diag.ps1'); $DiagOk = $true } catch { Write-Host '진단 도구(diag.ps1)를 읽지 못했습니다. 진단 기록 없이 계속합니다.' }
function SLog([string]$step, [string]$result, [string]$code, [string]$msg) { if ($DiagOk) { Diag-Log '서버' $step $result $code $msg } }
function SStep([string]$step, [string]$state) { if ($DiagOk) { Diag-Progress '서버' $step $state } }
# 같은 문제가 계속 반복될 때 기록이 넘치지 않게 1분마다 묶어서 남김
$DiagCount = @{}
$script:DiagFlushAt = 0
function Diag-Count([string]$code, [string]$key, [string]$msg) {
    $k = $code + '|' + $key
    if ($DiagCount.ContainsKey($k)) { $DiagCount[$k].n++ } else { $DiagCount[$k] = @{ code = $code; key = $key; msg = $msg; n = 1 } }
}
function Diag-Flush([bool]$force) {
    $now = Now-Ms
    if (-not $force -and $now -lt $script:DiagFlushAt) { return }
    $script:DiagFlushAt = $now + 60000
    foreach ($v in @($DiagCount.Values)) { SLog '접속' '집계' $v.code ($v.msg + ' · ' + $v.key + ' · ×' + $v.n) }
    $DiagCount.Clear()
}
$script:BeatAt = 0
$script:GoneMin = 0; $script:SlowMin = 0; $script:ErrMin = 0; $script:LastErrMsg = ''
$script:ConsoleAt = 0
# 화면에는 1분에 한 번만 요약해서 보여 줌(자세한 것은 진단 기록에)
function Console-Summary {
    $now = Now-Ms
    if ($now -lt $script:ConsoleAt) { return }
    $script:ConsoleAt = $now + 60000
    if ($script:GoneMin -or $script:SlowMin -or $script:ErrMin) {
        $parts = @()
        if ($script:GoneMin) { $parts += ('응답 전에 끊긴 연결 ' + $script:GoneMin + '건(A07, 보통 문제없음)') }
        if ($script:SlowMin) { $parts += ('느린 응답 ' + $script:SlowMin + '건(P15)') }
        if ($script:ErrMin) { $parts += ('처리 오류 ' + $script:ErrMin + '건(P13: ' + $script:LastErrMsg + ')') }
        Write-Host ((Get-Date).ToString('HH:mm') + ' 최근 1분: ' + ($parts -join ', ') + ' — 진단 기록에 남겼습니다')
        $script:GoneMin = 0; $script:SlowMin = 0; $script:ErrMin = 0
    }
}
# v7.2: 입장 기기·우리 반 연결은 프로그램 폴더 밖(모든 사용자 공용 폴더)에 저장
#  → 바탕화면의 [비상호출] 폴더를 지우고 다시 설치해도 휴대폰이 다시 입장할 필요 없음
function Test-Writable([string]$dir) {
    try {
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null }
        $t = Join-Path $dir ('.w' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        [IO.File]::WriteAllText($t, 'ok'); Remove-Item $t -Force; return $true
    } catch { return $false }
}
$DataDir = $null
foreach ($cand in @($(if ($env:ProgramData) { Join-Path $env:ProgramData '특수학급비상호출' }), $(if ($env:APPDATA) { Join-Path $env:APPDATA '특수학급비상호출' }), $Root)) {
    if ($cand -and (Test-Writable $cand)) { $DataDir = $cand; break }
}
if (-not $DataDir) { $DataDir = $Root }
SStep '서버 시작' ('진행 · 기록 위치 ' + $DataDir)
if ($DataDir -eq $Root) { SLog '서버 시작' '주의' 'P05' '공용·사용자 폴더에 쓸 수 없어 프로그램 폴더에 기록' }
$SessionFile = Join-Path $DataDir 'sessions.json'
$LinkFile = Join-Path $DataDir 'links.json'
# 예전 판이 프로그램 폴더에 남긴 기록이 있으면 한 번 옮겨 옴
foreach ($n in @('sessions.json', 'links.json')) {
    $old = Join-Path $Root $n; $new = Join-Path $DataDir $n
    if ($DataDir -ne $Root -and (Test-Path $old) -and -not (Test-Path $new)) { try { Copy-Item $old $new -ErrorAction Stop } catch {} }
}
$Links = New-Object 'System.Collections.Generic.HashSet[string]'
$OnlineMs = 60 * 1000              # 이 시간 안에 신호가 있으면 「연결됨」
$ListMs = 12 * 60 * 60 * 1000      # 우리 반 연결 목록에 보이는 기간(마지막 신호 뒤 12시간)

function New-Id { [guid]::NewGuid().ToString('N').Substring(0, 10) }
function To-Hash($o) { $h = @{}; foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = $p.Value }; return $h }

# 입장한 기기 목록 불러오기 (서버를 다시 켜도 다시 입장할 필요 없음)
if (Test-Path $SessionFile) {
    try {
        $parsed = Get-Content -Path $SessionFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($o in $parsed) { if ($o.token) { $h = To-Hash $o; if (-not $h.id) { $h.id = New-Id }; $h.Remove('approved'); $Sessions[[string]$h.token] = $h } }
    } catch {}
}
# 우리 반 연결(두 기기 짝) 불러오기
if (Test-Path $LinkFile) {
    try { foreach ($p in @(Get-Content -Path $LinkFile -Raw -Encoding UTF8 | ConvertFrom-Json)) { if ($p) { [void]$Links.Add([string]$p) } } } catch {}
}
function Save-Links {
    try { [IO.File]::WriteAllText($LinkFile, (ConvertTo-Json -InputObject @($Links) -Compress), [Text.Encoding]::UTF8) } catch {}
}
function Pair-Key([string]$a, [string]$b) { if ([string]::CompareOrdinal($a, $b) -lt 0) { return $a + '|' + $b } else { return $b + '|' + $a } }
function Is-Linked([string]$a, [string]$b) { return $Links.Contains((Pair-Key $a $b)) }
# 교실 이름 비교: 띄어쓰기·대소문자 차이는 같은 교실
function Room-Key([string]$r) { return (($r -replace '\s+', '').ToLowerInvariant()) }
function Same-Class($s1, $s2) {
    if ((Room-Key $s1.room) -eq (Room-Key $s2.room)) { return $true }
    return (Is-Linked ([string]$s1.id) ([string]$s2.id))
}
function Find-ById([string]$id) { foreach ($x in $Sessions.Values) { if ([string]$x.id -eq $id) { return $x } }; return $null }

function Save-Sessions {
    try {
        $json = ConvertTo-Json -InputObject @($Sessions.Values) -Depth 4
        [IO.File]::WriteAllText($SessionFile, $json, [Text.Encoding]::UTF8)
    } catch {}
}

function Is-Local([string]$ip) { return ($ip -eq '127.0.0.1' -or $ip -eq '::1') }

function Device-Kind([string]$hint, [string]$ua) {
    if ($hint -in @('컴퓨터', '휴대폰', '태블릿')) { return $hint }
    if ($ua -match 'iPad|Tablet|SM-T|Android(?!.*Mobile)') { return '태블릿' }
    if ($ua -match 'Mobi|iPhone|Android') { return '휴대폰' }
    return '컴퓨터'
}

function Now-Ms { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }

function Clean($value, [int]$max) {
    $t = ([string]$value).Trim()
    if ($t.Length -gt $max) { $t = $t.Substring(0, $max) }
    return $t
}

function Get-Schools {
    if (-not (Test-Path $DataFile)) { return @() }
    $raw = Get-Content -Path $DataFile -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    $obj = $raw | ConvertFrom-Json
    return @($obj.schools)
}

function Is-Private([string]$ip) {
    if ($ip -eq '127.0.0.1' -or $ip -eq '::1') { return $true }
    if ($ip -match '^10\.') { return $true }
    if ($ip -match '^192\.168\.') { return $true }
    if ($ip -match '^172\.(1[6-9]|2\d|3[01])\.') { return $true }
    return $false
}

# v7.4: 상대 기기가 응답을 받기 전에 연결을 끊은 경우(Windows 오류 64 「지정된 네트워크 이름을 더 이상 사용할 수 없습니다」)
#  → 서버 오류가 아니므로 화면에 한 줄씩 찍지 않고 A07로 1분마다 묶어 기록
function Is-ClientGone($ex) {
    $e = $ex
    while ($e) {
        if ($e -is [Net.HttpListenerException] -or $e -is [IO.IOException] -or $e -is [Net.Sockets.SocketException] -or $e -is [ObjectDisposedException]) { return $true }
        $e = $e.InnerException
    }
    return $false
}
$script:CurIp = ''; $script:CurPath = ''
function Send-Bytes($res, [int]$status, [byte[]]$bytes, [string]$type) {
    try {
        $res.StatusCode = $status
        $res.ContentType = $type
        $res.Headers['Cache-Control'] = 'no-cache'
        $res.ContentLength64 = $bytes.Length
        $res.OutputStream.Write($bytes, 0, $bytes.Length)
        $res.OutputStream.Close()
    } catch {
        if (Is-ClientGone $_.Exception) {
            Diag-Count 'A07' ($script:CurIp + ' ' + $script:CurPath) '응답 전에 상대 기기가 연결을 끊음'
            $script:GoneMin++
            try { $res.Abort() } catch {}
        } else { throw }
    }
}

function Send-Json($res, [int]$status, $obj) {
    $json = $obj | ConvertTo-Json -Depth 6 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    Send-Bytes $res $status $bytes 'application/json; charset=utf-8'
}

function Read-Body($req) {
    $reader = New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)
    $text = $reader.ReadToEnd()
    $reader.Close()
    if ([string]::IsNullOrWhiteSpace($text)) { return New-Object psobject }
    return ($text | ConvertFrom-Json)
}

function Get-Session([string]$token) {
    if (-not $token) { return $null }
    if ($Sessions.ContainsKey($token)) { return $Sessions[$token] }
    return $null
}

function Public-Call($c) {
    return @{ id = $c.id; room = $c.room; by = $c.by; byId = $c.byId; role = $c.role; at = $c.at; drill = $c.drill; scope = $c.scope; ackedCount = $c.acked.Count }
}

# 같은 학교에 들어와 있는 다른 기기 목록과 나와 연결된 기기
function Member-View($s) {
    $now = Now-Ms
    $list = @(); $mine = @()
    foreach ($m in $Sessions.Values) {
        if ($m.token -eq $s.token -or $m.schoolCode -ne $s.schoolCode) { continue }
        if (($now - [long]$m.lastSeen) -gt $ListMs) { continue }
        $list += @{ id = [string]$m.id; name = $m.name; role = $m.role; room = $m.room; device = $m.device; online = (($now - [long]$m.lastSeen) -le $OnlineMs) }
        if (Is-Linked ([string]$s.id) ([string]$m.id)) { $mine += [string]$m.id }
    }
    $list = @($list | Sort-Object { $_.room }, { $_.name })
    return @{ members = $list; links = $mine }
}

# v7.5: 학교별 「들어와 있는 사람 목록」을 한 번 만들어 두고 다시 씀(휴대폰 수십 대가 1.5초마다 물어도 서버가 버티도록)
#  - 입장·나가기·반 연결이 바뀌면 바로 다시 만들고, 연결됨 표시는 5초마다 확인
#  - 휴대폰은 자기가 가진 목록 판(mv)을 보내고, 판이 같으면 목록을 다시 받지 않음
$SchoolView = @{}
$script:ViewVer = 0
function Mark-Dirty([string]$code) { if ($code -and $SchoolView.ContainsKey($code)) { $SchoolView.Remove($code) } }
function School-View([string]$code) {
    $now = Now-Ms
    $v = $SchoolView[$code]
    if ($v -and ($now - [long]$v.at) -lt 5000) { return $v }
    $mem = New-Object System.Collections.ArrayList
    $sb = New-Object Text.StringBuilder
    foreach ($m in $Sessions.Values) {
        if ($m.schoolCode -ne $code) { continue }
        $age = $now - [long]$m.lastSeen
        if ($age -gt $ListMs) { continue }
        [void]$mem.Add($m)
        [void]$sb.Append([string]$m.id).Append($(if ($age -le $OnlineMs) { '1' } else { '0' })).Append(',')
    }
    $key = $sb.ToString()
    if ($v -and $v.key -eq $key) { $v.at = $now; return $v }
    $ids = New-Object 'System.Collections.Generic.HashSet[string]'
    $list = foreach ($m in $mem) {
        [void]$ids.Add([string]$m.id)
        @{ id = [string]$m.id; name = $m.name; role = $m.role; room = $m.room; device = $m.device; online = (($now - [long]$m.lastSeen) -le $OnlineMs) }
    }
    $list = @($list | Sort-Object { $_.room }, { $_.name })
    $pairs = @($Links | Where-Object { $pp = $_.Split('|'); $ids.Contains($pp[0]) -and $ids.Contains($pp[1]) })
    $script:ViewVer++
    $json = ConvertTo-Json -InputObject @{ members = $list; pairs = $pairs } -Depth 4 -Compress
    $v = @{ ver = [string]$script:ViewVer; json = $json; at = $now; key = $key }
    $SchoolView[$code] = $v
    return $v
}

# v7.2: 화면 파일을 시작할 때 미리 읽어 둠 → 서버가 켜진 채 폴더가 지워져도 새로 들어오는 사람에게 화면을 보여 줌
$StaticCache = @{}
try {
    $pubBase = [IO.Path]::GetFullPath($PublicDir)
    foreach ($f in @(Get-ChildItem -Path $PublicDir -File -Recurse -ErrorAction Stop)) {
        $relKey = $f.FullName.Substring($pubBase.Length).TrimStart('\', '/').Replace('\', '/').ToLowerInvariant()
        $StaticCache[$relKey] = [IO.File]::ReadAllBytes($f.FullName)
    }
} catch {}

function Serve-Static($res, [string]$urlPath) {
    $rel = if ($urlPath -eq '/') { 'index.html' } else { [Uri]::UnescapeDataString($urlPath.TrimStart('/')) }
    $key = $rel.Replace('\', '/').ToLowerInvariant()
    if ($StaticCache.ContainsKey($key)) {
        $ext0 = [IO.Path]::GetExtension($key)
        $types0 = @{ '.html' = 'text/html; charset=utf-8'; '.js' = 'application/javascript; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.txt' = 'text/plain; charset=utf-8' }
        $t0 = $types0[$ext0]; if (-not $t0) { $t0 = 'application/octet-stream' }
        Send-Bytes $res 200 $StaticCache[$key] $t0
        return
    }
    $full = [IO.Path]::GetFullPath((Join-Path $PublicDir $rel))
    $base = [IO.Path]::GetFullPath($PublicDir).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    if (-not $full.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { Send-Json $res 400 @{ error = '잘못된 요청입니다.' }; return }
    if (-not (Test-Path $full -PathType Leaf)) { Send-Json $res 404 @{ error = '없는 파일입니다.' }; return }
    $ext = [IO.Path]::GetExtension($full).ToLower()
    $types = @{
        '.html' = 'text/html; charset=utf-8'; '.js' = 'application/javascript; charset=utf-8';
        '.css' = 'text/css; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.txt' = 'text/plain; charset=utf-8'
    }
    $type = $types[$ext]
    if (-not $type) { $type = 'application/octet-stream' }
    Send-Bytes $res 200 ([IO.File]::ReadAllBytes($full)) $type
}

function Handle($ctx) {
    $req = $ctx.Request
    $res = $ctx.Response
    $ip = ([string]$req.RemoteEndPoint.Address.IPAddressToString) -replace '^::ffff:', ''
    $script:CurIp = $ip; $script:CurPath = [string]$req.Url.AbsolutePath
    # 학교망(사설 주소) 밖에서 온 요청은 모두 거부. 외부 접속 통로는 없음(v7)
    if (-not (Is-Private $ip)) {
        Diag-Count 'A02' $ip '학교망 밖 주소 접속 거부'
        Send-Json $res 403 @{ error = '학교 와이파이(학교망)에서만 접속할 수 있습니다.'; code = 'A02' }
        return
    }
    $method = $req.HttpMethod
    $path = $req.Url.AbsolutePath

    if ($method -eq 'GET' -and -not $path.StartsWith('/api/')) {
        Serve-Static $res $path
        return
    }

    # 링크 나누기 화면용 정보: 중계 컴퓨터 자신에게만
    if ($method -eq 'GET' -and $path -eq '/api/info') {
        if (-not (Is-Local $ip)) { Send-Json $res 403 @{ error = '중계 컴퓨터에서만 열립니다.' }; return }
        $sch = @(Get-Schools | ForEach-Object { @{ name = [string]$_.name; code = [string]$_.code } })
        Send-Json $res 200 @{ port = $Port; schools = $sch; links = $script:NetLinks }
        return
    }

    if ($method -eq 'POST' -and $path -eq '/api/join') {
        $b = Read-Body $req
        $code = (Clean $b.schoolCode 12).ToUpper()
        $school = Get-Schools | Where-Object { $_.code -eq $code } | Select-Object -First 1
        if (-not $school) { Diag-Count 'A04' $ip '학교 코드 틀림'; Send-Json $res 403 @{ error = '학교 코드가 맞지 않습니다. 새 QR·링크로 다시 들어오세요.'; code = 'A04' }; return }
        $name = Clean $b.name 20
        $room = Clean $b.room 30
        $role = Clean $b.role 20
        if (-not $name -or -not $room) { Send-Json $res 400 @{ error = '이름과 교실을 입력하세요.' }; return }
        $token = [guid]::NewGuid().ToString('N')
        $now = Now-Ms
        $s = @{ token = $token; id = (New-Id); schoolCode = $code; schoolName = [string]$school.name; name = $name; role = $role; room = $room;
            device = (Device-Kind (Clean $b.device 10) ([string]$req.UserAgent)); ip = $ip; joinedAt = $now; lastSeen = $now }
        $Sessions[$token] = $s
        Mark-Dirty $code
        Save-Sessions
        SLog '입장' '완료' '' ($s.device + ' · ' + $s.role + ' · ' + $ip)
        Send-Json $res 200 $s
        return
    }

    if ($method -eq 'GET' -and $path -eq '/api/state') {
        $s = Get-Session $req.QueryString['token']
        if (-not $s) { Diag-Count 'A05' $ip '입장 기록 없음'; Send-Json $res 401 @{ error = '다시 입장해 주세요.'; code = 'A05' }; return }
        $s.lastSeen = Now-Ms; $s.ip = $ip
        $call = $Calls[$s.schoolCode]
        if ($call -and ((Now-Ms) - [long]$call.at) -gt $CallTtlMs) { $Calls.Remove($s.schoolCode); $call = $null }
        $view = School-View $s.schoolCode
        $callJson = 'null'
        if ($call) {
            # [우리반 제외] 호출은 보낸 사람과 같은 반(같은 교실 이름 또는 연결)인 기기에 아예 보내지 않음
            $skip = $false
            if ($call.scope -eq 'others' -and [string]$call.byId -ne [string]$s.id) {
                $sender = Find-ById ([string]$call.byId)
                $probe = @{ id = [string]$call.byId; room = [string]$call.room }
                if ($sender) { $probe = $sender }
                $skip = Same-Class $probe $s
            }
            if (-not $skip) {
                # 호출 내용도 확인 수가 바뀔 때만 다시 만듦
                if (-not $call.json -or $call.jsonN -ne $call.acked.Count) { $call.json = ConvertTo-Json -InputObject (Public-Call $call) -Compress; $call.jsonN = $call.acked.Count }
                $callJson = $call.json
            }
        }
        $body = '{"call":' + $callJson + ',"mv":"' + $view.ver + '"'
        if ([string]$req.QueryString['mv'] -ne $view.ver) { $body += ',"view":' + $view.json }
        $body += '}'
        Send-Bytes $res 200 ([Text.Encoding]::UTF8.GetBytes($body)) 'application/json; charset=utf-8'
        return
    }

    if ($method -eq 'POST' -and $path -eq '/api/call') {
        $b = Read-Body $req
        $s = Get-Session ([string]$b.token)
        if (-not $s) { Send-Json $res 401 @{ error = '다시 입장해 주세요.' }; return }
        $scope = if ([string]$b.scope -eq 'others') { 'others' } else { 'all' }
        $call = @{
            id = [guid]::NewGuid().ToString('N').Substring(0, 12); room = $s.room; by = $s.name; byId = [string]$s.id;
            role = $s.role; at = Now-Ms; drill = [bool]$b.drill; scope = $scope; acked = @{}
        }
        $Calls[$s.schoolCode] = $call
        Send-Json $res 200 @{ ok = $true; id = $call.id }
        return
    }

    if ($method -eq 'POST' -and $path -eq '/api/ack') {
        $b = Read-Body $req
        $s = Get-Session ([string]$b.token)
        if (-not $s) { Send-Json $res 401 @{ error = '다시 입장해 주세요.' }; return }
        $call = $Calls[$s.schoolCode]
        if (-not $call -or $call.id -ne (Clean $b.callId 20)) { Send-Json $res 404 @{ error = '이미 끝난 호출입니다.' }; return }
        $call.acked[$s.name + ' / ' + $s.room] = Now-Ms
        Send-Json $res 200 @{ ok = $true; ackedCount = $call.acked.Count }
        return
    }

    # 우리 반 연결: 각자 화면에서 체크. 한쪽이 연결하면 양쪽 모두 연결
    if ($method -eq 'POST' -and $path -eq '/api/link') {
        $b = Read-Body $req
        $s = Get-Session ([string]$b.token)
        if (-not $s) { Send-Json $res 401 @{ error = '다시 입장해 주세요.' }; return }
        $t = Find-ById (Clean $b.target 20)
        if (-not $t -or $t.schoolCode -ne $s.schoolCode -or $t.token -eq $s.token) { Send-Json $res 404 @{ error = '그 기기를 찾지 못했습니다. 다시 열어 주세요.' }; return }
        $k = Pair-Key ([string]$s.id) ([string]$t.id)
        if ([bool]$b.on) { [void]$Links.Add($k) } else { [void]$Links.Remove($k) }
        Mark-Dirty $s.schoolCode
        Save-Links
        $out = Member-View $s; $out.ok = $true
        Send-Json $res 200 $out
        return
    }

    # 이 기기 나가기(관리자가 없으므로 각자 정리)
    if ($method -eq 'POST' -and $path -eq '/api/leave') {
        $b = Read-Body $req
        $s = Get-Session ([string]$b.token)
        if ($s) {
            $Sessions.Remove([string]$s.token)
            foreach ($k in @($Links)) { if ($k.Split('|') -contains [string]$s.id) { [void]$Links.Remove($k) } }
            Mark-Dirty $s.schoolCode
            Save-Sessions; Save-Links
        }
        Send-Json $res 200 @{ ok = $true }
        return
    }

    # v7.3: 휴대폰이 겪은 접속 문제(다시 연결된 뒤 올려 줌)
    if ($method -eq 'POST' -and $path -eq '/api/clientlog') {
        $b = Read-Body $req
        $kind = Device-Kind (Clean $b.device 10) ([string]$req.UserAgent)
        $n = 0
        foreach ($ev in @($b.events)) {
            if ($n -ge 50) { break }
            $c = Clean $ev.code 4
            if ($c -in @('A03', 'A05', 'A06', 'A02', 'A08')) { Diag-Count $c ('휴대폰 기록 · ' + $kind + ' · ' + $ip) (Clean $ev.msg 80); $n++ }
        }
        Send-Json $res 200 @{ ok = $true; got = $n }
        return
    }

    Send-Json $res 404 @{ error = '없는 주소입니다.' }
}

# 이전 판이 켜 둔 외부 접속 도구가 남아 있으면 끔(v7은 외부 접속을 쓰지 않음)
try {
    Get-Process cloudflared -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
} catch {}

# ---------- 시작 ----------
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://+:$Port/")
try {
    $listener.Start()
} catch {
    Write-Host ''
    Write-Host '서버를 시작하지 못했습니다.'
    Write-Host ('오류: ' + $_.Exception.Message)
    $startErr = $_.Exception.Message
    $sc = if ($startErr -match '충돌|conflict|사용 중|in use|183|32') { 'P07' } elseif ($startErr -match '액세스|denied|거부|5\b') { 'P08' } else { 'P10' }
    SLog '서버 시작' '실패' $sc $startErr
    if ($DiagOk) {
        $r = Diag-Report '서버' ('서버 시작 실패: ' + $startErr) $Root @($sc)
        Write-Host ('진단 코드: ' + $r.Code)
        Write-Host ('판정: ' + $r.Verdict)
        if ($r.Path) { Write-Host ('진단 기록 파일을 만들었습니다: ' + $r.Path + ' — 이 파일을 보내 주세요.') }
    }
    if ($_.Exception.Message -match '충돌|conflict|사용 중|in use|183|32') {
        Write-Host '이미 다른 [비상호출 서버] 창이 켜져 있습니다. 작업 표시줄에서 그 창을 찾아 쓰시거나, 닫고 다시 시작하세요.'
    } else {
        Write-Host '[비상호출] 폴더의 설치하기.bat을 한 번 실행한 뒤 다시 시도하세요.'
    }
    Read-Host 'Enter를 누르면 닫힙니다'
    exit 1
}

$nets = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)' } |
    Sort-Object { if ($_.InterfaceAlias -match 'Wi-?Fi|무선|WLAN') { 0 } else { 1 } })
$schools = Get-Schools
$NetLinks = @()
if ($nets.Count -eq 0) { SLog '서버 시작' '주의' 'N01' '학교망 주소 없음' }
if ($DiagOk -and $script:DiagDirPath) {
    $ipNow = (($nets | ForEach-Object { [string]$_.IPAddress }) | Sort-Object) -join ','
    $ipFile = Join-Path $script:DiagDirPath '지난주소.txt'
    $ipPrev = if (Test-Path $ipFile) { (Get-Content $ipFile -Raw -Encoding UTF8).Trim() } else { '' }
    if ($ipPrev -and $ipNow -and $ipPrev -ne $ipNow) { SLog '서버 시작' '주의' 'N06' ('주소가 바뀜: 지난번 ' + $ipPrev + ' → 지금 ' + $ipNow) }
    if ($ipNow) { try { [IO.File]::WriteAllText($ipFile, $ipNow, [Text.Encoding]::UTF8) } catch {} }
}
foreach ($n in $nets) {
    $kind = if ($n.InterfaceAlias -match 'Wi-?Fi|무선|WLAN') { '와이파이' } else { '유선' }
    $NetLinks += @{ kind = $kind; ip = [string]$n.IPAddress }
}

Write-Host ''
Write-Host '=== 비상호출 중계 서버가 시작되었습니다 (v7.5, 학교 와이파이 전용) ==='
Write-Host '이 창을 닫으면 호출이 멈춥니다. 수업이 있는 동안 열어 두십시오.'
Write-Host ''
if ($schools.Count -eq 0) {
    Write-Host '등록된 학교가 없습니다. [비상호출] 폴더의 설치하기.bat을 실행해 학교를 등록하세요.'
} elseif ($nets.Count -eq 0) {
    Write-Host '학교망 주소를 찾지 못했습니다. 이 컴퓨터의 랜선이나 와이파이 연결을 확인하세요.'
} else {
    Write-Host '선생님들께 아래 링크를 보내 주세요. 학교 와이파이에 연결된 휴대폰·태블릿·컴퓨터에서만 열립니다.'
    Write-Host ''
    foreach ($s in $schools) {
        foreach ($n in $NetLinks) { Write-Host ('[' + $s.name + '] (' + $n.kind + ') http://' + $n.ip + ':' + $Port + '/?code=' + $s.code) }
    }
    if ($nets.Count -gt 1) { Write-Host '주소가 여러 개면 휴대폰은 와이파이 주소를, 랜선 컴퓨터는 유선 주소를 쓰세요.' }
}
Write-Host ''
Write-Host '관리자 승인은 없습니다. 링크를 받아 학교 와이파이로 들어온 사람은 바로 씁니다.'
Write-Host ('입장 기기·우리 반 연결 기록 위치: ' + $DataDir)
Write-Host '문제가 생기면 [비상호출] 폴더의 진단하기.bat을 실행해 진단 기록 파일을 보내 주세요(이 창은 닫지 않아도 됩니다).'
SStep '서버 시작' ('완료 · 주소 ' + (($NetLinks | ForEach-Object { $_.kind + ' ' + $_.ip }) -join ', ') + ' · 입장 기록 ' + $Sessions.Count + '대')
Write-Host ('링크 나누기 화면(QR): http://localhost:' + $Port + '/share.html')
try { Start-Process ('http://localhost:' + $Port + '/share.html') } catch {}
Write-Host ''

while ($listener.IsListening) {
    try {
        $ctx = $listener.GetContext()
        $t0 = Now-Ms
        Handle $ctx
        $took = (Now-Ms) - $t0
        if ($took -gt 1500) { Diag-Count 'P15' $script:CurPath ('서버 응답이 느림(' + $took + 'ms)'); $script:SlowMin++ }
        Diag-Flush $false
        Console-Summary
        if ((Now-Ms) -gt $script:BeatAt) {
            $script:BeatAt = (Now-Ms) + 600000
            $on = @($Sessions.Values | Where-Object { ((Now-Ms) - [long]$_.lastSeen) -le $OnlineMs }).Count
            SStep '가동 중' ('연결 기기 ' + $on + '대 · 입장 기록 ' + $Sessions.Count + '대')
        }
    } catch {
        if (Is-ClientGone $_.Exception) {
            Diag-Count 'A07' ($script:CurIp + ' ' + $script:CurPath) '응답 전에 상대 기기가 연결을 끊음'
            $script:GoneMin++
            try { $ctx.Response.Abort() } catch {}
        } else {
            $script:ErrMin++; $script:LastErrMsg = $_.Exception.Message
            Diag-Count 'P13' ([string]$_.InvocationInfo.ScriptLineNumber + '행') $_.Exception.Message
            try { Send-Json $ctx.Response 500 @{ error = '서버 오류가 났습니다.'; code = 'P13' } } catch {}
        }
        Diag-Flush $false
        Console-Summary
    }
}
