param($ServerPath)
. (Join-Path $env:LABTOOLS 'stubs.ps1')
Remove-Item function:New-Object -ErrorAction SilentlyContinue
function Start-Process { param($FilePath) LabNote ('서버가 브라우저 열기 ' + $FilePath) }
Start-Transcript -Path $env:SERVERLOG -Force | Out-Null
& $ServerPath
