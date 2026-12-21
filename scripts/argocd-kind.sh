#!/usr/bin/env bash
# kind 클러스터에 Argo CD를 설치하고, helm으로 직접 설치했던 서비스를 Argo CD 관리로 넘긴다.
# 사용법: ./scripts/argocd-kind.sh <읽기 전용 deploy key의 개인키 파일 경로>
#   예:   ./scripts/argocd-kind.sh ~/.ssh/mamap-gitops-argocd
# 준비:   1) 이 저장소가 GitHub(monrin2/mamap-gitops)의 main에 push돼 있어야 한다. Argo CD는 push된 커밋만 읽는다
#         2) ssh-keygen -t ed25519 -f ~/.ssh/mamap-gitops-argocd -N "" 로 키를 만들고,
#            공개키(.pub)를 저장소 Settings → Deploy keys 에 등록한다 (Allow write access 는 체크하지 않는다)
unset KUBE_CONTEXT   # kind 전용 스크립트. 항상 kind-mamap 컨텍스트를 쓴다
source "$(dirname "$0")/_common.sh"
need kubectl; need helm; need_cluster
ARGOCD_VERSION=v3.6.4
KEY_FILE="${1:?사용법: ./scripts/argocd-kind.sh <deploy key 개인키 파일 경로>}"
[ -f "$KEY_FILE" ] || { echo "개인키 파일이 없습니다: $KEY_FILE"; exit 1; }

echo "--- helm으로 설치한 서비스를 내린다 (같은 리소스를 helm과 Argo CD가 함께 관리하지 않게)"
for s in "${SERVICES[@]}"; do
  if h -n "$NS" status "$s" >/dev/null 2>&1; then h -n "$NS" uninstall "$s" --wait; fi
done

echo "--- Argo CD $ARGOCD_VERSION 설치"
k create namespace argocd --dry-run=client -o yaml | k apply -f -
# CRD가 커서 일반 apply 는 annotation 크기 제한에 걸린다. server-side apply 를 쓴다
k apply -n argocd --server-side --force-conflicts -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
k -n argocd rollout status deployment/argocd-server --timeout=300s
k -n argocd rollout status deployment/argocd-repo-server --timeout=300s
k -n argocd rollout status statefulset/argocd-application-controller --timeout=300s

echo "--- 저장소 자격 증명 등록 (읽기 전용 deploy key)"
k -n argocd create secret generic repo-mamap-gitops \
  --from-literal=type=git \
  --from-literal=url=git@github.com:monrin2/mamap-gitops.git \
  --from-file=sshPrivateKey="$KEY_FILE" \
  --dry-run=client -o yaml | k apply -f -
k -n argocd label secret repo-mamap-gitops argocd.argoproj.io/secret-type=repository --overwrite

echo "--- Application 적용"
k apply -n argocd -f argocd/kind/
sleep 5
k -n argocd get applications

cat <<MSG

Argo CD 화면:
  kubectl --context $CTX -n argocd port-forward svc/argocd-server 8081:443
  https://localhost:8081  (사용자 admin, 인증서 경고는 무시)
초기 admin 비밀번호 확인:
  kubectl --context $CTX -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
상태 확인:
  kubectl --context $CTX -n argocd get applications
서비스가 다시 뜬 뒤 ./scripts/kind-check.sh 로 확인하세요.
MSG
