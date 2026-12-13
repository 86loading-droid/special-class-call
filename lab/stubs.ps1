# 학교 PC 흉내: Windows 전용 명령을 흉내 내는 함수들(실험실 전용)
$global:LabLog = Join-Path $env:LAB 'lab-events.txt'
function LabNote([string]$t) { Add-Content -Path $global:LabLog -Value ((Get-Date).ToString('HH:mm:ss') + ' ' + $t) }
function netsh { $global:LASTEXITCODE = 0; LabNote ('netsh ' + ($args -join ' ')); 'OK' }
function Get-NetFirewallRule { param($DisplayName) $f = Join-Path $env:LAB 'firewall.txt'; if ((Test-Path $f) -and (Get-Content $f) -contains $DisplayName) { [pscustomobject]@{ DisplayName = $DisplayName } } }
function Remove-NetFirewallRule { param([Parameter(ValueFromPipeline)]$r) process { $f = Join-Path $env:LAB 'firewall.txt'; if (Test-Path $f) { Set-Content $f (@(Get-Content $f) | Where-Object { $_ -ne $r.DisplayName }) }; LabNote ('방화벽 규칙 삭제 ' + $r.DisplayName) } }
function New-NetFirewallRule { param($DisplayName, $Direction, $Protocol, $LocalPort, $Action, $Profile, $RemoteAddress) Add-Content (Join-Path $env:LAB 'firewall.txt') $DisplayName; LabNote ('방화벽 규칙 추가 ' + $DisplayName + ' 원격=' + ($RemoteAddress -join ',')) }
function Unblock-File { param([Parameter(ValueFromPipeline)]$f) process {} }
function Get-NetIPAddress { param($AddressFamily) @([pscustomobject]@{ IPAddress = '192.168.0.3'; InterfaceAlias = 'Wi-Fi' }, [pscustomobject]@{ IPAddress = '10.162.77.21'; InterfaceAlias = '이더넷' }) }
function Get-NetConnectionProfile { @([pscustomobject]@{ NetworkCategory = 'Public' }) }
function Get-CimInstance {
    param($ClassName, $Filter)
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
