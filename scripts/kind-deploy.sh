#!/usr/bin/env bash
# MySQL·Redis를 적용하고 서비스 3개를 helm으로 설치한다(이미 있으면 갱신). values는 envs/kind
# 사용법: ./scripts/kind-deploy.sh             
#         ./scripts/kind-deploy.sh --reset-db   MySQL을 볼륨까지 지우고 처음부터 초기화한다 (DB 데이터가 모두 사라진다)
unset KUBE_CONTEXT   # kind 전용 스크립트. 항상 kind-mamap 컨텍스트를 쓴다
source "$(dirname "$0")/_common.sh"
need kubectl; need helm; need_cluster
k -n "$NS" get secret mamap-secrets >/dev/null 2>&1 || { echo "Secret mamap-secrets 가 없습니다. 먼저 ./scripts/secrets.sh $NS 를 실행하세요"; exit 1; }

if [ "${1:-}" = "--reset-db" ]; then
  read -r -p "kind 클러스터의 $NS MySQL 데이터를 모두 지웁니다. 계속할까요? [y/N] " answer
  [ "$answer" = "y" ] || { echo "중단했습니다"; exit 1; }
  k -n "$NS" delete statefulset mysql --ignore-not-found
  k -n "$NS" delete pvc data-mysql-0 --ignore-not-found
fi

echo "--- MySQL, Redis"
k -n "$NS" apply -k infra
k -n "$NS" rollout status statefulset/mysql --timeout=300s
k -n "$NS" rollout status deployment/redis --timeout=120s

for s in "${SERVICES[@]}"; do
  echo "--- $s"
  h -n "$NS" upgrade --install "$s" charts/service -f "envs/kind/$s.yaml" --wait --timeout 5m
done
k -n "$NS" get pods
echo "완료. ./scripts/kind-check.sh 로 확인하세요"
