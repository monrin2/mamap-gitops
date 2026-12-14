#!/usr/bin/env bash
# DB 초기화 파일을 원본(mamap/db/init)에서 infra/mysql/init 으로 복사한다. 원본을 고친 뒤 실행하고 커밋한다.
# 사용법: ./scripts/sync-db-init.sh
# 이미 초기화된 MySQL에는 다시 적용되지 않는다. 반영하려면 ./scripts/kind-deploy.sh --reset-db
source "$(dirname "$0")/_common.sh"
SRC="$MAMAP_HOME/db/init"
FILES=(05-create-accounts.sh 10-user-schema.sql 11-account-schema.sql 20-user-seed.sql 30-admin-user.sh)
[ -d "$SRC" ] || { echo "원본 폴더가 없습니다: $SRC (MAMAP_HOME 으로 지정하세요)"; exit 1; }

changed=0
for f in "${FILES[@]}"; do
  [ -f "$SRC/$f" ] || { echo "원본에 $f 가 없습니다. infra/mysql/kustomization.yaml 의 목록과 맞는지 확인하세요"; exit 1; }
  if cmp -s "$SRC/$f" "infra/mysql/init/$f"; then
    echo "같음   $f"
  else
    cp "$SRC/$f" "infra/mysql/init/$f"; echo "복사   $f"; changed=1
  fi
done
extra=$(cd "$SRC" && ls | grep -E '\.(sql|sh)$' | grep -vxF -f <(printf '%s\n' "${FILES[@]}") || true)
[ -z "$extra" ] || echo "주의: 원본에 목록에 없는 파일이 있습니다: $extra (이 스크립트와 kustomization.yaml 에 추가해야 배포됩니다)"
[ "$changed" = 0 ] && echo "변경 없음" || echo "바뀐 파일을 커밋하세요"
