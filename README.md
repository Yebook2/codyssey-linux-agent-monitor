# 서버 상태 점검 자동화

리눅스 서버에 앱을 올리고, 앱과 서버 상태를 1분마다 확인해서 로그로 남기는 과제다. Ubuntu 24.04(x86_64)에서 진행했고 방화벽은 UFW를 썼다.

## 파일

```
bin/monitor.sh         상태 확인, 로그 기록
setup/01_security.sh   SSH, 방화벽
setup/02_accounts.sh   계정, 그룹, 디렉토리, 권한
setup/03_app.sh        환경 변수, 키 파일, 앱, logrotate 설정 설치
setup/crontab.txt      agent-admin 계정에 등록하는 cron
setup/logrotate.conf   로그 회전 정책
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

## 결과

| 항목 | 결과 |
|---|---|
| SSH 포트 20022, root 접속 차단 | [01_ssh.txt](results/01_ssh.txt) |
| 방화벽, 20022와 15034만 허용 | [02_firewall.txt](results/02_firewall.txt) |
| 계정과 그룹 | [03_accounts.txt](results/03_accounts.txt) |
| 디렉토리 구조, 권한, ACL | [04_permissions.txt](results/04_permissions.txt) |
| 앱 5단계 [OK], Agent READY, 포트 충돌 | [05_app_boot.txt](results/05_app_boot.txt) |
| monitor.sh (정상, 경고, 종료) | [06_monitor.txt](results/06_monitor.txt) |
| cron 등록, 로그 자동 누적 | [07_cron.txt](results/07_cron.txt) |
| logrotate 10MB, 10개 유지 | [08_logrotate.txt](results/08_logrotate.txt) |
| `>`와 `>>` 비교 | [09_redirect.txt](results/09_redirect.txt) |
| 디스크가 찼을 때 삭제 | [11_disk_full.txt](results/11_disk_full.txt) |
| nginx로 바꿔서 확인 | [10_nginx.txt](results/10_nginx.txt) |

## 1. SSH와 방화벽

| 위협 | 대응 |
|---|---|
| 봇이 22번 포트에 비밀번호를 계속 넣어 본다 (브루트포스) | 포트를 20022로 바꿨다. 22번만 노리는 봇은 걸러진다. |
| root는 어느 서버에나 있어서 비밀번호만 맞히면 된다 | `PermitRootLogin no`로 막았다. 이제 계정 이름부터 알아내야 한다. |
| 쓰지 않는 포트로 들어온다 | 들어오는 연결은 기본으로 막고 20022와 15034만 열었다. |

포트를 전부 훑으면 20022도 찾을 수 있다. 포트 변경은 공격을 줄여 줄 뿐이라 다른 설정과 같이 써야 한다. 비밀번호 로그인을 끄고 키만 쓰면 브루트포스는 거의 막을 수 있는데, 이번 과제 범위에는 넣지 않았다.

방화벽을 켜기 전에 SSH 포트부터 열어야 한다. 순서가 바뀌면 접속이 끊긴다. 규칙을 추가하거나 지운 다음에는 아래 두 개를 다시 확인한다.

```bash
sudo ufw status verbose    # 열어 둔 포트
ss -tuln                   # 실제로 듣고 있는 포트
```

다른 호스트에서 접속도 해 봤다. 8080에 웹서버를 띄워도 밖에서는 막히고, root는 등록된 키로도 거부됐다.

## 2. 계정과 권한

| 계정 | 하는 일 | 그룹 | upload_files | api_keys, 로그 | monitor.sh |
|---|---|---|---|---|---|
| agent-admin | 앱 실행, cron 실행 | common, core | 읽기/쓰기 | 읽기/쓰기 | 실행 |
| agent-dev | monitor.sh 작성과 수정 | common, core | 읽기/쓰기 | 읽기/쓰기 | 수정, 실행 |
| agent-test | 파일을 올려 보며 테스트 | common | 읽기/쓰기 | 접근 불가 | 접근 불가 |

각 계정에는 맡은 일에 필요한 만큼만 권한을 줬다. 테스트 계정은 파일만 올리면 되니까 API 키나 로그를 볼 이유가 없다. 이 계정이 뚫려도 키는 새지 않는다.

| 경로 | 쓰는 목적 | 그룹 | 권한 |
|---|---|---|---|
| `$AGENT_HOME/upload_files` | 셋이 같이 쓰는 파일 | agent-common | 2770 + ACL |
| `$AGENT_HOME/api_keys` | 앱 인증 키 | agent-core | 2770 + ACL |
| `/var/log/agent-app` | 앱 로그, 모니터링 로그 | agent-core | 2770 + ACL |
| `$AGENT_HOME/bin/monitor.sh` | 모니터링 스크립트 | agent-core | 750 |

**monitor.sh의 소유자와 실행자.** 소유자는 agent-dev고 cron에서 실행하는 건 agent-admin이다. 권한이 750이라 소유자만 고칠 수 있고, agent-admin은 agent-core 그룹이라서 읽고 실행할 수 있다. agent-test로 실행하면 `Permission denied`가 나온다.

**2770과 ACL.** 맨 앞의 2(setgid)는 새 파일이 디렉토리의 그룹을 따라가게 한다. 기본 ACL까지 걸어 두면 누가 파일을 만들어도 같은 그룹이 읽고 쓸 수 있다. agent-dev가 만든 파일에 agent-test가 내용을 추가하는 것까지 확인했다.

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

부트 5단계는 화면에만 나온다. `Agent READY` 다음부터 나오는 동작 기록은 `/var/log/agent-app/agent_app.log`에도 저장된다.

### 과제 문서와 다른 점

`AGENT_KEY_PATH`를 문서대로 `.../api_keys/t_secret.key`로 하면 앱이 실행되지 않는다.

```
[2/5] Verifying Environment Variables     [FAIL]
   >>> Key Path Mismatch. Expected: /home/agent-admin/agent-app/api_keys
