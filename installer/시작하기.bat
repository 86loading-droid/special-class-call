@echo off
rem v7.5: 진단 기록. PowerShell이 실행조차 안 되면(학교 보안 정책) 이 bat이 직접 진단 기록(P03)을 바탕화면에 남김. CP949로 저장
title 특수학급 비상호출 서버
cd /d "%~dp0"
set "SCC_RUNID=%RANDOM%%RANDOM%%RANDOM%"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1"
set "SCC_EXIT=%ERRORLEVEL%"
if exist "%TEMP%\scc_run_%SCC_RUNID%.txt" goto :ok
set "SCC_OUT=%USERPROFILE%\Desktop"
if not exist "%SCC_OUT%\" set "SCC_OUT=%~dp0"
set "SCC_FILE=%SCC_OUT%\비상호출_진단기록_P03.txt"
> "%SCC_FILE%" echo ===== 특수학급 비상호출 진단 기록 =====
>> "%SCC_FILE%" echo 만든 시각: %DATE% %TIME%   만든 곳: 서버(bat)   판: v7.5
>> "%SCC_FILE%" echo 까닭: PowerShell이 시작되지 않았습니다. 종료 코드 %SCC_EXIT%
>> "%SCC_FILE%" echo 진단 코드: SCC75-E:P03-W:0-I:0
>> "%SCC_FILE%" echo 판정: 컴퓨터 문제^(오류^) - P03 PowerShell이 실행되지 않음^(학교 보안 정책·백신이 막음^)
>> "%SCC_FILE%" echo   ^(코드 첫 글자 P=컴퓨터 문제, N=전산망 문제, A=접속 문제^)
>> "%SCC_FILE%" echo 조치: 정보부서에 PowerShell 스크립트 실행 예외를 요청하세요.
>> "%SCC_FILE%" echo 프로그램 위치: %~dp0
>> "%SCC_FILE%" echo 컴퓨터 이름: %COMPUTERNAME%   사용자: %USERNAME%
ver >> "%SCC_FILE%"
>> "%SCC_FILE%" echo ===== 이 파일을 그대로 보내 주시면 됩니다 =====
echo.
echo PowerShell이 실행되지 않았습니다^(진단 코드 P03^). 바탕화면에 비상호출_진단기록_P03.txt 를 만들었습니다.
echo 그 파일을 보내 주세요.
pause
goto :eof
:ok
del /q "%TEMP%\scc_run_%SCC_RUNID%.txt" >nul 2>&1
pause
