#!/bin/bash
# 환경 변수, 키 파일, 앱, monitor.sh, logrotate 설정 설치 (sudo로 실행)
# 사용법: sudo bash setup/03_app.sh <앱 파일>
set -e

cat > /etc/profile.d/agent-app.sh <<'ENV'
export AGENT_HOME=/home/agent-admin/agent-app
export AGENT_PORT=15034
export AGENT_UPLOAD_DIR=$AGENT_HOME/upload_files
export AGENT_KEY_PATH=$AGENT_HOME/api_keys
export AGENT_LOG_DIR=/var/log/agent-app
ENV
source /etc/profile.d/agent-app.sh

# 앱은 secret.key라는 이름을 찾아서 링크를 걸어 준다.
echo "agent_api_key_test" > "$AGENT_KEY_PATH/t_secret.key"
chown agent-admin:agent-core "$AGENT_KEY_PATH/t_secret.key"
chmod 660 "$AGENT_KEY_PATH/t_secret.key"
ln -sf t_secret.key "$AGENT_KEY_PATH/secret.key"

install -o agent-admin -g agent-core -m 750 "$1" "$AGENT_HOME/agent-app"
install -o agent-dev -g agent-core -m 750 "$(dirname "$0")/../bin/monitor.sh" "$AGENT_HOME/bin/monitor.sh"

# logrotate 설정 파일은 root 소유여야 읽힌다.
install -o root -g root -m 644 "$(dirname "$0")/logrotate.conf" /etc/logrotate.d/agent-app
