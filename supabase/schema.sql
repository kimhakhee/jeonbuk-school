-- ============================================================================
-- 전북스쿨 (Jeonbuk School) Supabase 데이터베이스 스키마 및 RLS 보안 설정
-- 보안·성능 기준:
--   1. 비로그인(anon) 테이블 권한 전면 회수 + 전 테이블 RLS 활성화 (비로그인·미승인 0건 노출)
--   2. SECURITY DEFINER 함수는 비노출 스키마(app_private)에 격리하고 PUBLIC/anon 실행 권한 회수
--   3. 모든 RLS 정책에서 (select auth.uid()), (select app_private.is_approved_teacher()) 캐싱 적용
--   4. 모든 외래키(FK) 컬럼에 인덱스 생성
--   5. 교직원 이메일·개인 할 일은 user_private 테이블에 격리 (타 회원 조회 불가)
--   6. 신고 3회 누적 시 게시글·댓글 자동 숨김(is_hidden = true)
-- ============================================================================

create extension if not exists pgcrypto;
create schema if not exists app_private;

-- 1. 허용 교직원 이메일 도메인
create table if not exists public.allowed_domains (
  domain text primary key check (domain = lower(trim(domain)) and position('@' in domain) = 0),
  auto_approve boolean not null default true,
  memo text not null default '',
  created_at timestamptz not null default now()
);

insert into public.allowed_domains (domain, auto_approve, memo)
values
  ('jbedu.kr', true, '전북교육포털 / JB메신저 교직원 웹메일'),
  ('jbe.go.kr', true, '전북특별자치도교육청 기관 메일')
on conflict (domain) do nothing;

-- 2. 공개 프로필 (이메일 미저장: 타 승인 교사에게는 별명·시군·역할만 노출)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null default '전북쌤' check (char_length(trim(nickname)) between 1 and 12),
  region text not null default '전주' check (region in ('전주','군산','익산','정읍','남원','김제','완주','진안','무주','장수','임실','순창','고창','부안','운영')),
  role text not null default 'member' check (role in ('member','admin')),
  status text not null default 'pending' check (status in ('pending','approved','blocked')),
  onboarded boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 3. 비공개 개인 데이터 (본인·관리자만 조회: 이메일, 나의 할 일)
create table if not exists public.user_private (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null default '',
  todos jsonb not null default '[{"x":"생활기록부 한 번 더 살펴보기","d":0},{"x":"교실 사물함 정리","d":0},{"x":"따뜻한 차 한잔 마시기","d":1}]'::jsonb,
  updated_at timestamptz not null default now()
);

-- 4. 비노출 스키마(app_private) 권한 검사 함수
create or replace function app_private.is_approved_teacher()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and status = 'approved'
  );
$$;

create or replace function app_private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'admin' and status = 'approved'
  );
$$;

revoke all on schema app_private from public, anon;
grant usage on schema app_private to authenticated;
revoke execute on function app_private.is_approved_teacher() from public, anon;
revoke execute on function app_private.is_admin() from public, anon;
grant execute on function app_private.is_approved_teacher() to authenticated;
grant execute on function app_private.is_admin() to authenticated;

-- 5. 프로필 권한·상태 임의 변경 차단 트리거
create or replace function app_private.guard_profile_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is not null and not (select app_private.is_admin()) then
    if new.role is distinct from old.role
       or new.status is distinct from old.status
       or new.region = '운영' then
      raise exception '권한 또는 승인 상태는 관리자만 변경할 수 있습니다.';
    end if;
  end if;
  new.nickname := trim(new.nickname);
  new.updated_at := now();
  return new;
end;
$$;

revoke execute on function app_private.guard_profile_update() from public, anon, authenticated;

drop trigger if exists trg_guard_profile_update on public.profiles;
create trigger trg_guard_profile_update
before update on public.profiles
for each row execute function app_private.guard_profile_update();

-- 6. 신규 가입·이메일 인증 완료 시 전북교육청 웹메일 도메인 검사 및 자동 승인 트리거
create or replace function app_private.handle_auth_user_sync()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_domain text;
  v_auto boolean := false;
  v_status text := 'pending';
