# 서버 상태 점검 자동화

리눅스 서버에 앱을 올리고, 앱과 서버 상태를 1분마다 확인해서 로그로 남기는 과제다. Ubuntu 24.04(x86_64)에서 진행했고 방화벽은 UFW를 썼다.

## 파일

```
bin/monitor.sh         상태 확인, 로그 기록
setup/01_security.sh   SSH, 방화벽
setup/02_accounts.sh   계정, 그룹, 디렉토리, 권한
setup/03_app.sh        환경 변수, 키 파일, 앱 설치
setup/crontab.txt      cron 등록 내용
results/               실행 결과
```

받은 앱과 키 파일은 저장소에 올리지 않았다.

## 실행 방법

```bash
sudo bash setup/01_security.sh
sudo bash setup/02_accounts.sh
sudo bash setup/03_app.sh ~/agent-app-linux-x86    # 애플 실리콘은 arm64 파일
sudo crontab -u agent-admin setup/crontab.txt
```

01번을 실행하면 22번 포트가 막힌다. 원격으로 작업 중이면 창을 닫기 전에 20022번으로 접속되는지 먼저 확인한다.

앱은 agent-admin으로 실행하고 Ctrl+C로 끈다.

```bash
sudo -iu agent-admin
$AGENT_HOME/agent-app
```

## 결과 확인

| 항목 | 결과 |
|---|---|
| SSH 포트 20022, root 접속 차단 | [01_ssh.txt](results/01_ssh.txt) |
| 방화벽 활성화, 20022와 15034만 허용 | [02_firewall.txt](results/02_firewall.txt) |
| 계정과 그룹 | [03_accounts.txt](results/03_accounts.txt) |
| 디렉토리 구조, 권한, ACL | [04_permissions.txt](results/04_permissions.txt) |
| 앱 5단계 [OK], Agent READY | [05_app_boot.txt](results/05_app_boot.txt) |
| monitor.sh 실행 (정상, 경고, 앱 꺼짐) | [06_monitor.txt](results/06_monitor.txt) |
| cron 등록, 로그 자동 누적 | [07_cron.txt](results/07_cron.txt) |
| 로그 10MB, 10개 유지 | [08_rotation.txt](results/08_rotation.txt) |

## 1. SSH와 방화벽

```
Port 20022
PermitRootLogin no
```

- **포트 변경**: 22번은 다 아는 포트라 자동 공격이 계속 들어온다. 바꾸면 이런 접속이 크게 줄어든다. 포트를 전부 훑으면 찾을 수 있어서 이것만으로 안전하지는 않다.
- **root 차단**: root는 어느 서버에나 있는 이름이고, 뚫리면 서버 전체가 넘어간다. 일반 계정으로 들어와 sudo를 쓰면 누가 무엇을 했는지도 남는다.
- **방화벽**: 들어오는 연결은 기본으로 막고 20022(SSH)와 15034(앱)만 열었다. SSH 포트를 열기 전에 방화벽을 켜면 접속이 끊기므로 순서를 지켜야 한다.

규칙만 보지 않고 다른 호스트에서 접속해 봤다. 8080에 웹서버를 띄워도 밖에서는 막히고, root는 등록된 키로도 거부됐다.

## 2. 계정과 권한

| 계정 | 역할 | 그룹 |
|---|---|---|
| agent-admin | 운영, cron 실행 | agent-common, agent-core |
| agent-dev | monitor.sh 작성 | agent-common, agent-core |
| agent-test | 테스트 | agent-common |

| 경로 | 그룹 | 권한 |
|---|---|---|
| `$AGENT_HOME/upload_files` | agent-common | 2770 + ACL |
| `$AGENT_HOME/api_keys` | agent-core | 2770 + ACL |
| `/var/log/agent-app` | agent-core | 2770 + ACL |
| `$AGENT_HOME/bin/monitor.sh` | agent-core (소유자 agent-dev) | 750 |

업로드 파일은 셋이 같이 쓰지만 API 키와 로그는 테스트 계정이 볼 필요가 없다. 그래서 공유 디렉토리와 보안 디렉토리를 나누고 그룹으로 막았다.

2770의 2(setgid)는 새 파일이 만든 사람의 그룹이 아니라 디렉토리의 그룹을 따라가게 한다. 여기에 기본 ACL을 걸어서 누가 파일을 만들어도 같은 그룹이 읽고 쓸 수 있다. agent-dev가 만든 파일에 agent-test가 내용을 추가하는 것까지 확인했다.

