#!/usr/bin/env bash
# 서비스 3개의 jar와 이미지를 맥에서 빌드해 kind 클러스터에 넣는다. 태그는 mamap/<서비스>:kind
# 사용법: ./scripts/kind-images.sh            (mamap 루트가 상위 폴더가 아니면 MAMAP_HOME=<경로> 를 앞에 붙인다)
# ECR 이미지는 amd64라 arm64 맥의 kind에서는 쓰지 않는다.
unset KUBE_CONTEXT   # kind 전용 스크립트. 항상 kind-mamap 컨텍스트를 쓴다
source "$(dirname "$0")/_common.sh"
need docker; need kind; need_cluster
[ -x "$MAMAP_HOME/gradlew" ] || { echo "mamap 루트를 찾지 못했습니다: $MAMAP_HOME (MAMAP_HOME 으로 지정하세요)"; exit 1; }

(cd "$MAMAP_HOME" && ./gradlew :gateway-service:bootJar :user-service:bootJar :account-service:bootJar)
for s in "${SERVICES[@]}"; do
  docker build -t "mamap/$s:kind" "$MAMAP_HOME/$s"
  kind load docker-image "mamap/$s:kind" --name "$CLUSTER"
done

# 같은 태그를 다시 넣었을 때는 Pod를 새로 띄워야 새 이미지가 쓰인다
for s in "${SERVICES[@]}"; do
  if k -n "$NS" get deployment "$s" >/dev/null 2>&1; then
    k -n "$NS" rollout restart deployment "$s"
  fi
done
echo "완료. 처음이면 ./scripts/secrets.sh dev 다음에 ./scripts/kind-deploy.sh 를 실행하세요"
