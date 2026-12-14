#!/usr/bin/env bash
# secrets/<네임스페이스>.env 를 읽어 Secret mamap-secrets 를 만든다(있으면 갱신). 값은 화면에 출력하지 않는다.
# 사용법: ./scripts/secrets.sh dev
# 주의: DB 비밀번호와 관리자 정보는 MySQL 볼륨이 비어 있을 때 한 번만 쓰인다. 나중에 바꾸면 ./scripts/kind-deploy.sh --reset-db 가 필요하다
source "$(dirname "$0")/_common.sh"
need kubectl; need_cluster
TARGET_NS="${1:?사용법: ./scripts/secrets.sh <네임스페이스>   예: ./scripts/secrets.sh dev}"
ENV_FILE="secrets/${TARGET_NS}.env"
[ -f "$ENV_FILE" ] || { echo "$ENV_FILE 이 없습니다. secrets/dev.env.example 을 복사해 값을 채우세요"; exit 1; }

REQUIRED=(MYSQL_ROOT_PASSWORD USER_DB_PASSWORD ACCOUNT_DB_PASSWORD JWT_SECRET INTERNAL_JWT_SECRET CSRF_TOKEN_SECRET)

# KEY=값 줄만 남기고, 값을 감싼 따옴표를 벗긴다 (kubectl 은 따옴표를 값의 일부로 넣는다)
CLEAN=$(mktemp); chmod 600 "$CLEAN"; trap 'rm -f "$CLEAN"' EXIT
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in ''|\#*) continue ;; esac
  key="${line%%=*}"; val="${line#*=}"
  [ "$key" != "$line" ] || continue
  case "$val" in
    \'*\') val="${val#\'}"; val="${val%\'}" ;;
    \"*\") val="${val#\"}"; val="${val%\"}" ;;
  esac
  [ -n "$val" ] || continue
  printf '%s=%s\n' "$key" "$val" >> "$CLEAN"
done < "$ENV_FILE"

for key in "${REQUIRED[@]}"; do
  grep -q "^${key}=" "$CLEAN" || { echo "$ENV_FILE 에 $key 값이 없습니다"; exit 1; }
done
if grep -q "^ADMIN_PASSWORD_HASH=<" "$CLEAN"; then echo "ADMIN_PASSWORD_HASH 가 예시 값 그대로입니다"; exit 1; fi

k create namespace "$TARGET_NS" --dry-run=client -o yaml | k apply -f -
k -n "$TARGET_NS" create secret generic mamap-secrets --from-env-file="$CLEAN" --dry-run=client -o yaml | k apply -f -
echo "Secret mamap-secrets ($TARGET_NS) 키: $(cut -d= -f1 "$CLEAN" | tr '\n' ' ')"
