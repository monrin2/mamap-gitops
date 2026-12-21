#!/usr/bin/env bash
# EKS 클러스터(컨텍스트 mamap-eks)에 Argo CD를 설치하고 Application 8개를 등록한다.
#   dev  4개: 자동 Sync + Self-heal (git이 바뀌면 바로 배포)
#   prod 4개: 수동 Sync (Argo CD 화면이나 아래 안내의 명령으로 Sync 해야 배포)
# 사용법: ./scripts/eks-bootstrap.sh <읽기 전용 deploy key의 개인키 파일 경로>
#   예:   ./scripts/eks-bootstrap.sh ~/.ssh/mamap-gitops-argocd
# 준비:   1) mamap 루트에서 ./infra/aws/p6-up.sh
#         2) KUBE_CONTEXT=mamap-eks ./scripts/secrets.sh dev   와   ... secrets.sh prod
#         3) 이 저장소의 변경이 GitHub main에 push돼 있어야 한다. Argo CD는 push된 커밋만 읽는다
# 다시 실행해도 된다.
export KUBE_CONTEXT=mamap-eks
source "$(dirname "$0")/_common.sh"
need kubectl; need_cluster
ARGOCD_VERSION=v3.6.4
KEY_FILE="${1:?사용법: ./scripts/eks-bootstrap.sh <deploy key 개인키 파일 경로>}"
[ -f "$KEY_FILE" ] || { echo "개인키 파일이 없습니다: $KEY_FILE"; exit 1; }

echo "--- 네임스페이스와 Secret 확인"
for ns in dev prod; do
  k create namespace "$ns" --dry-run=client -o yaml | k apply -f -
  k -n "$ns" get secret mamap-secrets >/dev/null 2>&1 || { echo "$ns 에 Secret mamap-secrets 가 없습니다. 먼저 KUBE_CONTEXT=$CTX ./scripts/secrets.sh $ns 를 실행하세요"; exit 1; }
done

echo "--- Argo CD $ARGOCD_VERSION 설치"
k create namespace argocd --dry-run=client -o yaml | k apply -f -
# CRD가 커서 일반 apply 는 annotation 크기 제한에 걸린다. server-side apply 를 쓴다
k apply -n argocd --server-side --force-conflicts -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml" >/dev/null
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
k apply -n argocd -f argocd/eks/
sleep 20
k -n argocd get applications

cat <<MSG

dev 는 자동으로 배포됩니다. 2~3분 뒤:
  kubectl --context $CTX -n argocd get applications      (dev-* 가 Synced / Healthy)
  ./scripts/eks-check.sh dev

prod 는 OutOfSync 로 남아 있는 것이 정상입니다. Sync 방법:
  화면:  kubectl --context $CTX -n argocd port-forward svc/argocd-server 8081:443  →  https://localhost:8081 (사용자 admin)
         prod-infra 를 먼저 SYNC 하고, 나머지 prod-* 를 SYNC
  초기 admin 비밀번호:
         kubectl --context $CTX -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
  그 뒤: ./scripts/eks-check.sh prod

끝나면 반드시 mamap 루트에서:  AWS_PROFILE=nyogtha ./infra/aws/p6-down.sh
MSG
