#!/bin/bash
# 앱과 서버 상태를 확인하고 monitor.log에 한 줄 남긴다.

APP=agent-app
PORT=15034
LOG=/var/log/agent-app/monitor.log
MAX_SIZE=$((10 * 1024 * 1024))   # 10MB

echo "====== SYSTEM MONITOR RESULT ======"
echo
echo "[HEALTH CHECK]"

# 앱을 켜면 프로세스가 두 개 뜬다. 포트를 여는 건 나중에 뜬 쪽이라 -n을 쓴다.
PID=$(pgrep -n -x "$APP")
if [ -z "$PID" ]; then
    echo "[$(date '+%F %T')] [ERROR] process '$APP' is not running" >&2
    exit 1
fi
echo "Checking process '$APP'... [OK] (PID: $PID)"

if ! ss -ltn | grep -q ":$PORT "; then
    echo "[$(date '+%F %T')] [ERROR] port $PORT is not listening" >&2
    exit 1
fi
echo "Checking port $PORT... [OK]"

# ufw status는 root만 쓸 수 있어서 설정 파일로 확인한다.
if grep -q '^ENABLED=yes' /etc/ufw/ufw.conf; then
    echo "Checking firewall... [OK]"
else
    echo "[WARNING] firewall is not active"
fi

# top의 첫 번째 값은 부팅 후 평균이라 1초 뒤에 나오는 두 번째 값을 쓴다.
# 사용률은 100에서 idle(쉬는 비율)을 뺀 값이다.
IDLE=$(LC_ALL=C top -bn2 -d1 | grep '^%Cpu' | tail -1 | sed 's/.*,\(.*\) id.*/\1/')
CPU=$(awk "BEGIN {printf \"%.1f\", 100 - $IDLE}")
MEM=$(LC_ALL=C free | awk '/^Mem:/ {printf "%.1f", ($2 - $7) / $2 * 100}')
DISK=$(df -P / | awk 'NR == 2 {print $5}' | tr -d '%')

echo
echo "[RESOURCE MONITORING]"
echo "CPU Usage : $CPU%"
echo "MEM Usage : $MEM%"
echo "DISK Used : $DISK%"
echo

# bash는 소수점 비교가 안 돼서 awk를 쓴다.
if awk "BEGIN {exit !($CPU > 20)}"; then
    echo "[WARNING] CPU threshold exceeded ($CPU% > 20%)"
fi
if awk "BEGIN {exit !($MEM > 10)}"; then
    echo "[WARNING] MEM threshold exceeded ($MEM% > 10%)"
fi
if [ "$DISK" -gt 80 ]; then
    echo "[WARNING] DISK threshold exceeded ($DISK% > 80%)"
fi

# 10MB가 되면 monitor.log.1로 넘긴다. 번호를 하나씩 밀고 .9는 덮어써서 총 10개를 유지한다.
if [ -f "$LOG" ] && [ "$(stat -c %s "$LOG")" -ge "$MAX_SIZE" ]; then
    for i in 8 7 6 5 4 3 2 1; do
        [ -f "$LOG.$i" ] && mv -f "$LOG.$i" "$LOG.$((i + 1))"
    done
    mv -f "$LOG" "$LOG.1"
fi

echo "[$(date '+%F %T')] PID:$PID CPU:$CPU% MEM:$MEM% DISK_USED:$DISK%" >> "$LOG" || exit 1
echo "[INFO] Log appended: $LOG"
