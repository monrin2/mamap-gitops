-- USER DB 초기 데이터. 빈 DB에서 user-service와 account-service가 동작하는 데 필요한 최소 기준 데이터다.
-- 사용자 행은 넣지 않는다(관리자 1명은 30-admin-user.sh가 넣는다).
-- 코드와 맞춘 값:
--   role     : PermissionKeys의 ADMIN / MANAGER / USER / GUEST
--   feature  : @PreAuthorize가 검사하는 SEARCH / REGIST / PERMISSION_MANAGE
--   menu     : account-service HeaderAuthenticationFilter가 menu_path + "/**" 로 요청 경로를 매칭한다
-- 권한은 부서(DEV) 단위로만 준다. 판정은 POSITION → DEPARTMENT → USER 순으로 병합된다(PermissionChecker).
SET NAMES utf8mb4;
USE `USER`;

INSERT INTO role (role_code, role_name, description, is_active, created_at, updated_at) VALUES
('ADMIN',   '관리자',      '시스템 전체 관리 권한', 1, NOW(6), NOW(6)),
('MANAGER', '매니저',      '관리 화면 접근 권한',   1, NOW(6), NOW(6)),
('USER',    '일반 사용자', '기본 서비스 이용 권한', 1, NOW(6), NOW(6)),
('GUEST',   '게스트',      '제한된 열람 권한',      1, NOW(6), NOW(6));

INSERT INTO department (dept_code, dept_name, is_active, created_at, updated_at) VALUES
('DEV',   '개발팀', 1, NOW(6), NOW(6)),
('HR',    '인사팀', 1, NOW(6), NOW(6)),
('SALES', '영업팀', 1, NOW(6), NOW(6));

INSERT INTO position (position_code, position_name, is_active, created_at, updated_at) VALUES
('STAFF',    '사원', 1, NOW(6), NOW(6)),
('DEPUTY',   '대리', 1, NOW(6), NOW(6)),
('MANAGER',  '과장', 1, NOW(6), NOW(6)),
('DIRECTOR', '부장', 1, NOW(6), NOW(6));

INSERT INTO feature (feature_code, feature_name, description, is_active, created_at, updated_at) VALUES
('SEARCH',            '조회',      '목록/상세 조회 기능',        1, NOW(6), NOW(6)),
('REGIST',            '등록',      '신규 데이터 등록 기능',      1, NOW(6), NOW(6)),
('PERMISSION_MANAGE', '권한 관리', '메뉴·기능 권한 관리 기능',   1, NOW(6), NOW(6));

-- menu_code는 varchar(10)
INSERT INTO menu (menu_code, menu_name, menu_path, sort_order, parent_id, is_active, created_at, updated_at) VALUES
('ACCT_MGMT', 'ACCOUNT_MANAGEMENT', '/api/account', 1, NULL, 1, NOW(6), NOW(6));

INSERT INTO menu_feature (menu_id, feature_id, is_active, created_at, updated_at)
SELECT m.id, f.id, 1, NOW(6), NOW(6)
FROM menu m JOIN feature f ON f.feature_code IN ('SEARCH', 'REGIST')
WHERE m.menu_code = 'ACCT_MGMT';

-- 개발팀(DEV)에 계좌 메뉴와 기능 3개 허용
INSERT INTO menu_permission (target_type, target_id, menu_id, permission_type, is_active, created_at, updated_at)
SELECT 'DEPARTMENT', d.id, m.id, 'ALLOW', 1, NOW(6), NOW(6)
FROM department d JOIN menu m ON m.menu_code = 'ACCT_MGMT'
WHERE d.dept_code = 'DEV';

INSERT INTO feature_permission (target_type, target_id, feature_id, permission_type, is_active, created_at, updated_at)
SELECT 'DEPARTMENT', d.id, f.id, 'ALLOW', 1, NOW(6), NOW(6)
FROM department d JOIN feature f ON f.feature_code IN ('SEARCH', 'REGIST', 'PERMISSION_MANAGE')
WHERE d.dept_code = 'DEV';
