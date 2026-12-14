#!/usr/bin/env bash
# 클러스터 없이 차트와 매니페스트를 검사한다. 커밋 전에 실행한다.
# 사용법: ./scripts/lint.sh
source "$(dirname "$0")/_common.sh"
need helm; need kubectl
fail=0
for e in kind dev prod; do
  for s in "${SERVICES[@]}"; do
    if helm lint charts/service -f "envs/$e/$s.yaml" >/dev/null && helm template "$s" charts/service -f "envs/$e/$s.yaml" >/dev/null; then
      echo "OK   envs/$e/$s.yaml"
    else
      echo "FAIL envs/$e/$s.yaml"; helm template "$s" charts/service -f "envs/$e/$s.yaml" 2>&1 | tail -5; fail=1
    fi
  done
done
if kubectl kustomize infra >/dev/null; then echo "OK   infra (kustomize)"; else echo "FAIL infra (kustomize)"; fail=1; fi
exit "$fail"
