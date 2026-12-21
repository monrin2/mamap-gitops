# mamap-gitops

mamap 서비스의 배포 설정 저장소입니다. 클러스터에 무엇을 배포할지는 이 저장소의 `main`이 정합니다.

| 폴더 | 내용 |
| --- | --- |
| `charts/service/` | 서비스 공통 Helm 차트 (Deployment, Service) |
| `envs/kind/` | 로컬 kind용 values. 맥에서 빌드한 이미지 `mamap/<서비스>:kind` |
| `envs/dev/` | dev용 values. ECR 이미지, `image.tag`는 서비스 저장소의 CI가 커밋 SHA로 갱신 |
| `envs/prod/` | prod용 values. `image.tag`는 `v*` 태그 때 CI가 PR로 갱신 |
| `infra/` | MySQL, Redis (Kustomize). DB 초기화 SQL 복사본 포함 |
| `argocd/kind/` | kind용 Argo CD Application 4개 |
| `argocd/eks/` | EKS용 Argo CD Application 8개 (dev 자동 Sync, prod 수동 Sync) |
| `scripts/` | kind 검증 스크립트 |
| `secrets/` | Secret에 넣을 값. `*.env`는 git에 올리지 않음 |

## 준비

- 도구: Docker Desktop(메모리 6GB 이상 권장), kind, kubectl, helm
- 이 저장소는 `mamap/gitops/`에 둡니다. 다른 위치면 스크립트 앞에 `MAMAP_HOME=<mamap 루트>`를 붙입니다.
- 스크립트에 실행 권한이 없으면 `chmod +x scripts/*.sh`
- `secrets/dev.env.example`을 `secrets/dev.env`로 복사해 값을 채웁니다. `mamap/docker/k8s-check.env`와 형식이 같습니다.

스크립트의 `kubectl`·`helm` 명령은 모두 `kind-mamap` 컨텍스트로만 실행됩니다.

## kind 검증 1단계: helm으로 직접 배포

```bash
./scripts/lint.sh          # 차트와 매니페스트 문법 검사 (클러스터 불필요)
./scripts/kind-up.sh       # 클러스터 mamap, 네임스페이스 dev
./scripts/kind-images.sh   # jar·이미지 빌드, 클러스터에 적재
./scripts/secrets.sh dev   # Secret mamap-secrets
./scripts/kind-deploy.sh   # MySQL·Redis, 서비스 3개
./scripts/kind-check.sh    # 로그인·계좌 조회, 메모리 사용량
```

- 서비스 코드를 고친 뒤: `./scripts/kind-images.sh` (이미지를 다시 넣고 Pod를 재시작)
- values나 차트를 고친 뒤: `./scripts/kind-deploy.sh`
- Secret의 DB 비밀번호나 초기화 SQL을 바꾼 뒤: `./scripts/kind-deploy.sh --reset-db` (DB 데이터 삭제)

## kind 검증 2단계: Argo CD

1. 이 저장소를 GitHub `main`에 push합니다. Argo CD는 push된 커밋만 읽습니다.
2. 읽기 전용 deploy key를 만들어 공개키를 저장소 Settings → Deploy keys에 등록합니다.
   ```bash
   ssh-keygen -t ed25519 -f ~/.ssh/mamap-gitops-argocd -N ""
   ```
3. `./scripts/argocd-kind.sh ~/.ssh/mamap-gitops-argocd`

이후에는 `envs/kind/*.yaml`을 고쳐 push하면 Argo CD가 반영합니다(기본 확인 주기 3분). 이 단계부터 `kind-deploy.sh`로 서비스를 설치하지 않습니다.

연습할 것:

- Sync: `envs/kind/user-service.yaml`에 `replicas: 2`를 추가해 push → Pod 2개
- Self-heal: `kubectl --context kind-mamap -n dev scale deployment user-service --replicas=3` → git 값으로 복귀
- 롤백: 위 커밋을 `git revert` 후 push → Pod 1개

## EKS (P6)

클러스터 생성과 삭제는 `mamap/infra/aws/`의 `p6-up.sh`, `p6-down.sh`로 합니다. 떠 있는 동안 시간당 약 $0.36이 과금되므로 연습이 끝나면 반드시 지웁니다.

준비 (비용 없음):

1. `envs/dev/gateway-service.yaml`, `envs/prod/gateway-service.yaml`의 `ingress.inboundCidrs`에 내 공인 IP를 넣습니다. 확인: `curl -s https://checkip.amazonaws.com` → `"<IP>/32"`
2. `secrets/prod.env`를 만듭니다 (`dev.env`와 다른 값).
3. `./scripts/lint.sh` 후 커밋, push.

생성부터 삭제까지:

```bash
# mamap 루트에서
AWS_PROFILE=nyogtha ./infra/aws/p6-up.sh            # 과금 시작. 15~20분

# mamap/gitops 에서
KUBE_CONTEXT=mamap-eks ./scripts/secrets.sh dev
KUBE_CONTEXT=mamap-eks ./scripts/secrets.sh prod
./scripts/eks-bootstrap.sh ~/.ssh/mamap-gitops-argocd  # Argo CD, Application 8개
./scripts/eks-check.sh dev                            # dev는 자동 배포
./scripts/eks-check.sh prod                           # prod는 Argo CD에서 Sync 한 뒤

# mamap 루트에서
AWS_PROFILE=nyogtha ./infra/aws/p6-down.sh          # 삭제 후 남은 리소스 조회까지
```

| 환경 | values | Application | Sync | ALB 포트 |
| --- | --- | --- | --- | --- |
| dev | `envs/dev` | `argocd/eks/dev-*` | 자동, Self-heal | 80 |
| prod | `envs/prod` | `argocd/eks/prod-*` | 수동 | 8080 |

kind용 스크립트(`kind-*.sh`, `argocd-kind.sh`)는 항상 `kind-mamap` 컨텍스트만, EKS용(`eks-*.sh`)은 항상 `mamap-eks` 컨텍스트만 씁니다.

## DB 초기화 SQL

원본은 `mamap/db/init`입니다. 원본을 고친 뒤 `./scripts/sync-db-init.sh`로 복사하고 커밋합니다. `infra/mysql/init/`의 파일을 직접 고치지 않습니다.

## 정리

```bash
kind delete cluster --name mamap
```