```

디렉토리로 바꾸면 다음에는 `secret.key`가 없다고 나온다. 문서의 파일 이름은 `t_secret.key`다. 그래서 변수에는 디렉토리를 넣고, 키는 문서대로 `t_secret.key`로 만든 뒤 `secret.key` 링크를 걸었다.

프로세스 이름도 `agent_app.py`가 아니라 실행 파일 이름인 `agent-app`이라 monitor.sh에서 이 이름으로 찾는다.

## 4. monitor.sh

기록은 `/var/log/agent-app/monitor.log`에 한 줄씩 쌓인다.

```
[2026-12-25 22:10:03] PID:9149 CPU:11.0% MEM:5.5% DISK_USED:19%
```

### 경고와 종료

| 상황 | 동작 | 다음에 할 일 |
|---|---|---|
| 프로세스 없음 | 종료 (exit 1) | `agent_app.log` 끝부분을 보고 앱을 다시 켠다 |
| 포트 닫힘 | 종료 (exit 1) | `ss -tulnp`로 다른 프로그램이 쓰는지 본다 |
| 방화벽 꺼짐 | 경고 | `sudo ufw enable` 후 규칙 확인 |
| CPU 20% 초과 | 경고 | `top`에서 CPU를 많이 쓰는 프로세스 확인 |
| 메모리 10% 초과 | 경고 | 로그에서 계속 오르는 중인지 확인 |
| 디스크 80% 초과 | 경고 | 7번의 즉시 삭제 순서대로 정리 |

앱이 죽었거나 접속이 안 되면 서비스가 멈춘 거라 바로 끝낸다. 나머지는 앱이 돌고 있으니 경고만 하고 기록은 남긴다.

기준값은 과제에서 정해 준 숫자다. CPU와 메모리가 낮은 건 앱 하나만 도는 서버라 평소 사용률이 낮아서 조금만 올라도 눈에 띄게 하려는 것으로 이해했다. 실제 서비스라면 평소 값을 며칠 보고 더 높게 잡아야 경고가 너무 자주 뜨지 않는다. 디스크는 100%가 되면 로그도 못 쓰니까 정리할 시간을 남기고 80%에서 알린다.

### 프로세스와 포트를 따로 보는 이유

프로세스가 살아 있어도 포트가 닫혀 있으면 접속할 수 없다. 에러 메시지도 둘을 구분해서 남긴다.

| 포트가 안 열리는 원인 | 확인 방법 |
|---|---|
| 다른 프로그램이 이미 쓰고 있다 | `ss -tulnp`에서 15034를 쓰는 프로세스 확인 |
| 앱이 127.0.0.1에만 열렸다 | `ss -tln`의 주소가 0.0.0.0인지 확인 |
| 1024보다 작은 포트를 일반 계정으로 열려고 했다 | 앱 로그의 `Permission denied` |
| 아직 켜지는 중이다 | 잠시 뒤 다시 확인 |

첫 번째는 직접 만들어 봤다. 15034를 다른 프로그램이 쓰는 동안 앱을 켜면 4단계에서 `Port 15034 is already in use.`가 나오고 꺼진다.

### 명령어를 고른 이유

| 확인할 것 | 쓴 명령 | 이유 |
|---|---|---|
| 프로세스 | `pgrep -n -x` | `ps -ef \| grep`은 grep 자신도 결과에 나와서 한 번 더 걸러야 한다. |
| 포트 | `ss -ltn` | `netstat`도 되지만 net-tools를 따로 설치해야 한다. |
| CPU | `top -bn2` | 100 - idle. 첫 번째 값은 부팅 후 평균이라 1초 뒤의 두 번째 값을 쓴다. |
| 메모리 | `free` | (전체 - available) / 전체. 캐시는 필요하면 비워지니까 뺐다. |
| 디스크 | `df -P /` | 다섯 번째 칸이 사용률이다. |
| 방화벽 | `/etc/ufw/ufw.conf` | `ufw status`는 root만 쓸 수 있다. 이것 때문에 cron 계정에 sudo 권한을 주고 싶지 않았다. |

## 5. cron

agent-admin의 crontab에 등록했다. `sudo crontab -u agent-admin -l`로 확인한다.

```
* * * * * /home/agent-admin/agent-app/bin/monitor.sh >/dev/null 2>>/var/log/agent-app/monitor_error.log
```

매분 기록이 남으면 언제부터 사용률이 올랐는지, 앱이 언제 죽었는지 찾을 수 있다. 앱이 꺼져 있으면 `monitor.log`에는 줄이 생기지 않고 `monitor_error.log`에 시각과 이유가 남는다.

### `>`와 `>>`

`>`는 파일을 비우고 새로 쓰고, `>>`는 파일 끝에 이어서 쓴다. 두 번 써 보면 `>`는 두 번째 줄만 남고 `>>`는 두 줄 다 남는다.

| 쓴 곳 | 기호 | 이유 |
|---|---|---|
| monitor.log | `>>` | 매분 쌓아야 한다. `>`로 쓰면 항상 마지막 한 줄만 남는다. |
| monitor_error.log | `2>>` | 2는 에러 출력이다. 지난 에러도 남아 있어야 원인을 찾는다. |
| /dev/null | `>` | 버리는 곳이라 덮어써도 상관없다. |

## 6. 로그 보존 (logrotate)

기록은 monitor.sh가 하고, 오래된 로그 정리는 logrotate가 한다. 보존 기준을 바꿀 때 스크립트를 건드리지 않아도 된다. 설정은 `/etc/logrotate.d/agent-app`에 들어간다.

```
/var/log/agent-app/monitor*.log {
    su agent-admin agent-core
    size 10M
    rotate 9
    missingok
    notifempty
    create 660 agent-admin agent-core
}
```

| 설정 | 뜻 |
|---|---|
| `su` | agent-admin 권한으로 회전한다. 그룹이 쓸 수 있는 디렉토리는 이 줄이 없으면 logrotate가 거부한다. |
| `size 10M` | 10MB를 넘으면 회전한다. |
| `rotate 9` | 지난 로그를 9개 남긴다. 쓰고 있는 파일까지 10개다. |
| `missingok`, `notifempty` | 파일이 없거나 비어 있으면 넘어간다. |
| `create` | 회전한 뒤 같은 권한으로 새 파일을 만든다. |

앱이 쓰는 `agent_app.log`도 같은 기준으로 회전한다. 앱이 이 파일을 계속 열고 있어서 이름을 바꾸면 옛 파일에 계속 쓴다. 그래서 이 파일만 `copytruncate`로 복사한 뒤 원본을 비운다.

Ubuntu가 하루에 한 번 logrotate를 실행하면서 크기를 검사한다. monitor.log는 하루에 94KB쯤 늘어서 하루 한 번이면 충분하다. 10MB가 되는 데는 112일 정도 걸린다. 10MB를 넘긴 로그로 12번 회전시켜 보니 파일은 10개에서 더 늘지 않았다.

## 7. 디스크가 찰 때

로그를 계속 쌓으면 디스크가 가득 차서 앱까지 멈출 수 있고, 무조건 지우면 나중에 원인을 찾을 수 없다. 그래서 급할 때 지우는 것과 평소에 관리하는 것을 나눴다.

| 구분 | 언제 | 하는 일 |
|---|---|---|
| 즉시 삭제 | 로그가 갑자기 늘어 디스크가 거의 찼을 때 | 오래된 회전 로그를 지우고, 쓰고 있는 로그는 비운다 |
| 회전 | 평소 | logrotate로 10MB, 10개까지만 보관한다 |
| 모니터링 | 매분 | 디스크 80%를 넘으면 경고한다 |

### 즉시 삭제

**1. 큰 파일을 찾는다.**

```bash
df -h /
sudo du -ah /var/log | sort -rh | head
```

**2. 원인을 볼 만큼만 남긴다.** 지우면 되돌릴 수 없어서 마지막 부분을 먼저 복사한다.

```bash
sudo tail -n 1000 /var/log/agent-app/agent_app.log > ~/agent_app_tail.log
```

**3. 회전이 끝난 로그부터 지운다.** 번호가 큰 쪽이 오래된 로그다.

```bash
sudo rm /var/log/agent-app/agent_app.log.9
```

**4. 그래도 부족하면 쓰고 있는 로그를 비운다.** 이때는 `rm`이 아니라 `truncate`를 쓴다.

```bash
sudo truncate -s 0 /var/log/agent-app/agent_app.log
```

**5. 용량이 돌아왔는지 보고 원인을 고친다.** `df -h /`로 확인한다. 에러가 반복돼서 로그가 늘어난 거라면 지워도 금방 다시 차기 때문에 앱을 먼저 멈춘다.

앱이 열고 있는 파일은 `rm`으로 지워도 용량이 돌아오지 않는다. 300MB 파일로 해 보니 `rm`을 한 뒤에도 사용량이 그대로였고, 파일을 열고 있던 프로세스를 꺼야 비었다. `truncate`는 바로 비었다. ([결과](results/11_disk_full.txt)) 이미 `rm`으로 지웠다면 `sudo lsof +L1`로 열고 있는 프로세스를 찾아 재시작한다.

### 다시 차지 않게

급한 불을 끈 다음에는 `sudo logrotate -d /etc/logrotate.d/agent-app`으로 회전 설정을 확인한다. 하루에 10MB를 훨씬 넘게 쌓인다면 하루 한 번 검사로는 부족하니 logrotate를 매시간 돌린다.

지금은 경고가 화면에만 나와서 사람이 봐야 안다. 실제로 운영한다면 경고가 몇 분 이어질 때 메일이나 메신저로 보내는 기능이 필요하다.

## 8. 웹서버로 바꾼다면

앱 대신 nginx를 감시한다면 바꿀 것은 아래와 같다.

| 항목 | 지금 | nginx |
|---|---|---|
| 프로세스 (`APP`) | agent-app | nginx |
| 포트 (`PORT`) | 15034 | 80 (HTTPS는 443) |
| 기록 파일 (`LOG`) | /var/log/agent-app/monitor.log | 따로 하나 만든다 |
| 방화벽 | 15034/tcp | 80/tcp, 443/tcp를 열고 15034는 닫는다 |
| 장애 때 볼 로그 | agent_app.log | /var/log/nginx/access.log, error.log |
| 실행 방법 | agent-admin이 직접 실행 | systemd 서비스. 1024보다 작은 포트라 root로 시작한다 |
| 기준값 | CPU 20%, 메모리 10% | 접속자에 따라 달라져서 평소 값을 보고 다시 정한다 |
| logrotate | setup/logrotate.conf | nginx 패키지에 들어 있는 설정을 쓴다 |

nginx는 먼저 뜬 master가 worker를 관리한다. 로그에 master의 PID를 남기려면 `pgrep -n`(가장 나중)을 `-o`(가장 먼저)로 바꾼다.

CPU, 메모리, 디스크를 구하는 부분은 서버 전체를 보는 거라 그대로 쓴다. 실제로 `APP`, `PORT`, `LOG` 세 줄만 바꿔서 nginx를 확인해 봤다. 80번은 방화벽을 열기 전에는 밖에서 막히고, 연 다음에 접속됐다.

웹서버는 포트가 열려 있어도 500 에러를 낼 수 있다. 그래서 `curl`로 응답 코드가 200인지 보는 검사도 추가하는 게 좋다.

## 문제와 해결

- **cron 로그만 9시간 느리게 찍혔다.** 서버 시간대가 UTC였다. `sudo timedatectl set-timezone Asia/Seoul`로 바꾸고 cron을 재시작하면 된다.
- **SSH 포트를 바꿔도 22번으로 남을 수 있다.** Ubuntu 22.10부터는 `ssh.socket`이 포트를 잡고 있어서 같이 재시작해야 한다.
- **방화벽을 열었는데 15034 접속이 막혔다.** 앱이 포트만 열고 연결을 받지는 않아서, 접속 시험을 두 번 하니 대기열이 찼다. 앱을 다시 켜면 풀린다.


---

## 9. 평가 대비 및 발표 시연 가이드

### 시연 준비

UTM의 Ubuntu 24.04 ARM64 환경에서도 앱 실행, 모니터링 및 Cron 로그 누적을 확인했다. 가상머신을 켠 후 hostname -I로 IP를 확인하고 맥북 터미널에서 SSH로 접속한다. 터미널 1은 시스템 관리자, 터미널 2는 앱 실행용 agent-admin, 터미널 3은 모니터링용 agent-admin으로 사용한다. 설치가 완료되었다면 설정 스크립트를 재실행할 필요는 없다.

### 평가 항목 1. 기능 구현 및 시연

#### 1-1. SSH 포트 변경 및 root 접속 차단

터미널 1:

```bash
sudo sshd -T | grep -E '^(port|permitrootlogin) '
```

예상 결과: port 20022, permitrootlogin no. 실제 포트는 ss -ltn과 SSH 재접속으로 확인한다.

#### 1-2. 방화벽 활성화 및 허용 포트

```bash
sudo ufw status verbose
```

| 항목 | 설정 |
|---|---|
| Status | active |
| Incoming | deny |
| Outgoing | allow |
| 22/TCP | 기본 차단 |
| 20022/TCP | SSH 허용 |
| 15034/TCP | Agent 앱 통신 허용 |
| 기타 인바운드 포트 | 기본 차단 |

#### 1-3. 사용자 및 그룹 구성

```bash
id agent-admin
id agent-dev
id agent-test
sudo -u agent-test ls /home/agent-admin/agent-app/api_keys
```

| 사용자 | agent-common | agent-core | API 키 접근 |
|---|---|---|---|
| agent-admin | O | O | 허용 |
| agent-dev | O | O | 허용 |
| agent-test | O | X | 차단 |

agent-test의 Permission denied 출력이 정상 결과다.

#### 1-4. Agent 앱 실행

터미널 2: agent-admin 계정으로 전환(이미 전환했다면 생략) 후 앱을 실행한다.

```bash
sudo -iu agent-admin
```

```bash
$AGENT_HOME/agent-app
```

사용자 계정, 환경변수, 필수 파일 및 키, 포트 사용 가능 여부, 로그 기록 권한까지 5단계 [OK]를 통과하고 Agent READY가 출력되는지 확인한다. 앱은 CPU와 메모리 부하를 변화시킨다. 실행 중인 터미널은 유지한다.

#### 1-5. 정상 및 비정상 모니터링

터미널 3: agent-admin 계정으로 실행한다.

```bash
$AGENT_HOME/bin/monitor.sh
echo $?
```

정상 상태에서는 프로세스, 포트, 방화벽 설정과 CPU/MEM/DISK 사용률을 출력한다. 정상적으로 로그를 기록하면 종료 코드 0이다. 자원 임계값 초과는 경고다.

터미널 2에서 Ctrl+C로 앱을 종료하고 터미널 3에서 같은 명령을 재실행한다. 프로세스가 없을 경우 오류 및 종료 코드 1을 확인한다. 포트가 LISTEN 상태가 아니어도 exit 1이다. 앱 종료 시연은 프로세스 미존재 검증이며 포트 미리스닝 조건은 별도 검증 대상이다. 시연 후 터미널 2에서 앱을 재실행한다.

#### 1-6. 로그 누적 기록

```bash
tail -n 10 /var/log/agent-app/monitor.log
```

로그 예시:

```text
[2026-12-30 11:26:42] PID:2491 CPU:4.3% MEM:15.5% DISK_USED:43%
```

날짜, 시간, PID, 자원 사용률을 일정한 형식으로 누적한다.

#### 1-7. Cron 자동 실행

```bash
crontab -l
tail -f /var/log/agent-app/monitor.log
```

```cron
* * * * * /home/agent-admin/agent-app/bin/monitor.sh >/dev/null 2>>/var/log/agent-app/monitor_error.log
```

매분 자동 실행되며 정상 상태에서 새 로그가 추가되는 것을 확인한다. 오류는 monitor_error.log에 누적된다. Ctrl+C로 tail을 종료해도 Cron은 계속 실행된다.

#### 1-8. 로그 용량 관리

터미널 1:

```bash
cat /etc/logrotate.d/agent-app
sudo logrotate -d /etc/logrotate.d/agent-app
```

size 10M은 용량 기준, rotate 9는 과거 로그 9개(현재 포함 최대 10개), create 660은 새 로그 권한 설정, copytruncate는 기존 앱 로그를 복사 후 비우는 방식이다. -d는 실제 파일 변경 없이 동작을 확인한다. 10MB를 넘는 순간이 아니라 logrotate가 실행되는 시점에 검사한다. 실제 회전 결과는 [08_logrotate.txt](results/08_logrotate.txt) 참고.

### 평가 항목 2. 구현 방식 및 기술적 이해

#### 2-1. 프로세스 및 포트 확인 명령과 선택 이유

```bash
pgrep -n -x agent-app
ss -ltn
```

pgrep은 이름으로 PID를 검색한다. -n은 가장 최근 프로세스, -x는 정확한 이름 일치다. ps와 grep 조합처럼 grep 자신을 추가로 걸러낼 필요가 없다. ss는 소켓 검사 도구이며 -l은 LISTEN, -t는 TCP, -n은 숫자 출력이다. netstat을 별도로 설치할 필요가 없다. 프로세스가 살아 있어도 포트가 열려 있지 않을 수 있어 두 조건을 따로 검사한다. 현재 코드는 포트 소유 PID와 실제 응답까지 검증하지는 않는다.

#### 2-2. CPU/MEM/DISK 추출 방식

| 자원 | 명령 | 계산 방식 | 경고 조건 |
|---|---|---|---|
| CPU | top -bn2 -d1 | 두 번째 샘플에서 100 - idle | 20% 초과 |
| MEM | free | (전체 - available) / 전체 × 100 | 10% 초과 |
| DISK | df -P / | 루트 파일시스템 사용률 | 80% 초과 |

CPU와 메모리의 소수점 비교는 awk를 이용한다. 측정값은 앱만의 사용량이 아닌 서버 전체 사용량이다. 로그 형식을 고정하면 시간별 비교와 파싱, 시각화에 유리하다.

#### 2-3. 소유자와 실행자 권한 정책

```bash
sudo ls -l /home/agent-admin/agent-app/bin/monitor.sh
```

| 권한 750 | 의미 |
|---|---|
| 소유자 agent-dev: 7 | 읽기, 쓰기, 실행 |
| 그룹 agent-core: 5 | 읽기, 실행 |
| 기타 사용자: 0 | 접근 불가 |

개발자는 코드를 관리하고, 운영자 agent-admin은 읽고 실행한다. Cron도 agent-admin 계정으로 실행한다. 앱 운영 계정에 시스템 sudo 권한을 부여하지 않았다.

#### 2-4. 용량 기반 로그 관리 구현

monitor.sh는 로그 기록, logrotate는 보존 및 회전을 담당하도록 분리했다. 스크립트를 수정하지 않고도 보존 정책을 변경할 수 있다. 10MB 기준으로 회전하며 과거 9개를 보관한다.

### 평가 항목 3. 보안 및 운영 원리

#### 3-1. SSH 포트 변경과 Root 접속 차단 이유

기본 포트 대상 무작위 접속 시도를 줄이고 최고 권한 계정으로 직접 원격 접속하는 것을 막는다. 포트 스캔으로 변경된 포트도 발견할 수 있으므로 포트 변경만으로 보안이 보장되지 않는다. 공개키 인증과 접근 IP 제한을 함께 적용하면 보안을 강화할 수 있다.

#### 3-2. API 키와 로그 접근 제한 이유

최소 권한 원칙에 따라 agent-test는 공용 영역에만 접근하고 API 키 및 로그는 agent-core로 제한한다. 민감한 정보 유출과 로그 변조 위험을 줄인다. setgid(2770)는 파일 그룹 상속을 지원하고 기본 ACL은 그룹의 파일 공유를 지원한다.

#### 3-3. 경고와 비정상 종료를 분리한 이유

| 상태 | 처리 |
|---|---|
| 프로세스 없음 | 오류 및 exit 1 |
| 포트 미리스닝 | 오류 및 exit 1 |
| UFW 활성화 설정 없음 | 경고 및 모니터링 계속 |
| 자원 임계값 초과 | 경고 및 모니터링 계속 |

필수 서비스 조건에 문제가 있으면 종료한다. 방화벽 설정 문제나 임계값 초과만으로 서비스가 중단됐다고 단정할 수 없으므로 기록을 계속한다. 현재 monitor.sh는 /etc/ufw/ufw.conf의 ENABLED 값을 확인하며 실제 규칙은 sudo ufw status verbose로 별도 확인한다.

#### 3-4. 리다이렉션과 로그 누적

| 기호 | 의미 |
|---|---|
| > | 표준 출력 덮어쓰기 |
| >> | 표준 출력 누적 |
| 2> | 표준 오류 덮어쓰기 |
| 2>> | 표준 오류 누적 |
| >/dev/null | 표준 출력 버리기 |

과거 기록을 유지해야 하므로 >>로 누적한다. Cron의 2>>는 오류 누적에 사용한다. 현재 임계값 경고 문구는 일반 출력이어서 Cron 실행 시 버려지지만 측정값은 monitor.log에 기록된다. 경고 기록 및 알림은 개선 사항이다.

### 평가 항목 4. 응용 및 장애 대응

#### 4-1. Nginx 모니터링으로 변경한다면?

| 항목 | 기존 | 변경 예시 |
|---|---|---|
| APP | agent-app | nginx |
| PORT | 15034 | 80 또는 443 |
| LOG | /var/log/agent-app/monitor.log | 별도 모니터링 로그 |
| 임계값 | 기존 값 | 운영 환경에 맞게 조정 |

master PID가 필요하면 pgrep -o -x nginx 등을 사용한다. 방화벽과 로그 권한도 맞춰야 한다. curl로 실제 HTTP 응답을 검사하면 리스닝 확인만 하는 것보다 정확하다.

#### 4-2. 프로세스는 살아 있지만 포트가 열리지 않는다면?

원인 후보는 초기화 실패 또는 지연, 포트 설정 오류, 포트 충돌, 바인딩 실패, 앱 내부 오류이다.

1. pgrep -a agent-app으로 프로세스를 확인한다.
2. sudo ss -tlnp로 포트, 바인딩 주소, 소유 프로세스를 확인한다.
3. 앱 로그 및 환경변수를 확인한다.
4. 외부 접속만 실패한다면 방화벽과 바인딩 주소를 확인한다.
5. 원인 해결 후 필요하면 앱을 재시작하고 monitor.sh로 복구를 확인한다.

방화벽은 외부 연결을 막을 수 있지만 자체로 로컬 LISTEN 상태를 없애지는 않는다.

#### 4-3. 로그 급증으로 디스크가 가득 찰 위험이 있다면?

```bash
df -h /
sudo du -sh /var/log/agent-app/*
```

단기: 큰 파일을 찾고 급증 원인을 조사한다. 필요한 기록을 별도 공간에 백업하고 보존 정책에 따라 오래된 로그부터 정리한다. 열린 파일을 삭제해도 프로세스가 참조를 유지하면 공간이 즉시 회수되지 않을 수 있으므로 주의한다. 작업 후 용량을 다시 확인한다.

중장기: logrotate 검사 주기와 보관 정책 점검, 디스크 경고 및 운영자 알림 개선, 반복 오류와 불필요한 로그 감소, 저장 공간 확장 및 외부 로그 보관.

### 시연 체크리스트

- [ ] SSH 포트 및 root 접속 차단 확인
- [ ] UFW 활성화 및 허용 포트 확인
- [ ] 계정, 그룹 및 API 키 접근 권한 확인
- [ ] 부팅 5단계 [OK] 및 Agent READY 확인
- [ ] 정상 모니터링 및 자원 경고 확인
- [ ] 앱 종료 후 exit 1 확인 및 앱 재실행
- [ ] Cron 매분 실행 및 로그 누적 확인
- [ ] logrotate 설정 및 회전 결과 설명
- [ ] 구현 원리 및 장애 대응 설명
