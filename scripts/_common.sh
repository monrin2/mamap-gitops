# 스크립트 공통 설정. 직접 실행하지 않고 다른 스크립트가 source 한다.
# 모든 kubectl·helm 명령은 kind 클러스터(kind-mamap) 컨텍스트로만 실행한다. 현재 컨텍스트가 무엇이든 다른 클러스터를 건드리지 않는다.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

CLUSTER=mamap
CTX="kind-${CLUSTER}"
NS=dev
SERVICES=(user-service account-service gateway-service)   # 배포 순서: 호출받는 쪽부터
MAMAP_HOME="${MAMAP_HOME:-$(cd .. && pwd)}"               # mamap 루트. 기본값은 이 저장소의 상위 폴더

k() { kubectl --context "$CTX" "$@"; }
h() { helm --kube-context "$CTX" "$@"; }

need() { command -v "$1" >/dev/null 2>&1 || { echo "$1 이(가) 설치돼 있지 않습니다"; exit 1; }; }
need_cluster() {
  kind get clusters 2>/dev/null | grep -qx "$CLUSTER" || { echo "kind 클러스터 '$CLUSTER' 가 없습니다. 먼저 ./scripts/kind-up.sh 를 실행하세요"; exit 1; }
}
