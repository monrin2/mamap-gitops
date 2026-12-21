#!/usr/bin/env bash
# kind에 배포된 서비스를 확인한다: Pod 상태, 게이트웨이 경유 로그인·계좌 조회, Pod별 메모리 사용량.
# 사용법: ./scripts/kind-check.sh            (관리자 비밀번호를 물어본다)
unset KUBE_CONTEXT   # kind 전용 스크립트. 항상 kind-mamap 컨텍스트를 쓴다
source "$(dirname "$0")/_common.sh"
need kubectl; need curl; need_cluster
PORT=18080
ENV_FILE="secrets/${NS}.env"

for s in "${SERVICES[@]}"; do
  if k -n "$NS" rollout status "deployment/$s" --timeout=180s >/dev/null; then echo "OK   $s Ready"; else echo "FAIL $s 가 Ready 가 아닙니다. kubectl --context $CTX -n $NS describe pod -l app.kubernetes.io/name=$s"; exit 1; fi
done

kubectl --context "$CTX" -n "$NS" port-forward svc/gateway-service "${PORT}:8080" >/dev/null 2>&1 &
PF_PID=$!
HEADERS=$(mktemp)
trap 'kill "$PF_PID" 2>/dev/null || true; wait "$PF_PID" 2>/dev/null || true; rm -f "$HEADERS"' EXIT
code=000
for _ in $(seq 1 20); do
  code=$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:${PORT}/actuator/health/readiness" || true)
  [ "$code" = "200" ] && break
  sleep 1
done
echo "gateway readiness → $code  (200이어야 정상)"
[ "$code" = "200" ] || { echo "게이트웨이에 연결하지 못했습니다. 포트 ${PORT} 가 이미 쓰이고 있는지 확인하세요"; exit 1; }
echo "gateway /actuator/env → $(curl -s -o /dev/null -w '%{http_code}' "http://localhost:${PORT}/actuator/env")  (200이 아니어야 정상)"

ADMIN_EMAIL=$(sed -n "s/^ADMIN_EMAIL=//p" "$ENV_FILE" 2>/dev/null | tr -d "'\"")
if [ -z "$ADMIN_EMAIL" ]; then
  echo "$ENV_FILE 에 ADMIN_EMAIL 이 없어 로그인 확인은 건너뜁니다"
else
  read -r -s -p "관리자($ADMIN_EMAIL) 비밀번호: " ADMIN_PASSWORD; echo
  # dev 프로필은 쿠키가 Secure라 HTTP에서는 쿠키 대신 Authorization 헤더로 토큰을 보낸다
  LOGIN_CODE=$(curl -s -o /dev/null -D "$HEADERS" -w '%{http_code}' -X POST "http://localhost:${PORT}/api/user/auth/login" \
    -H 'Content-Type: application/json' \
    --data "$(printf '{"email":"%s","password":"%s"}' "$ADMIN_EMAIL" "$ADMIN_PASSWORD")")
  echo "로그인 → $LOGIN_CODE  (200이어야 정상)"
  TOKEN=$(sed -n 's/^[Ss]et-[Cc]ookie: mamap_access_token=\([^;]*\).*/\1/p' "$HEADERS" | head -1)
  if [ -n "$TOKEN" ]; then
    echo "계좌 조회 → $(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $TOKEN" "http://localhost:${PORT}/api/account/user/1")  (200이면 메뉴·기능 권한까지 통과)"
  else
    echo "FAIL 액세스 토큰 쿠키를 받지 못했습니다"
  fi
fi
echo "토큰 없이 계좌 조회 → $(curl -s -o /dev/null -w '%{http_code}' "http://localhost:${PORT}/api/account/user/1")  (401이어야 정상)"

echo "--- 메모리 사용량 (컨테이너 cgroup 기준, MiB)"
# 사용 = 앱(힙·메타스페이스 등 회수할 수 없는 메모리) + 파일 캐시(jar 등, 부족하면 커널이 회수) + 기타.
# limit 초과로 강제 종료되는지는 '앱' 값이 좌우한다. 여유는 앱 값을 기준으로 본다.
mem() {  # 대상(deploy/이름 또는 statefulset/이름)
  local cur lim stat anon file lim_txt
  cur=$(k -n "$NS" exec "$1" -- sh -c 'cat /sys/fs/cgroup/memory.current 2>/dev/null || cat /sys/fs/cgroup/memory/memory.usage_in_bytes' 2>/dev/null || true)
  lim=$(k -n "$NS" exec "$1" -- sh -c 'cat /sys/fs/cgroup/memory.max 2>/dev/null || cat /sys/fs/cgroup/memory/memory.limit_in_bytes' 2>/dev/null || true)
  stat=$(k -n "$NS" exec "$1" -- sh -c 'cat /sys/fs/cgroup/memory.stat 2>/dev/null || cat /sys/fs/cgroup/memory/memory.stat' 2>/dev/null || true)
  case "$cur" in ''|*[!0-9]*) echo "$1: 읽지 못함"; return ;; esac
  case "$lim" in ''|*[!0-9]*) lim_txt="제한 없음" ;; *) lim_txt="limit $((lim / 1048576))" ;; esac
  anon=$(printf '%s\n' "$stat" | awk '$1=="anon"||$1=="rss"{print $2; exit}')
  file=$(printf '%s\n' "$stat" | awk '$1=="file"||$1=="cache"{print $2; exit}')
  case "$anon$file" in ''|*[!0-9]*) echo "$1: 사용 $((cur / 1048576)) / $lim_txt"; return ;; esac
  echo "$1: 사용 $((cur / 1048576)) (앱 $((anon / 1048576)) + 파일 캐시 $((file / 1048576))) / $lim_txt"
}
for s in "${SERVICES[@]}"; do mem "deploy/$s"; done
mem statefulset/mysql
mem deploy/redis
echo "재시작 횟수:"
k -n "$NS" get pods -o 'custom-columns=NAME:.metadata.name,RESTARTS:.status.containerStatuses[0].restartCount,LAST_EXIT:.status.containerStatuses[0].lastState.terminated.reason' 
