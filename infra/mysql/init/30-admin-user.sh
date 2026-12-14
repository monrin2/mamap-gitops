#!/bin/bash
# 초기 관리자 계정 1개를 넣는다 (role ADMIN, 부서 DEV, 직급 DIRECTOR).
# 이메일과 비밀번호 해시는 MySQL 컨테이너의 환경변수에서 받는다(파일에 적지 않는다).
#   ADMIN_EMAIL          관리자 로그인 이메일
#   ADMIN_PASSWORD_HASH  BCrypt 해시. 루트에서 ./gradlew -q :user-service:bcryptHash -Pvalue=<비밀번호> 로 만든다
# 두 값이 없으면 관리자를 만들지 않고 넘어간다.
(
set -eu
if [ -z "${ADMIN_EMAIL:-}" ] || [ -z "${ADMIN_PASSWORD_HASH:-}" ]; then
  echo "[init] ADMIN_EMAIL / ADMIN_PASSWORD_HASH 가 없어 관리자 계정을 만들지 않습니다"
  exit 0
fi

# 값을 SQL 문자열에 넣으므로 형식을 먼저 확인한다
if ! printf '%s' "${ADMIN_EMAIL}" | grep -Eq '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'; then
  echo "[init] ADMIN_EMAIL 형식이 올바르지 않습니다" >&2; exit 1
fi
if ! printf '%s' "${ADMIN_PASSWORD_HASH}" | grep -Eq '^\$2[aby]\$[0-9]{2}\$[./A-Za-z0-9]{53}$'; then
  echo "[init] ADMIN_PASSWORD_HASH 가 BCrypt 해시 형식이 아닙니다 (env 파일에서는 작은따옴표로 감싸야 \$ 가 보존됩니다)" >&2; exit 1
fi

MYSQL_PWD="${MYSQL_ROOT_PASSWORD}" mysql -uroot --default-character-set=utf8mb4 <<SQL
USE \`USER\`;
INSERT INTO user (email, password, user_name, status, login_failed_count, role_id, dept_id, position_id, created_at, updated_at)
SELECT '${ADMIN_EMAIL}', '${ADMIN_PASSWORD_HASH}', '관리자', 'ACTIVE', 0,
       (SELECT id FROM role WHERE role_code = 'ADMIN'),
       (SELECT id FROM department WHERE dept_code = 'DEV'),
       (SELECT id FROM position WHERE position_code = 'DIRECTOR'),
       NOW(6), NOW(6)
WHERE NOT EXISTS (SELECT 1 FROM user WHERE email = '${ADMIN_EMAIL}');
SQL
echo "[init] 초기 관리자 계정 생성 완료"
)