begin
  v_domain := lower(split_part(coalesce(new.email, ''), '@', 2));
  select auto_approve into v_auto
  from public.allowed_domains
  where domain = v_domain;

  if coalesce(v_auto, false) and new.email_confirmed_at is not null then
    v_status := 'approved';
  end if;

  insert into public.profiles (id, nickname, region, status)
  values (new.id, '전북쌤', '전주', v_status)
  on conflict (id) do update
    set status = case
      when public.profiles.status = 'blocked' then 'blocked'
      when public.profiles.status = 'approved' then 'approved'
      else excluded.status
    end,
    updated_at = now();

  insert into public.user_private (id, email)
  values (new.id, coalesce(new.email, ''))
  on conflict (id) do update
    set email = excluded.email,
        updated_at = now();

  return new;
end;
$$;

revoke execute on function app_private.handle_auth_user_sync() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert or update of email_confirmed_at, email on auth.users
for each row execute function app_private.handle_auth_user_sync();

-- 7. 게시글 테이블 및 FK 인덱스
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles(id) on delete cascade,
  board text not null check (board in ('talk','grade','work','qna','files','meet')),
  category text not null check (char_length(trim(category)) between 1 and 24),
  title text not null default '' check (char_length(title) <= 80),
  body text not null check (char_length(trim(body)) between 1 and 5000),
  link_url text not null default '' check (link_url = '' or (char_length(link_url) <= 300 and link_url ~* '^https?://\S+$')),
  author_name text not null default '전북쌤' check (char_length(trim(author_name)) between 1 and 12),
  author_region text not null default '전주',
  is_notice boolean not null default false,
  is_hidden boolean not null default false,
  like_count integer not null default 0 check (like_count >= 0),
  comment_count integer not null default 0 check (comment_count >= 0),
  report_count integer not null default 0 check (report_count >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint posts_title_required check (board = 'talk' or char_length(trim(title)) >= 1)
);

create index if not exists idx_posts_author_id on public.posts (author_id);
create index if not exists idx_posts_board_created on public.posts (board, is_notice desc, created_at desc);

create or replace function app_private.guard_post_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_nick text;
  v_reg text;
begin
  select nickname, region into v_nick, v_reg from public.profiles where id = (select auth.uid());
  if tg_op = 'INSERT' then
    if (select auth.uid()) is not null then
      new.author_id := (select auth.uid());
      new.author_name := coalesce(v_nick, '전북쌤');
      new.author_region := coalesce(v_reg, '전주');
    end if;
    new.like_count := 0;
    new.comment_count := 0;
    new.report_count := 0;
    if (select auth.uid()) is not null and not (select app_private.is_admin()) then
      new.is_notice := false;
      new.is_hidden := false;
    end if;
  elsif tg_op = 'UPDATE' then
    if (select auth.uid()) is not null and not (select app_private.is_admin()) then
      if new.author_id is distinct from old.author_id
         or new.is_notice is distinct from old.is_notice
         or new.is_hidden is distinct from old.is_hidden
         or new.like_count is distinct from old.like_count
         or new.comment_count is distinct from old.comment_count
         or new.report_count is distinct from old.report_count then
        raise exception '허용되지 않은 게시글 속성 변경입니다.';
      end if;
    end if;
    new.updated_at := now();
  end if;
  return new;
end;
$$;

revoke execute on function app_private.guard_post_write() from public, anon, authenticated;

drop trigger if exists trg_guard_post_write on public.posts;
create trigger trg_guard_post_write
before insert or update on public.posts
for each row execute function app_private.guard_post_write();

