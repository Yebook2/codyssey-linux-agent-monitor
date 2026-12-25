#!/bin/bash
# SSH와 방화벽 설정 (sudo로 실행)
set -e

apt-get install -y openssh-server ufw acl cron logrotate

# SSH 포트 변경, root 로그인 차단
cat > /etc/ssh/sshd_config.d/00-agent.conf <<'CONF'
Port 20022
PermitRootLogin no
CONF
mkdir -p /run/sshd
sshd -t    # 문법 검사

# SSH 포트를 먼저 열고 방화벽을 켠다. 순서가 바뀌면 접속이 끊긴다.
ufw default deny incoming
ufw default allow outgoing
ufw allow 20022/tcp
ufw allow 15034/tcp
ufw --force enable

# Ubuntu 22.10부터는 ssh.socket이 포트를 잡고 있어서 같이 재시작한다.
if [ -d /run/systemd/system ]; then
    systemctl daemon-reload
    if systemctl is-enabled --quiet ssh.socket; then
        systemctl restart ssh.socket
    fi
fi
service ssh restart

# 바꾼 내용이 적용됐는지 확인
sshd -T | grep -E '^(port|permitrootlogin) '
ss -tuln
ufw status verbose
