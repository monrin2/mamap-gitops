# 스크립트 공통 설정. 직접 실행하지 않고 다른 스크립트가 source 한다.
# 모든 kubectl·helm 명령은 정해진 컨텍스트 하나로만 실행한다. 현재 컨텍스트가 무엇이든 다른 클러스터를 건드리지 않는다.
#   기본값: kind 클러스터(kind-mamap)
#   EKS:    KUBE_CONTEXT=mamap-eks 를 앞에 붙인다 (secrets.sh). eks-*.sh 는 스스로 mamap-eks 를 쓰고, kind-*.sh 는 항상 kind 를 쓴다.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

CLUSTER=mamap
CTX="${KUBE_CONTEXT:-kind-${CLUSTER}}"
NS=dev
SERVICES=(user-service account-service gateway-service)   # 배포 순서: 호출받는 쪽부터
MAMAP_HOME="${MAMAP_HOME:-$(cd .. && pwd)}"               # mamap 루트. 기본값은 이 저장소의 상위 폴더

k() { kubectl --context "$CTX" "$@"; }
h() { helm --kube-context "$CTX" "$@"; }

need() { command -v "$1" >/dev/null 2>&1 || { echo "$1 이(가) 설치돼 있지 않습니다"; exit 1; }; }
need_cluster() {
  if [ "$CTX" = "kind-${CLUSTER}" ]; then
    kind get clusters 2>/dev/null | grep -qx "$CLUSTER" || { echo "kind 클러스터 '$CLUSTER' 가 없습니다. 먼저 ./scripts/kind-up.sh 를 실행하세요"; exit 1; }
  else
    k get namespace >/dev/null 2>&1 || { echo "컨텍스트 '$CTX' 의 클러스터에 접속하지 못했습니다. EKS라면 mamap 루트에서 ./infra/aws/p6-up.sh 를 먼저 실행하고, SSO 로그인이 만료됐는지 확인하세요"; exit 1; }
  fi
}
