-- 교원단체 게시판 추가: 기존 데이터·권한·보안 정책은 변경하지 않습니다.
-- 운영 배포 전 이 트랜잭션을 먼저 적용하세요.
begin;
alter table public.posts drop constraint if exists posts_board_check;
alter table public.posts add constraint posts_board_check
  check (board in ('talk','grade','work','qna','files','meet','union'));
commit;
