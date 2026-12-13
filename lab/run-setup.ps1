param($SetupPath)
. (Join-Path $env:LABTOOLS 'stubs.ps1')
# 관리자 권한 확인 줄만 실험실에서 통과시킴(리눅스에는 Windows 계정 정보가 없음)
$src = Get-Content $SetupPath -Raw
$src = $src -replace '(?m)^\$isAdmin = .*$', '$isAdmin = $true'
$tmp = Join-Path (Split-Path -Parent $SetupPath) 'setup_lab.ps1'
Set-Content -Path $tmp -Value $src -Encoding utf8BOM
& $tmp
Remove-Item $tmp -Force
