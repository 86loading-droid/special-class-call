@echo off
rem v7.1: chcp 65001 삭제. 윈도 콘솔 UTF-8 버그로 한글 끝부분이 반복 출력되고 한글 입력이 깨지는 현상 방지. 이 파일은 CP949(한국어 윈도 기본)로 저장
title 특수학급 비상호출 설치
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1"
