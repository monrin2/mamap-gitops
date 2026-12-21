#!/usr/bin/env bash
# EKS에 배포된 환경을 ALB를 거쳐 확인한다: 배포된 이미지, 로그인·계좌 조회, Pod별 메모리.
# 사용법: ./scripts/eks-check.sh dev     (ALB 포트 80)
#         ./scripts/eks-check.sh prod    (ALB 포트 8080)
# ALB는 envs/<환경>/gateway-service.yaml 의 inboundCidrs 에 적은 IP에서만 접근된다. 연결이 안 되면 내 공인 IP가 바뀌었는지 확인한다.
export KUBE_CONTEXT=mamap-eks
source "$(dirname "$0")/_common.sh"
need kubectl; need curl; need_cluster
NS="${1:?사용법: ./scripts/eks-check.sh <dev|prod>}"
case "$NS" in dev) PORT=80 ;; prod) PORT=8080 ;; *) echo "dev 또는 prod 를 지정하세요"; exit 1 ;; esac
ENV_FILE="secrets/${NS}.env"

echo "--- [$CTX / $NS] 배포된 이미지"
k -n "$NS" get deployments -o 'custom-columns=NAME:.metadata.name,READY:.status.readyReplicas,IMAGE:.spec.template.spec.containers[0].image'
for s in "${SERVICES[@]}"; do
  if k -n "$NS" rollout status "deployment/$s" --timeout=180s >/dev/null; then echo "OK   $s Ready"; else echo "FAIL $s 가 Ready 가 아닙니다. kubectl --context $CTX -n $NS describe pod -l app.kubernetes.io/name=$s"; exit 1; fi
done

echo "--- ALB"
HOST=""
for _ in $(seq 1 30); do
  HOST=$(k -n "$NS" get ingress gateway-service -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
  [ -n "$HOST" ] && break
  sleep 10
done
[ -n "$HOST" ] || { echo "Ingress에 ALB 주소가 없습니다. kubectl --context $CTX -n $NS describe ingress gateway-service 의 Events 를 확인하세요"; exit 1; }
BASE="http://${HOST}:${PORT}"
echo "$BASE"

HEADERS=$(mktemp); trap 'rm -f "$HEADERS"' EXIT
code=000
for _ in $(seq 1 36); do   # ALB가 만들어지고 DNS가 퍼질 때까지 최대 6분
  code=$(curl -s -m 5 -o /dev/null -w '%{http_code}' "${BASE}/actuator/health/readiness" || true)
  [ "$code" = "200" ] && break
  sleep 10
done
echo "gateway readiness → $code  (200이어야 정상)"
[ "$code" = "200" ] || { echo "ALB에 연결하지 못했습니다. 내 공인 IP($(curl -s -m 5 https://checkip.amazonaws.com || echo '확인 실패'))가 inboundCidrs 와 같은지 확인하세요"; exit 1; }
echo "gateway /actuator/env → $(curl -s -m 5 -o /dev/null -w '%{http_code}' "${BASE}/actuator/env")  (200이 아니어야 정상)"

ADMIN_EMAIL=$(sed -n "s/^ADMIN_EMAIL=//p" "$ENV_FILE" 2>/dev/null | tr -d "'\"")
if [ -z "$ADMIN_EMAIL" ]; then
  echo "$ENV_FILE 에 ADMIN_EMAIL 이 없어 로그인 확인은 건너뜁니다"
else
  echo "주의: HTTP라 비밀번호가 평문으로 전송됩니다. 연습용 비밀번호만 쓰세요"
  read -r -s -p "관리자($ADMIN_EMAIL) 비밀번호: " ADMIN_PASSWORD; echo
  # 쿠키가 Secure라 HTTP에서는 쿠키 대신 Authorization 헤더로 토큰을 보낸다
  LOGIN_CODE=$(curl -s -m 10 -o /dev/null -D "$HEADERS" -w '%{http_code}' -X POST "${BASE}/api/user/auth/login" \
    -H 'Content-Type: application/json' \
    --data "$(printf '{"email":"%s","password":"%s"}' "$ADMIN_EMAIL" "$ADMIN_PASSWORD")")
  echo "로그인 → $LOGIN_CODE  (200이어야 정상)"
  TOKEN=$(sed -n 's/^[Ss]et-[Cc]ookie: mamap_access_token=\([^;]*\).*/\1/p' "$HEADERS" | head -1)
  if [ -n "$TOKEN" ]; then
    echo "계좌 조회 → $(curl -s -m 10 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $TOKEN" "${BASE}/api/account/user/1")  (200이면 메뉴·기능 권한까지 통과)"
  else
    echo "FAIL 액세스 토큰 쿠키를 받지 못했습니다"
  fi
fi
echo "토큰 없이 계좌 조회 → $(curl -s -m 10 -o /dev/null -w '%{http_code}' "${BASE}/api/account/user/1")  (401이어야 정상)"

echo "--- 메모리 사용량 (컨테이너 cgroup 기준, MiB)"
mem() {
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
k -n "$NS" get pods -o 'custom-columns=NAME:.metadata.name,RESTARTS:.status.containerStatuses[0].restartCount,LAST_EXIT:.status.containerStatuses[0].lastState.terminated.reason,NODE:.spec.nodeName'
