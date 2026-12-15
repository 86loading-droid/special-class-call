# 특수학급 비상호출 진단하기 v7.5 — 관리자 권한 없이 실행, 바탕화면에 진단 기록 파일을 만듦
$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
if ($env:SCC_RUNID -and $env:TEMP) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP ('scc_run_' + $env:SCC_RUNID + '.txt')), 'diagnose') } catch {} }
. (Join-Path $Root 'diag.ps1')
Write-Host ''
Write-Host '=== 특수학급 비상호출 진단하기 (v7.5) ==='
Write-Host '컴퓨터·전산망·접속 상태를 점검합니다. 30초 정도 걸립니다...'
Diag-Progress '진단' '진단 시작' '진행'
$r = Diag-Report '진단하기' '진단하기.bat 실행' $Root @()
Diag-Progress '진단' '진단 끝' '완료'
Write-Host ''
Write-Host ('진단 코드: ' + $r.Code)
Write-Host ('판정: ' + $r.Verdict)
Write-Host ''
if ($r.Path) {
    Write-Host ('진단 기록 파일: ' + $r.Path)
    Write-Host '이 파일을 그대로 보내 주시면 원인을 가를 수 있습니다.'
    try { Start-Process notepad.exe -ArgumentList ('"' + $r.Path + '"') } catch {}
} else {
    Write-Host '진단 기록 파일을 저장하지 못했습니다. 이 창의 화면을 사진으로 보내 주세요.'
}
Write-Host ''
Read-Host 'Enter를 누르면 닫힙니다'
