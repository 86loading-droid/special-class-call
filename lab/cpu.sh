# 서버 프로세스가 쓴 CPU 시간 / 처리한 요청 수
pid=$(pgrep -f "run-server.ps1" | head -1); t=$(awk '{print $14+$15}' /proc/$pid/stat); echo "$pid $t"
