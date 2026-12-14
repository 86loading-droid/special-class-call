# 학교 PC 흉내: Windows 전용 명령을 흉내 내는 함수들(실험실 전용)
$global:LabLog = Join-Path $env:LAB 'lab-events.txt'
function LabNote([string]$t) { Add-Content -Path $global:LabLog -Value ((Get-Date).ToString('HH:mm:ss') + ' ' + $t) }
function netsh {
    $a = $args -join ' '; LabNote ('netsh ' + $a)
    $uf = Join-Path $env:LAB 'urlacl.txt'
    if ($a -match 'http add urlacl') { if ($env:LAB_FAIL_URLACL) { $global:LASTEXITCODE = 5; return '오류: 5 액세스가 거부되었습니다.' }; Set-Content $uf 'http://+:8080/'; $global:LASTEXITCODE = 0; return 'URL 예약을 추가했습니다.' }
    if ($a -match 'http delete urlacl') { Remove-Item $uf -ErrorAction SilentlyContinue; $global:LASTEXITCODE = 0; return 'ok' }
    if ($a -match 'http show urlacl') { $global:LASTEXITCODE = 0; if (Test-Path $uf) { return '    예약된 URL: http://+:8080/' } else { return '' } }
    if ($a -match 'advfirewall firewall show') { $global:LASTEXITCODE = 0; $f = Join-Path $env:LAB 'firewall.txt'; if ((Test-Path $f) -and (Get-Content $f)) { return '규칙 이름: 특수학급 비상호출 8080 로컬 포트: 8080' } else { return '지정된 조건과 일치하는 규칙이 없습니다.' } }
    $global:LASTEXITCODE = 0; 'OK'
}
function Get-NetFirewallRule { param($DisplayName) $f = Join-Path $env:LAB 'firewall.txt'; if ((Test-Path $f) -and (Get-Content $f) -contains $DisplayName) { [pscustomobject]@{ DisplayName = $DisplayName } } }
function Remove-NetFirewallRule { param([Parameter(ValueFromPipeline)]$r) process { $f = Join-Path $env:LAB 'firewall.txt'; if (Test-Path $f) { Set-Content $f (@(Get-Content $f) | Where-Object { $_ -ne $r.DisplayName }) }; LabNote ('방화벽 규칙 삭제 ' + $r.DisplayName) } }
function New-NetFirewallRule { param($DisplayName, $Direction, $Protocol, $LocalPort, $Action, $Profile, $RemoteAddress) Add-Content (Join-Path $env:LAB 'firewall.txt') $DisplayName; LabNote ('방화벽 규칙 추가 ' + $DisplayName + ' 원격=' + ($RemoteAddress -join ',')) }
function Unblock-File { param([Parameter(ValueFromPipeline)]$f) process {} }
function Get-NetIPAddress { param($AddressFamily) if ($env:LAB_NO_IP) { return @() }; @([pscustomobject]@{ IPAddress = '192.168.0.3'; InterfaceAlias = 'Wi-Fi'; PrefixOrigin = 'Dhcp' }, [pscustomobject]@{ IPAddress = '10.162.77.21'; InterfaceAlias = '이더넷'; PrefixOrigin = 'Manual' }) }
function Get-NetIPConfiguration { if ($env:LAB_NO_IP) { return @() }; @([pscustomobject]@{ InterfaceAlias = 'Wi-Fi'; IPv4DefaultGateway = '192.168.0.1' }) }
function Get-NetTCPConnection { param($LocalPort, $State) $hex = ('{0:X4}' -f [int]$LocalPort); $hit = $false; foreach ($f in '/proc/net/tcp', '/proc/net/tcp6') { if (Test-Path $f) { foreach ($l in Get-Content $f) { if ($l -match (':' + $hex + ' [0-9A-F:]+ 0A ')) { $hit = $true } } } }; if ($hit) { [pscustomobject]@{ LocalPort = $LocalPort; OwningProcess = 4 } } }
function powercfg { $global:LASTEXITCODE = 0; '현재 AC 전원 설정 인덱스: 0x00000708'; '현재 DC 전원 설정 인덱스: 0x00000384' }
function Get-NetConnectionProfile { @([pscustomobject]@{ NetworkCategory = 'Public' }) }
function Get-CimInstance {
    param($ClassName, $Filter)
    if ($ClassName -eq 'Win32_OperatingSystem') { return [pscustomobject]@{ Caption = 'Microsoft Windows 11 Education(실험실)'; Version = '10.0.22631' } }
    Get-ChildItem /proc -Directory | Where-Object { $_.Name -match '^\d+$' } | ForEach-Object {
        try { $cl = ([IO.File]::ReadAllText("/proc/$($_.Name)/cmdline") -replace "`0", ' ').Trim() } catch { $cl = '' }
        $nm = if ($cl -match 'pwsh') { 'powershell.exe' } elseif ($cl -match 'cloudflared') { 'cloudflared.exe' } else { '' }
        if ($nm -and $Filter -match [regex]::Escape($nm)) { [pscustomobject]@{ ProcessId = [int]$_.Name; CommandLine = $cl; Name = $nm } }
    }
}
function Start-Process {
    param($FilePath, $ArgumentList, $WorkingDirectory, $Verb, [switch]$PassThru, $WindowStyle)
    if ([string]$FilePath -like '*시작하기.bat') {
        $dir = Split-Path -Parent $FilePath
        LabNote ('서버 창 열기: ' + $FilePath)
        $log = Join-Path $env:LAB ('server-' + (Get-Date).ToString('HHmmss') + '.log')
        $cmd = '{ cd ' + "'" + $dir + "'" + ' && SERVERLOG=' + "'" + $log + "'" + ' exec setsid pwsh -NoProfile -File ' + "'" + (Join-Path $env:LABTOOLS 'run-server.ps1') + "' '" + (Join-Path $dir 'server.ps1') + "'" + '; } > /dev/null 2>&1 < /dev/null &'
        & /bin/bash -c $cmd
    } else { LabNote ('Start-Process(무시) ' + $FilePath) }
}
function Read-Host { param([string]$Prompt) $q = Join-Path $env:LAB 'answers.txt'; $lines = @(Get-Content $q -ErrorAction SilentlyContinue); $a = if ($lines.Count) { $lines[0] } else { '' }; Set-Content $q ($lines | Select-Object -Skip 1); Write-Host ($Prompt + ': ' + $a); return $a }
function New-Object {
    param([Parameter(Position=0)][string]$TypeName, [Parameter(Position=1)]$ArgumentList, [string]$ComObject)
    if ($ComObject -eq 'WScript.Shell') {
        $ws = [pscustomobject]@{}
        $ws | Add-Member ScriptMethod CreateShortcut { param($path) $sc = [pscustomobject]@{ Path = $path; TargetPath = ''; WorkingDirectory = '' }; $sc | Add-Member ScriptMethod Save { Set-Content -Path $this.Path -Value ('TARGET=' + $this.TargetPath) }; return $sc }
        return $ws
    }
    if ($PSBoundParameters.ContainsKey('ArgumentList')) { return Microsoft.PowerShell.Utility\New-Object -TypeName $TypeName -ArgumentList $ArgumentList }
    return Microsoft.PowerShell.Utility\New-Object -TypeName $TypeName
}
function icacls { $global:LASTEXITCODE = 0; LabNote ("icacls " + ($args -join " ")) }
# 실험실 전용: 흉내 낸 학교망 주소(192.168.0.3, 10.162.77.21)는 이 작업 공간에 실제로 없으므로, 자기 주소 확인 요청을 이 컴퓨터(127.0.0.1)로 돌림
function Lab-Http([string]$url) {
    if (-not $env:LAB_SELF_BROKEN) { $url = $url -replace '//(192\.168\.0\.3|10\.162\.77\.21):', '//127.0.0.1:' }
    $f = Get-Command -CommandType Function Diag-Http -ErrorAction SilentlyContinue
    if ($f) { return (& $f $url) } else { return 0 }
}
Set-Alias -Name Diag-Http -Value Lab-Http -Scope Global
