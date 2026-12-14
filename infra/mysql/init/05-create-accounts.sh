#!/bin/bash
# 서비스 DB 계정을 만든다. 비밀번호는 MySQL 컨테이너의 환경변수에서 받는다(파일에 적지 않는다).
#   USER_DB_PASSWORD     mamap_user 계정 비밀번호  = user-service의 DB_PASSWORD
#   ACCOUNT_DB_PASSWORD  mamap_account 계정 비밀번호 = account-service의 DB_PASSWORD
# MySQL 공식 이미지가 데이터 폴더가 비어 있는 첫 기동 때만 실행한다.
# 실행 권한이 없으면 엔트리포인트가 이 파일을 source 하므로, 셸 옵션이 밖으로 새지 않게 서브셸에서 돈다.
(
set -eu
: "${USER_DB_PASSWORD:?USER_DB_PASSWORD가 필요합니다}"
: "${ACCOUNT_DB_PASSWORD:?ACCOUNT_DB_PASSWORD가 필요합니다}"

# 비밀번호를 SQL 문자열에 넣으므로 따옴표와 역슬래시는 허용하지 않는다
case "${USER_DB_PASSWORD}${ACCOUNT_DB_PASSWORD}" in
  *\'*|*\\*) echo "[init] DB 비밀번호에 작은따옴표나 역슬래시를 쓸 수 없습니다" >&2; exit 1 ;;
esac

# 권한은 DML만 준다. dev는 ddl-auto: validate, prd는 none이라 서비스가 테이블을 만들거나 바꾸지 않는다
MYSQL_PWD="${MYSQL_ROOT_PASSWORD}" mysql -uroot --default-character-set=utf8mb4 <<SQL
CREATE USER IF NOT EXISTS 'mamap_user'@'%' IDENTIFIED BY '${USER_DB_PASSWORD}';
CREATE USER IF NOT EXISTS 'mamap_account'@'%' IDENTIFIED BY '${ACCOUNT_DB_PASSWORD}';
GRANT SELECT, INSERT, UPDATE, DELETE ON \`USER\`.* TO 'mamap_user'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON \`ACCOUNT\`.* TO 'mamap_account'@'%';
SQL
echo "[init] 서비스 DB 계정 생성 완료 (mamap_user, mamap_account)"
)