Ubuntu는 홈 디렉토리를 750으로 만들어서 dev와 test가 `/home/agent-admin` 안으로 들어가지 못한다. 홈에는 agent-common의 `x`만 추가해서 지나갈 수만 있게 했다.

## 3. 앱 실행 환경

| 변수 | 값 |
|---|---|
| AGENT_HOME | /home/agent-admin/agent-app |
| AGENT_PORT | 15034 |
| AGENT_UPLOAD_DIR | $AGENT_HOME/upload_files |
| AGENT_KEY_PATH | $AGENT_HOME/api_keys |
| AGENT_LOG_DIR | /var/log/agent-app |

`/etc/profile.d/agent-app.sh`에 넣어서 어느 계정으로 로그인해도 같은 값이 잡힌다. 실행하는 사람이나 위치가 바뀌어도 앱이 같은 경로를 쓰게 하려는 것이다. `env | grep AGENT_`로 확인할 수 있고, 앱도 시작할 때 2단계에서 검사한다.

### 과제 문서와 다른 점

`AGENT_KEY_PATH`를 문서대로 `.../api_keys/t_secret.key`로 하면 앱이 실행되지 않는다.

```
[2/5] Verifying Environment Variables     [FAIL]
   >>> Key Path Mismatch. Expected: /home/agent-admin/agent-app/api_keys
```

디렉토리로 바꾸면 다음에는 `secret.key`가 없다고 나온다. 문서의 파일 이름은 `t_secret.key`다. 그래서 변수에는 디렉토리를 넣고, 키는 문서대로 `t_secret.key`로 만든 뒤 `secret.key` 링크를 걸었다.

프로세스 이름도 `agent_app.py`가 아니라 실행 파일 이름인 `agent-app`이라 monitor.sh에서 이 이름으로 찾는다.

## 4. monitor.sh

1. 프로세스와 15034 포트를 확인한다. 하나라도 문제가 있으면 exit 1로 끝난다.
2. 방화벽이 꺼져 있으면 경고만 하고 계속한다.
3. CPU, 메모리, 디스크 사용률을 구한다. 각각 20%, 10%, 80%를 넘으면 경고한다.
4. 로그에 한 줄을 남긴다.

```
[2026-12-25 21:59:07] PID:21745 CPU:8.2% MEM:6.4% DISK_USED:18%
```

프로세스가 살아 있어도 포트가 닫혀 있으면 접속할 수 없어서 둘 다 확인한다.

| 값 | 구한 방법 |
|---|---|
| CPU | `top`에서 100 - idle. 첫 번째 값은 부팅 후 평균이라 1초 뒤의 두 번째 값을 쓴다. |
| 메모리 | `free`에서 (전체 - available) / 전체. 캐시는 필요하면 비워지니까 뺐다. |
| 디스크 | `df`의 / 사용률 |

방화벽은 `/etc/ufw/ufw.conf`의 `ENABLED` 값으로 확인한다. `ufw status`는 root만 쓸 수 있는데, 이것 때문에 cron 계정에 sudo 권한을 주고 싶지 않았다.

로그가 10MB가 되면 `monitor.log.1`로 넘기고 번호를 하나씩 민다. 가장 오래된 `.9`는 덮어써서 총 10개만 남는다. 계속 쌓이게 두면 디스크가 가득 차서 앱까지 멈출 수 있고, 바로 지우면 나중에 원인을 찾을 수 없어서 개수를 정해 보관한다.

## 5. cron

```
* * * * * /home/agent-admin/agent-app/bin/monitor.sh >/dev/null 2>>/var/log/agent-app/monitor_error.log
```

매분 기록이 남으면 언제부터 사용률이 올랐는지, 앱이 언제 죽었는지 찾을 수 있다. 앱이 꺼져 있으면 `monitor.log`에는 줄이 생기지 않고 `monitor_error.log`에 시각과 이유가 남는다.

## 문제와 해결

- **cron 로그만 9시간 느리게 찍혔다.** 서버 시간대가 UTC였다. `sudo timedatectl set-timezone Asia/Seoul`로 바꾸고 cron을 재시작하면 된다.
- **SSH 포트를 바꿔도 22번으로 남을 수 있다.** Ubuntu 22.10부터는 `ssh.socket`이 포트를 잡고 있어서 같이 재시작해야 한다.
- **방화벽을 열었는데 15034 접속이 막혔다.** 앱이 포트만 열고 연결을 받지는 않아서, 접속 시험을 두 번 하니 대기열이 찼다. 앱을 다시 켜면 풀린다.
