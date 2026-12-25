#!/bin/bash
# 계정, 그룹, 디렉토리, 권한 (sudo로 실행)
set -e

AGENT_HOME=/home/agent-admin/agent-app
LOG_DIR=/var/log/agent-app

groupadd -f agent-common
groupadd -f agent-core

for u in agent-admin agent-dev agent-test; do
    id "$u" >/dev/null 2>&1 || useradd -m -s /bin/bash "$u"
    usermod -aG agent-common "$u"
done
usermod -aG agent-core agent-admin
usermod -aG agent-core agent-dev

mkdir -p "$AGENT_HOME"/{upload_files,api_keys,bin} "$LOG_DIR"

chown agent-admin:agent-common "$AGENT_HOME" "$AGENT_HOME/upload_files"
chown agent-admin:agent-core "$AGENT_HOME/api_keys" "$LOG_DIR"
chown agent-dev:agent-core "$AGENT_HOME/bin"

chmod 750 "$AGENT_HOME" "$AGENT_HOME/bin"
# 맨 앞의 2(setgid)는 새 파일이 디렉토리의 그룹을 따라가게 한다.
chmod 2770 "$AGENT_HOME/upload_files" "$AGENT_HOME/api_keys" "$LOG_DIR"

# 새로 만드는 파일도 그룹이 읽고 쓸 수 있게 한다.
setfacl -d -m g:agent-common:rwx,o::--- "$AGENT_HOME/upload_files"
setfacl -d -m g:agent-core:rwx,o::--- "$AGENT_HOME/api_keys" "$LOG_DIR"

# 다른 계정이 agent-admin 홈을 지나 agent-app까지 갈 수 있게 한다.
setfacl -m g:agent-common:x /home/agent-admin
