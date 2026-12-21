#!/usr/bin/env bash
# kind 클러스터 mamap 과 네임스페이스 dev 를 만든다. 이미 있으면 건너뛴다.
# 사용법: ./scripts/kind-up.sh
# 삭제:   kind delete cluster --name mamap   (클러스터 안의 DB 데이터도 함께 지워진다)
unset KUBE_CONTEXT   # kind 전용 스크립트. 항상 kind-mamap 컨텍스트를 쓴다
source "$(dirname "$0")/_common.sh"
need kind; need kubectl

if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  echo "있음   kind 클러스터 $CLUSTER"
else
  kind create cluster --config kind/kind-config.yaml
fi
# Docker Desktop 을 시작하면 노드 컨테이너가 자동으로 뜨게 한다 (kind 기본값은 on-failure:1)
docker update --restart always "${CLUSTER}-control-plane" >/dev/null \
  && echo "설정   ${CLUSTER}-control-plane 재시작 정책 always"
k create namespace "$NS" --dry-run=client -o yaml | k apply -f -
k get nodes