-- 8. 댓글 테이블 및 FK 인덱스
create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  author_id uuid not null references public.profiles(id) on delete cascade,
  author_name text not null default '전북쌤' check (char_length(trim(author_name)) between 1 and 12),
  body text not null check (char_length(trim(body)) between 1 and 500),
  is_edited boolean not null default false,
  is_hidden boolean not null default false,
  report_count integer not null default 0 check (report_count >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_comments_post_created on public.comments (post_id, created_at asc);
create index if not exists idx_comments_author_id on public.comments (author_id);

create or replace function app_private.guard_comment_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_nick text;
begin
  select nickname into v_nick from public.profiles where id = (select auth.uid());
  if tg_op = 'INSERT' then
    if (select auth.uid()) is not null then
      new.author_id := (select auth.uid());
      new.author_name := coalesce(v_nick, '전북쌤');
    end if;
    new.is_edited := false;
    new.is_hidden := false;
    new.report_count := 0;
  elsif tg_op = 'UPDATE' then
    if (select auth.uid()) is not null and not (select app_private.is_admin()) then
      if new.author_id is distinct from old.author_id
         or new.post_id is distinct from old.post_id
         or new.is_hidden is distinct from old.is_hidden
         or new.report_count is distinct from old.report_count then
        raise exception '허용되지 않은 댓글 속성 변경입니다.';
      end if;
      new.is_edited := true;
    end if;
    new.updated_at := now();
  end if;
  return new;
end;
$$;

revoke execute on function app_private.guard_comment_write() from public, anon, authenticated;

drop trigger if exists trg_guard_comment_write on public.comments;
create trigger trg_guard_comment_write
before insert or update on public.comments
for each row execute function app_private.guard_comment_write();

create or replace function app_private.sync_post_comment_count()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pid uuid;
begin
  v_pid := coalesce(new.post_id, old.post_id);
  update public.posts
  set comment_count = (
    select count(*) from public.comments
    where post_id = v_pid and not is_hidden
  )
  where id = v_pid;
  return null;
end;
$$;

revoke execute on function app_private.sync_post_comment_count() from public, anon, authenticated;

drop trigger if exists trg_sync_comment_count on public.comments;
create trigger trg_sync_comment_count
after insert or update of is_hidden or delete on public.comments
for each row execute function app_private.sync_post_comment_count();

-- 9. 공감 & 스크랩 테이블 및 FK 인덱스
create table if not exists public.post_likes (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create index if not exists idx_post_likes_user_id on public.post_likes (user_id);

create or replace function app_private.sync_post_like_count()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pid uuid;
begin
  v_pid := coalesce(new.post_id, old.post_id);
  update public.posts
  set like_count = (select count(*) from public.post_likes where post_id = v_pid)
  where id = v_pid;
  return null;
end;
$$;

revoke execute on function app_private.sync_post_like_count() from public, anon, authenticated;

drop trigger if exists trg_sync_like_count on public.post_likes;
create trigger trg_sync_like_count
after insert or delete on public.post_likes
for each row execute function app_private.sync_post_like_count();

create table if not exists public.post_scraps (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create index if not exists idx_post_scraps_user_id on public.post_scraps (user_id);

-- 10. 신고 테이블 및 3회 누적 자동 숨김 트리거
create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  target_type text not null check (target_type in ('post','comment')),
  target_id uuid not null,
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null check (char_length(trim(reason)) between 2 and 200),
  resolved boolean not null default false,
  created_at timestamptz not null default now(),
  unique (target_type, target_id, reporter_id)
);

create index if not exists idx_reports_reporter_id on public.reports (reporter_id);
create index if not exists idx_reports_target on public.reports (target_type, target_id);

create or replace function app_private.handle_report_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cnt integer;
begin
  select count(*) into v_cnt
  from public.reports
  where target_type = new.target_type and target_id = new.target_id and not resolved;

  if new.target_type = 'post' then
    update public.posts
    set report_count = v_cnt,
        is_hidden = case when v_cnt >= 3 and not is_notice then true else is_hidden end
    where id = new.target_id;
  else
    update public.comments
    set report_count = v_cnt,
        is_hidden = case when v_cnt >= 3 then true else is_hidden end
    where id = new.target_id;
  end if;
  return null;
end;
$$;

revoke execute on function app_private.handle_report_insert() from public, anon, authenticated;

drop trigger if exists trg_handle_report_insert on public.reports;
create trigger trg_handle_report_insert
after insert on public.reports
for each row execute function app_private.handle_report_insert();

-- ============================================================================
-- 11. 최소 권한 부여 (anon 전면 차단) 및 전 테이블 RLS 정책
-- ============================================================================
grant usage on schema public to authenticated;
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;

alter table public.allowed_domains enable row level security;
alter table public.profiles enable row level security;
alter table public.user_private enable row level security;
alter table public.posts enable row level security;
alter table public.comments enable row level security;
alter table public.post_likes enable row level security;
alter table public.post_scraps enable row level security;
alter table public.reports enable row level security;

-- allowed_domains
drop policy if exists "domains_admin_all" on public.allowed_domains;
create policy "domains_admin_all" on public.allowed_domains
  for all to authenticated
  using ((select app_private.is_admin()))
  with check ((select app_private.is_admin()));

-- profiles
drop policy if exists "profiles_select" on public.profiles;
create policy "profiles_select" on public.profiles
  for select to authenticated
  using (id = (select auth.uid()) or (select app_private.is_approved_teacher()) or (select app_private.is_admin()));

drop policy if exists "profiles_update" on public.profiles;
create policy "profiles_update" on public.profiles
  for update to authenticated
  using (id = (select auth.uid()) or (select app_private.is_admin()))
  with check (id = (select auth.uid()) or (select app_private.is_admin()));

-- user_private
drop policy if exists "private_select" on public.user_private;
create policy "private_select" on public.user_private
  for select to authenticated
  using (id = (select auth.uid()) or (select app_private.is_admin()));

drop policy if exists "private_update" on public.user_private;
create policy "private_update" on public.user_private
  for update to authenticated
  using (id = (select auth.uid()) or (select app_private.is_admin()))
  with check (id = (select auth.uid()) or (select app_private.is_admin()));

-- posts
drop policy if exists "posts_select" on public.posts;
create policy "posts_select" on public.posts
  for select to authenticated
  using ((select app_private.is_approved_teacher()) and (not is_hidden or author_id = (select auth.uid()) or (select app_private.is_admin())));

drop policy if exists "posts_insert" on public.posts;
create policy "posts_insert" on public.posts
  for insert to authenticated
  with check ((select app_private.is_approved_teacher()) and author_id = (select auth.uid()));

drop policy if exists "posts_update" on public.posts;
create policy "posts_update" on public.posts
  for update to authenticated
  using (((select app_private.is_approved_teacher()) and author_id = (select auth.uid())) or (select app_private.is_admin()))
  with check (((select app_private.is_approved_teacher()) and author_id = (select auth.uid())) or (select app_private.is_admin()));

drop policy if exists "posts_delete" on public.posts;
create policy "posts_delete" on public.posts
  for delete to authenticated
  using (((select app_private.is_approved_teacher()) and author_id = (select auth.uid())) or (select app_private.is_admin()));

-- comments
drop policy if exists "comments_select" on public.comments;
create policy "comments_select" on public.comments
  for select to authenticated
  using ((select app_private.is_approved_teacher()) and (not is_hidden or author_id = (select auth.uid()) or (select app_private.is_admin())));

drop policy if exists "comments_insert" on public.comments;
create policy "comments_insert" on public.comments
  for insert to authenticated
  with check ((select app_private.is_approved_teacher()) and author_id = (select auth.uid()));

drop policy if exists "comments_update" on public.comments;
create policy "comments_update" on public.comments
  for update to authenticated
  using (((select app_private.is_approved_teacher()) and author_id = (select auth.uid())) or (select app_private.is_admin()))
  with check (((select app_private.is_approved_teacher()) and author_id = (select auth.uid())) or (select app_private.is_admin()));

drop policy if exists "comments_delete" on public.comments;
create policy "comments_delete" on public.comments
  for delete to authenticated
  using (((select app_private.is_approved_teacher()) and author_id = (select auth.uid())) or (select app_private.is_admin()));

-- post_likes & post_scraps
drop policy if exists "likes_select" on public.post_likes;
create policy "likes_select" on public.post_likes
  for select to authenticated
  using ((select app_private.is_approved_teacher()));

drop policy if exists "likes_insert" on public.post_likes;
create policy "likes_insert" on public.post_likes
  for insert to authenticated
  with check ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

drop policy if exists "likes_delete" on public.post_likes;
create policy "likes_delete" on public.post_likes
  for delete to authenticated
  using ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

drop policy if exists "scraps_select" on public.post_scraps;
create policy "scraps_select" on public.post_scraps
  for select to authenticated
  using ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

drop policy if exists "scraps_insert" on public.post_scraps;
create policy "scraps_insert" on public.post_scraps
  for insert to authenticated
  with check ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

drop policy if exists "scraps_delete" on public.post_scraps;
create policy "scraps_delete" on public.post_scraps
  for delete to authenticated
  using ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

-- reports
drop policy if exists "reports_select" on public.reports;
create policy "reports_select" on public.reports
  for select to authenticated
  using ((select app_private.is_admin()));

drop policy if exists "reports_insert" on public.reports;
create policy "reports_insert" on public.reports
  for insert to authenticated
  with check ((select app_private.is_approved_teacher()) and reporter_id = (select auth.uid()));

drop policy if exists "reports_update" on public.reports;
create policy "reports_update" on public.reports
  for update to authenticated
  using ((select app_private.is_admin()))
  with check ((select app_private.is_admin()));

drop policy if exists "reports_delete" on public.reports;
create policy "reports_delete" on public.reports
  for delete to authenticated
  using ((select app_private.is_admin()));
