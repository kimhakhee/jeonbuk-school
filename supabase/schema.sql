-- ============================================================================
-- 전북스쿨 (Jeonbuk School) Supabase 데이터베이스·스토리지 스키마 및 RLS 보안 설정 (v3)
-- 보안·성능 기준:
--   1. 비로그인(anon) 테이블·뷰 권한 전면 회수 + 전 테이블 RLS 활성화 (비로그인·미승인 0건 노출)
--   2. SECURITY DEFINER 함수는 비노출 스키마(app_private)에 격리하고 PUBLIC/anon 실행 권한 회수
--   3. 모든 RLS 정책에서 (select auth.uid()), (select app_private.is_approved_teacher()) 캐싱 적용
--   4. 모든 외래키(FK) 컬럼에 인덱스 생성
--   5. 교직원 이메일·개인 할 일은 user_private 테이블에 격리 (타 회원 조회 불가)
--   6. 익명 작성(is_anon) 시 DB 저장값과 security_invoker 뷰(posts_feed, comments_feed)에서
--      작성자 ID 미노출(is_own 불리언만 반환) 및 '익명쌤 / 비공개' 마스킹 강제
--   7. 비공개 첨부파일 버킷(attachments, 15MB 제한, 안전 확장자 화이트리스트 RLS)
--   8. 댓글·1단계 대댓글(parent_id) 알림(notifications) 자동 생성 및 신고 3회 누적 자동 숨김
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
  ('jbedu.kr', true, '전북교육포털 / JB메신저 교직원 웹메일')
on conflict (domain) do nothing;

-- JB웹메일만 사용: 기존 회원은 삭제하지 않고, 다른 도메인의 신규 인증과 이메일 변경을 DB에서 차단한다.
delete from public.allowed_domains where domain <> 'jbedu.kr';

create or replace function app_private.guard_jb_webmail()
returns trigger
language plpgsql
security definer
set search_path = ''
as $
begin
  if coalesce(new.email,'') !~* '^[^@[:space:]]+@jbedu[.]kr

-- 2. 공개 프로필 (이메일 미저장: 타 승인 교사에게는 별명·시군·역할만 노출)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null default '전북쌤' check (char_length(trim(nickname)) between 1 and 12),
  school_level text not null default '초등' check (school_level in ('유치원','초등','중등','고등')),
  region text not null default '전주' check (region in ('전주','군산','익산','정읍','남원','김제','완주','진안','무주','장수','임실','순창','고창','부안','운영')),
  role text not null default 'member' check (role in ('member','admin')),
  status text not null default 'pending' check (status in ('pending','approved','blocked')),
  onboarded boolean not null default false,
  nickname_changed_at timestamptz,
  has_icon boolean not null default false,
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
  -- RLS must verify the user's current confirmed email, not only historical approval.
  select exists (
    select 1 from public.profiles p
    join auth.users u on u.id = p.id
    join public.allowed_domains d on d.domain = lower(split_part(coalesce(u.email, ''), '@', 2))
    where p.id = (select auth.uid()) and p.status = 'approved'
      and u.email_confirmed_at is not null
  );
$$;

create or replace function app_private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select app_private.is_approved_teacher()) and exists (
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

-- 5. 프로필 권한·상태 임의 변경 차단 및 비익명 작성자명 동기화 트리거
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
  v_valid boolean := false;
  v_status text := 'pending';
begin
  v_domain := lower(split_part(coalesce(new.email, ''), '@', 2));
  select true, auto_approve into v_valid, v_auto
  from public.allowed_domains
  where domain = v_domain;
  v_valid := coalesce(v_valid, false) and new.email_confirmed_at is not null;

  if v_valid and coalesce(v_auto, false) then
    v_status := 'approved';
  end if;

  insert into public.profiles (id, nickname, region, status)
  values (new.id, '전북쌤', '전주', v_status)
  on conflict (id) do update
    set status = case
      when public.profiles.status = 'blocked' then 'blocked'
      when not v_valid then 'pending'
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

-- 7. 게시글 테이블 및 FK·정렬 인덱스 (익명·수정여부·첨부파일 포함)
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  board text not null check (board in ('talk','grade','work','qna','files','meet')),
  category text not null check (char_length(trim(category)) between 1 and 24),
  title text not null default '' check (char_length(title) <= 80),
  body text not null check (char_length(trim(body)) between 1 and 5000),
  link_url text not null default '' check (link_url = '' or (char_length(link_url) <= 300 and link_url ~* '^https?://\S+$')),
  attachments jsonb not null default '[]'::jsonb check (jsonb_typeof(attachments) = 'array' and jsonb_array_length(attachments) <= 5),
  author_name text not null default '전북쌤' check (char_length(trim(author_name)) between 1 and 12),
  author_region text not null default '전주',
  is_anon boolean not null default false,
  is_notice boolean not null default false,
  is_edited boolean not null default false,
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
create index if not exists idx_posts_created_at on public.posts (is_notice desc, created_at desc);

create or replace function app_private.guard_post_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_is_admin boolean := coalesce((select app_private.is_admin()), false);
  v_nick text;
  v_reg text;
begin
  if tg_op = 'INSERT' then
    if v_uid is not null then
      new.author_id := v_uid;
    end if;
    select nickname, region into v_nick, v_reg
    from public.profiles
    where id = new.author_id;

    if v_uid is not null and not v_is_admin then
      new.is_notice := false;
      new.is_hidden := false;
    end if;

    if new.is_notice then
      new.is_anon := false;
    end if;

    if new.is_anon then
      new.author_name := '익명쌤';
      new.author_region := '비공개';
    elsif (v_is_admin or v_uid is null) and new.is_notice and new.author_region = '운영' then
      new.author_name := coalesce(nullif(trim(new.author_name), ''), '전북스쿨');
      new.author_region := '운영';
    else
      new.author_name := coalesce(v_nick, '전북쌤');
      new.author_region := coalesce(v_reg, '전주');
    end if;

    new.is_edited := false;
    new.like_count := 0;
    new.comment_count := 0;
    new.report_count := 0;
  elsif tg_op = 'UPDATE' then
    if v_uid is not null and not v_is_admin then
      if new.author_id is distinct from old.author_id
         or new.is_notice is distinct from old.is_notice
         or new.is_hidden is distinct from old.is_hidden
         or new.like_count is distinct from old.like_count
         or new.comment_count is distinct from old.comment_count
         or new.report_count is distinct from old.report_count then
        raise exception '허용되지 않은 게시글 속성 변경입니다.';
      end if;
    end if;

    if new.is_notice then
      new.is_anon := false;
    end if;

    if new.is_anon then
      new.author_name := '익명쌤';
      new.author_region := '비공개';
    elsif old.is_anon and not new.is_anon then
      select nickname, region into v_nick, v_reg
      from public.profiles
      where id = new.author_id;
      new.author_name := coalesce(v_nick, '전북쌤');
      new.author_region := coalesce(v_reg, '전주');
    else
      new.author_name := coalesce(nullif(trim(new.author_name), ''), old.author_name);
    end if;

    if new.title is distinct from old.title
       or new.body is distinct from old.body
       or new.link_url is distinct from old.link_url
       or new.attachments is distinct from old.attachments then
      new.is_edited := true;
      new.updated_at := now();
    elsif new.category is distinct from old.category
       or new.is_anon is distinct from old.is_anon
       or new.is_notice is distinct from old.is_notice
       or new.is_hidden is distinct from old.is_hidden then
      new.is_edited := old.is_edited;
      new.updated_at := now();
    else
      new.is_edited := old.is_edited;
    end if;
  end if;
  return new;
end;
$$;

revoke execute on function app_private.guard_post_write() from public, anon, authenticated;

drop trigger if exists trg_guard_post_write on public.posts;
create trigger trg_guard_post_write
before insert or update on public.posts
for each row execute function app_private.guard_post_write();

-- 8. 댓글·1단계 대댓글(parent_id) 테이블 및 FK 인덱스
create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  parent_id uuid references public.comments(id) on delete cascade,
  author_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  author_name text not null default '전북쌤' check (char_length(trim(author_name)) between 1 and 12),
  body text not null check (char_length(trim(body)) between 1 and 500),
  is_anon boolean not null default false,
  is_edited boolean not null default false,
  is_hidden boolean not null default false,
  report_count integer not null default 0 check (report_count >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_comments_post_created on public.comments (post_id, created_at asc);
create index if not exists idx_comments_author_id on public.comments (author_id);
create index if not exists idx_comments_parent_id on public.comments (parent_id);

create or replace function app_private.guard_comment_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_is_admin boolean := coalesce((select app_private.is_admin()), false);
  v_nick text;
  v_parent_post uuid;
  v_parent_parent uuid;
begin
  if new.parent_id is not null then
    select post_id, parent_id into v_parent_post, v_parent_parent
    from public.comments
    where id = new.parent_id;

    if v_parent_post is null or v_parent_post is distinct from new.post_id then
      raise exception '원댓글을 찾을 수 없거나 게시글이 일치하지 않습니다.';
    end if;
    if v_parent_parent is not null then
      raise exception '답글에는 다시 답글을 달 수 없습니다.';
    end if;
  end if;

  if tg_op = 'INSERT' then
    if v_uid is not null then
      new.author_id := v_uid;
    end if;
    if new.is_anon then
      new.author_name := '익명쌤';
    else
      select nickname into v_nick from public.profiles where id = new.author_id;
      new.author_name := coalesce(v_nick, '전북쌤');
    end if;
    new.is_edited := false;
    new.is_hidden := false;
    new.report_count := 0;
  elsif tg_op = 'UPDATE' then
    if v_uid is not null and not v_is_admin then
      if new.author_id is distinct from old.author_id
         or new.post_id is distinct from old.post_id
         or new.parent_id is distinct from old.parent_id
         or new.is_hidden is distinct from old.is_hidden
         or new.report_count is distinct from old.report_count then
        raise exception '허용되지 않은 댓글 속성 변경입니다.';
      end if;
    end if;

    if new.is_anon then
      new.author_name := '익명쌤';
    elsif old.is_anon and not new.is_anon then
      select nickname into v_nick from public.profiles where id = new.author_id;
      new.author_name := coalesce(v_nick, '전북쌤');
    end if;

    if new.body is distinct from old.body then
      new.is_edited := true;
      new.updated_at := now();
    else
      new.is_edited := old.is_edited;
    end if;
  end if;
  return new;
end;
$$;

revoke execute on function app_private.guard_comment_write() from public, anon, authenticated;

drop trigger if exists trg_guard_comment_write on public.comments;
create trigger trg_guard_comment_write
before insert or update on public.comments
for each row execute function app_private.guard_comment_write();

create or replace function app_private.sync_profile_author_display()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.nickname is distinct from old.nickname or new.region is distinct from old.region then
    update public.posts
    set author_name = new.nickname,
        author_region = new.region
    where author_id = new.id
      and not is_anon
      and author_region <> '운영';

    update public.comments
    set author_name = new.nickname
    where author_id = new.id
      and not is_anon;
  end if;
  return null;
end;
$$;

revoke execute on function app_private.sync_profile_author_display() from public, anon, authenticated;

drop trigger if exists trg_sync_profile_author_display on public.profiles;
create trigger trg_sync_profile_author_display
after update of nickname, region on public.profiles
for each row execute function app_private.sync_profile_author_display();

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

-- 10. 신고 테이블 및 3회 누적 자동 숨김·해결 재계산 트리거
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

create or replace function app_private.handle_report_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text := coalesce(new.target_type, old.target_type);
  v_tid uuid := coalesce(new.target_id, old.target_id);
  v_cnt integer;
begin
  select count(*) into v_cnt
  from public.reports
  where target_type = v_type and target_id = v_tid and not resolved;

  if v_type = 'post' then
    update public.posts
    set report_count = v_cnt,
        is_hidden = case
          when tg_op = 'INSERT' and v_cnt >= 3 and not is_notice then true
          else is_hidden
        end
    where id = v_tid;
  else
    update public.comments
    set report_count = v_cnt,
        is_hidden = case
          when tg_op = 'INSERT' and v_cnt >= 3 then true
          else is_hidden
        end
    where id = v_tid;
  end if;
  return null;
end;
$$;

revoke execute on function app_private.handle_report_change() from public, anon, authenticated;

drop trigger if exists trg_handle_report_insert on public.reports;
drop trigger if exists trg_handle_report_change on public.reports;
create trigger trg_handle_report_change
after insert or update of resolved or delete on public.reports
for each row execute function app_private.handle_report_change();

-- 11. 알림(notifications) 테이블 및 댓글·답글 자동 알림 트리거
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  post_id uuid not null references public.posts(id) on delete cascade,
  comment_id uuid references public.comments(id) on delete cascade,
  kind text not null check (kind in ('comment','reply')),
  actor_name text not null default '전북쌤' check (char_length(trim(actor_name)) between 1 and 16),
  snippet text not null default '' check (char_length(snippet) <= 100),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_notifications_user_created on public.notifications (user_id, is_read, created_at desc);
create index if not exists idx_notifications_post_id on public.notifications (post_id);
create index if not exists idx_notifications_comment_id on public.notifications (comment_id);

create or replace function app_private.notify_on_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor text := case when new.is_anon then '익명쌤' else new.author_name end;
  v_snip text := left(regexp_replace(trim(new.body), '\s+', ' ', 'g'), 70);
  v_post_author uuid;
  v_parent_author uuid;
begin
  if new.is_hidden then
    return null;
  end if;

  select author_id into v_post_author
  from public.posts
  where id = new.post_id;

  if new.parent_id is not null then
    select author_id into v_parent_author
    from public.comments
    where id = new.parent_id;

    if v_parent_author is not null and v_parent_author is distinct from new.author_id then
      insert into public.notifications (user_id, post_id, comment_id, kind, actor_name, snippet)
      values (v_parent_author, new.post_id, new.id, 'reply', v_actor, v_snip);
    end if;

    if v_post_author is not null
       and v_post_author is distinct from new.author_id
       and v_post_author is distinct from v_parent_author then
      insert into public.notifications (user_id, post_id, comment_id, kind, actor_name, snippet)
      values (v_post_author, new.post_id, new.id, 'comment', v_actor, v_snip);
    end if;
  else
    if v_post_author is not null and v_post_author is distinct from new.author_id then
      insert into public.notifications (user_id, post_id, comment_id, kind, actor_name, snippet)
      values (v_post_author, new.post_id, new.id, 'comment', v_actor, v_snip);
    end if;
  end if;

  return null;
end;
$$;

revoke execute on function app_private.notify_on_comment() from public, anon, authenticated;

drop trigger if exists trg_notify_on_comment on public.comments;
create trigger trg_notify_on_comment
after insert on public.comments
for each row execute function app_private.notify_on_comment();

-- ============================================================================
-- 12. 최소 권한 부여 (anon 전면 차단) 및 전 테이블 RLS 정책
-- ============================================================================
grant usage on schema public to authenticated;
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
revoke insert on public.notifications from authenticated;

alter table public.allowed_domains enable row level security;
alter table public.profiles enable row level security;
alter table public.user_private enable row level security;
alter table public.posts enable row level security;
alter table public.comments enable row level security;
alter table public.post_likes enable row level security;
alter table public.post_scraps enable row level security;
alter table public.reports enable row level security;
alter table public.notifications enable row level security;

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

-- notifications
drop policy if exists "notifications_select" on public.notifications;
create policy "notifications_select" on public.notifications
  for select to authenticated
  using ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

drop policy if exists "notifications_update" on public.notifications;
create policy "notifications_update" on public.notifications
  for update to authenticated
  using ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()))
  with check ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

drop policy if exists "notifications_delete" on public.notifications;
create policy "notifications_delete" on public.notifications
  for delete to authenticated
  using ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

-- ============================================================================
-- 13. 고정 별명제(30일 쿨다운·기본 '전북쌤' 금지·관리자 예외) 및 신규 익명 차단 트리거
-- ============================================================================
create or replace function app_private.good_name(n text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select n ~ '^[가-힣A-Za-z0-9]{2,12}$'
     and n ~ '[가-힣A-Za-z]'
     and n !~ '^[iIlLoO01]+$'
     and lower(n) !~ '(.)\1\1\1|(..)\2\2'
     and n not in ('전북쌤','익명쌤','관리자','운영자','전북스쿨');
$$;

create or replace function app_private.name_policy()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_is_admin boolean := coalesce((select app_private.is_admin()), false);
begin
  if new.nickname is distinct from old.nickname or (new.onboarded and not old.onboarded) then
    if not app_private.good_name(new.nickname) then
      raise exception 'bad_nickname';
    end if;
    if new.nickname is distinct from old.nickname
       and not v_is_admin
       and old.nickname_changed_at > now() - interval '30 days' then
      raise exception 'nickname_cooldown';
    end if;
    if new.nickname is distinct from old.nickname or old.nickname_changed_at is null then
      new.nickname_changed_at := now();
    else
      new.nickname_changed_at := old.nickname_changed_at;
    end if;
  else
    new.nickname_changed_at := old.nickname_changed_at;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_name_policy on public.profiles;
create trigger trg_name_policy
before update on public.profiles
for each row execute function app_private.name_policy();

create or replace function app_private.named_only()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.is_anon then
      raise exception 'anonymous_disabled';
    end if;
    if (select auth.uid()) is not null and not exists (
      select 1 from public.profiles
      where id = new.author_id and app_private.good_name(nickname)
    ) then
      raise exception 'bad_nickname';
    end if;
  elsif new.is_anon is distinct from old.is_anon then
    raise exception 'anonymous_locked';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_named_only on public.posts;
create trigger trg_named_only
before insert or update on public.posts
for each row execute function app_private.named_only();

drop trigger if exists trg_named_only on public.comments;
create trigger trg_named_only
before insert or update on public.comments
for each row execute function app_private.named_only();

revoke execute on function app_private.good_name(text) from public, anon, authenticated;
revoke execute on function app_private.name_policy() from public, anon, authenticated;
revoke execute on function app_private.named_only() from public, anon, authenticated;

-- ============================================================================
-- 14. 익명 마스킹·작성자 UUID 비노출·프로필 아이콘·파일명 검색 뷰 (security_invoker = true)
-- ============================================================================
create or replace view public.posts_feed
with (security_invoker = true)
as
select
  p.id,
  p.board,
  p.category,
  p.title,
  p.body,
  p.link_url,
  p.attachments,
  case when p.is_anon then '익명쌤' else p.author_name end as author_name,
  case when p.is_anon then '비공개' else p.author_region end as author_region,
  p.is_anon,
  p.is_notice,
  p.is_edited,
  p.is_hidden,
  p.like_count,
  p.comment_count,
  p.report_count,
  p.created_at,
  p.updated_at,
  (p.author_id = (select auth.uid())) as is_own,
  case when not p.is_anon and coalesce(pr.has_icon, false) then (p.author_id::text || '/profile-icon.webp') else null end as author_icon,
  case when p.is_anon then '' else coalesce((
    select string_agg(coalesce(elem->>'name', ''), ' ')
    from jsonb_array_elements(p.attachments) elem
  ), '') end as file_names
from public.posts p
left join public.profiles pr on pr.id = p.author_id;

create or replace view public.comments_feed
with (security_invoker = true)
as
select
  c.id,
  c.post_id,
  c.parent_id,
  case when c.is_anon then '익명쌤' else c.author_name end as author_name,
  c.body,
  c.is_anon,
  c.is_edited,
  c.is_hidden,
  c.report_count,
  c.created_at,
  c.updated_at,
  (c.author_id = (select auth.uid())) as is_own,
  case when not c.is_anon and coalesce(pr.has_icon, false) then (c.author_id::text || '/profile-icon.webp') else null end as author_icon
from public.comments c
left join public.profiles pr on pr.id = c.author_id;

create or replace view public.admin_pending_users
with (security_invoker = true)
as
select
  p.id,
  p.nickname,
  p.region,
  p.role,
  p.status,
  u.email,
  p.created_at
from public.profiles p
join public.user_private u on u.id = p.id
where (select app_private.is_admin());

revoke all on public.posts_feed from public, anon;
revoke all on public.comments_feed from public, anon;
revoke all on public.admin_pending_users from public, anon;
grant select on public.posts_feed to authenticated;
grant select on public.comments_feed to authenticated;
grant select on public.admin_pending_users to authenticated;

-- ============================================================================
-- 14. 비공개 첨부파일 Storage 버킷(attachments, 15MB) · 확장자/MIME 화이트리스트 RLS
-- ============================================================================
-- 허용 확장자(16종): jpg jpeg png webp gif pdf hwp hwpx doc docx xls xlsx ppt pptx zip txt
-- allowed_mime_types는 아래 확장자 화이트리스트와 1:1 대응하는 MIME만 담는다(다른 확장자·HTML/SVG/실행파일 없음).
-- index.html의 ALLOWED_EXT·MIME_BY_EXT와 같은 목록을 유지할 것.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'attachments', 'attachments', false, 15728640,
  array[
    'image/jpeg', 'image/png', 'image/webp', 'image/gif',
    'application/pdf',
    'application/x-hwp', 'application/haansofthwp', 'application/vnd.hancom.hwp',
    'application/x-hwpx', 'application/haansofthwpx', 'application/vnd.hancom.hwpx', 'application/hwp+zip',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'application/zip', 'application/x-zip-compressed',
    'text/plain'
  ]
)
on conflict (id) do update
set public = false,
    file_size_limit = 15728640,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "attachments_select_approved" on storage.objects;
create policy "attachments_select_approved" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'attachments'
    and (select app_private.is_approved_teacher())
  );

drop policy if exists "attachments_insert_own" on storage.objects;
create policy "attachments_insert_own" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'attachments'
    and (select app_private.is_approved_teacher())
    and (storage.foldername(name))[1] = ((select auth.uid())::text)
    and lower(storage.extension(name)) in (
      'jpg','jpeg','png','webp','gif',
      'pdf','hwp','hwpx','doc','docx','xls','xlsx','ppt','pptx','zip','txt'
    )
  );

drop policy if exists "attachments_update_own" on storage.objects;
create policy "attachments_update_own" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'attachments'
    and (select app_private.is_approved_teacher())
    and (storage.foldername(name))[1] = ((select auth.uid())::text)
  )
  with check (
    bucket_id = 'attachments'
    and (select app_private.is_approved_teacher())
    and (storage.foldername(name))[1] = ((select auth.uid())::text)
    and lower(storage.extension(name)) in (
      'jpg','jpeg','png','webp','gif',
      'pdf','hwp','hwpx','doc','docx','xls','xlsx','ppt','pptx','zip','txt'
    )
  );

drop policy if exists "attachments_delete_own_or_admin" on storage.objects;
create policy "attachments_delete_own_or_admin" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'attachments'
    and (
      ((select app_private.is_approved_teacher()) and (storage.foldername(name))[1] = ((select auth.uid())::text))
      or (select app_private.is_admin())
    )
  );
 then
    raise exception '전북교육청 JB웹메일(@jbedu.kr)만 사용할 수 있습니다.';
  end if;
  return new;
end;
$;

revoke execute on function app_private.guard_jb_webmail() from public, anon, authenticated;
drop trigger if exists trg_guard_jb_webmail on auth.users;
create trigger trg_guard_jb_webmail
before insert or update of email on auth.users
for each row execute function app_private.guard_jb_webmail();

-- 2. 공개 프로필 (이메일 미저장: 타 승인 교사에게는 별명·시군·역할만 노출)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null default '전북쌤' check (char_length(trim(nickname)) between 1 and 12),
  school_level text not null default '초등' check (school_level in ('유치원','초등','중등','고등')),
  region text not null default '전주' check (region in ('전주','군산','익산','정읍','남원','김제','완주','진안','무주','장수','임실','순창','고창','부안','운영')),
  role text not null default 'member' check (role in ('member','admin')),
  status text not null default 'pending' check (status in ('pending','approved','blocked')),
  onboarded boolean not null default false,
  nickname_changed_at timestamptz,
  has_icon boolean not null default false,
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
  -- RLS must verify the user's current confirmed email, not only historical approval.
  select exists (
    select 1 from public.profiles p
    join auth.users u on u.id = p.id
    join public.allowed_domains d on d.domain = lower(split_part(coalesce(u.email, ''), '@', 2))
    where p.id = (select auth.uid()) and p.status = 'approved'
      and u.email_confirmed_at is not null
  );
$$;

create or replace function app_private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select app_private.is_approved_teacher()) and exists (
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

-- 5. 프로필 권한·상태 임의 변경 차단 및 비익명 작성자명 동기화 트리거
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
  v_valid boolean := false;
  v_status text := 'pending';
begin
  v_domain := lower(split_part(coalesce(new.email, ''), '@', 2));
  select true, auto_approve into v_valid, v_auto
  from public.allowed_domains
  where domain = v_domain;
  v_valid := coalesce(v_valid, false) and new.email_confirmed_at is not null;

  if v_valid and coalesce(v_auto, false) then
    v_status := 'approved';
  end if;

  insert into public.profiles (id, nickname, region, status)
  values (new.id, '전북쌤', '전주', v_status)
  on conflict (id) do update
    set status = case
      when public.profiles.status = 'blocked' then 'blocked'
      when not v_valid then 'pending'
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

-- 7. 게시글 테이블 및 FK·정렬 인덱스 (익명·수정여부·첨부파일 포함)
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  board text not null check (board in ('talk','grade','work','qna','files','meet')),
  category text not null check (char_length(trim(category)) between 1 and 24),
  title text not null default '' check (char_length(title) <= 80),
  body text not null check (char_length(trim(body)) between 1 and 5000),
  link_url text not null default '' check (link_url = '' or (char_length(link_url) <= 300 and link_url ~* '^https?://\S+$')),
  attachments jsonb not null default '[]'::jsonb check (jsonb_typeof(attachments) = 'array' and jsonb_array_length(attachments) <= 5),
  author_name text not null default '전북쌤' check (char_length(trim(author_name)) between 1 and 12),
  author_region text not null default '전주',
  is_anon boolean not null default false,
  is_notice boolean not null default false,
  is_edited boolean not null default false,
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
create index if not exists idx_posts_created_at on public.posts (is_notice desc, created_at desc);

create or replace function app_private.guard_post_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_is_admin boolean := coalesce((select app_private.is_admin()), false);
  v_nick text;
  v_reg text;
begin
  if tg_op = 'INSERT' then
    if v_uid is not null then
      new.author_id := v_uid;
    end if;
    select nickname, region into v_nick, v_reg
    from public.profiles
    where id = new.author_id;

    if v_uid is not null and not v_is_admin then
      new.is_notice := false;
      new.is_hidden := false;
    end if;

    if new.is_notice then
      new.is_anon := false;
    end if;

    if new.is_anon then
      new.author_name := '익명쌤';
      new.author_region := '비공개';
    elsif (v_is_admin or v_uid is null) and new.is_notice and new.author_region = '운영' then
      new.author_name := coalesce(nullif(trim(new.author_name), ''), '전북스쿨');
      new.author_region := '운영';
    else
      new.author_name := coalesce(v_nick, '전북쌤');
      new.author_region := coalesce(v_reg, '전주');
    end if;

    new.is_edited := false;
    new.like_count := 0;
    new.comment_count := 0;
    new.report_count := 0;
  elsif tg_op = 'UPDATE' then
    if v_uid is not null and not v_is_admin then
      if new.author_id is distinct from old.author_id
         or new.is_notice is distinct from old.is_notice
         or new.is_hidden is distinct from old.is_hidden
         or new.like_count is distinct from old.like_count
         or new.comment_count is distinct from old.comment_count
         or new.report_count is distinct from old.report_count then
        raise exception '허용되지 않은 게시글 속성 변경입니다.';
      end if;
    end if;

    if new.is_notice then
      new.is_anon := false;
    end if;

    if new.is_anon then
      new.author_name := '익명쌤';
      new.author_region := '비공개';
    elsif old.is_anon and not new.is_anon then
      select nickname, region into v_nick, v_reg
      from public.profiles
      where id = new.author_id;
      new.author_name := coalesce(v_nick, '전북쌤');
      new.author_region := coalesce(v_reg, '전주');
    else
      new.author_name := coalesce(nullif(trim(new.author_name), ''), old.author_name);
    end if;

    if new.title is distinct from old.title
       or new.body is distinct from old.body
       or new.link_url is distinct from old.link_url
       or new.attachments is distinct from old.attachments then
      new.is_edited := true;
      new.updated_at := now();
    elsif new.category is distinct from old.category
       or new.is_anon is distinct from old.is_anon
       or new.is_notice is distinct from old.is_notice
       or new.is_hidden is distinct from old.is_hidden then
      new.is_edited := old.is_edited;
      new.updated_at := now();
    else
      new.is_edited := old.is_edited;
    end if;
  end if;
  return new;
end;
$$;

revoke execute on function app_private.guard_post_write() from public, anon, authenticated;

drop trigger if exists trg_guard_post_write on public.posts;
create trigger trg_guard_post_write
before insert or update on public.posts
for each row execute function app_private.guard_post_write();

-- 8. 댓글·1단계 대댓글(parent_id) 테이블 및 FK 인덱스
create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  parent_id uuid references public.comments(id) on delete cascade,
  author_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  author_name text not null default '전북쌤' check (char_length(trim(author_name)) between 1 and 12),
  body text not null check (char_length(trim(body)) between 1 and 500),
  is_anon boolean not null default false,
  is_edited boolean not null default false,
  is_hidden boolean not null default false,
  report_count integer not null default 0 check (report_count >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_comments_post_created on public.comments (post_id, created_at asc);
create index if not exists idx_comments_author_id on public.comments (author_id);
create index if not exists idx_comments_parent_id on public.comments (parent_id);

create or replace function app_private.guard_comment_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_is_admin boolean := coalesce((select app_private.is_admin()), false);
  v_nick text;
  v_parent_post uuid;
  v_parent_parent uuid;
begin
  if new.parent_id is not null then
    select post_id, parent_id into v_parent_post, v_parent_parent
    from public.comments
    where id = new.parent_id;

    if v_parent_post is null or v_parent_post is distinct from new.post_id then
      raise exception '원댓글을 찾을 수 없거나 게시글이 일치하지 않습니다.';
    end if;
    if v_parent_parent is not null then
      raise exception '답글에는 다시 답글을 달 수 없습니다.';
    end if;
  end if;

  if tg_op = 'INSERT' then
    if v_uid is not null then
      new.author_id := v_uid;
    end if;
    if new.is_anon then
      new.author_name := '익명쌤';
    else
      select nickname into v_nick from public.profiles where id = new.author_id;
      new.author_name := coalesce(v_nick, '전북쌤');
    end if;
    new.is_edited := false;
    new.is_hidden := false;
    new.report_count := 0;
  elsif tg_op = 'UPDATE' then
    if v_uid is not null and not v_is_admin then
      if new.author_id is distinct from old.author_id
         or new.post_id is distinct from old.post_id
         or new.parent_id is distinct from old.parent_id
         or new.is_hidden is distinct from old.is_hidden
         or new.report_count is distinct from old.report_count then
        raise exception '허용되지 않은 댓글 속성 변경입니다.';
      end if;
    end if;

    if new.is_anon then
      new.author_name := '익명쌤';
    elsif old.is_anon and not new.is_anon then
      select nickname into v_nick from public.profiles where id = new.author_id;
      new.author_name := coalesce(v_nick, '전북쌤');
    end if;

    if new.body is distinct from old.body then
      new.is_edited := true;
      new.updated_at := now();
    else
      new.is_edited := old.is_edited;
    end if;
  end if;
  return new;
end;
$$;

revoke execute on function app_private.guard_comment_write() from public, anon, authenticated;

drop trigger if exists trg_guard_comment_write on public.comments;
create trigger trg_guard_comment_write
before insert or update on public.comments
for each row execute function app_private.guard_comment_write();

create or replace function app_private.sync_profile_author_display()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.nickname is distinct from old.nickname or new.region is distinct from old.region then
    update public.posts
    set author_name = new.nickname,
        author_region = new.region
    where author_id = new.id
      and not is_anon
      and author_region <> '운영';

    update public.comments
    set author_name = new.nickname
    where author_id = new.id
      and not is_anon;
  end if;
  return null;
end;
$$;

revoke execute on function app_private.sync_profile_author_display() from public, anon, authenticated;

drop trigger if exists trg_sync_profile_author_display on public.profiles;
create trigger trg_sync_profile_author_display
after update of nickname, region on public.profiles
for each row execute function app_private.sync_profile_author_display();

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

-- 10. 신고 테이블 및 3회 누적 자동 숨김·해결 재계산 트리거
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

create or replace function app_private.handle_report_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text := coalesce(new.target_type, old.target_type);
  v_tid uuid := coalesce(new.target_id, old.target_id);
  v_cnt integer;
begin
  select count(*) into v_cnt
  from public.reports
  where target_type = v_type and target_id = v_tid and not resolved;

  if v_type = 'post' then
    update public.posts
    set report_count = v_cnt,
        is_hidden = case
          when tg_op = 'INSERT' and v_cnt >= 3 and not is_notice then true
          else is_hidden
        end
    where id = v_tid;
  else
    update public.comments
    set report_count = v_cnt,
        is_hidden = case
          when tg_op = 'INSERT' and v_cnt >= 3 then true
          else is_hidden
        end
    where id = v_tid;
  end if;
  return null;
end;
$$;

revoke execute on function app_private.handle_report_change() from public, anon, authenticated;

drop trigger if exists trg_handle_report_insert on public.reports;
drop trigger if exists trg_handle_report_change on public.reports;
create trigger trg_handle_report_change
after insert or update of resolved or delete on public.reports
for each row execute function app_private.handle_report_change();

-- 11. 알림(notifications) 테이블 및 댓글·답글 자동 알림 트리거
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  post_id uuid not null references public.posts(id) on delete cascade,
  comment_id uuid references public.comments(id) on delete cascade,
  kind text not null check (kind in ('comment','reply')),
  actor_name text not null default '전북쌤' check (char_length(trim(actor_name)) between 1 and 16),
  snippet text not null default '' check (char_length(snippet) <= 100),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_notifications_user_created on public.notifications (user_id, is_read, created_at desc);
create index if not exists idx_notifications_post_id on public.notifications (post_id);
create index if not exists idx_notifications_comment_id on public.notifications (comment_id);

create or replace function app_private.notify_on_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor text := case when new.is_anon then '익명쌤' else new.author_name end;
  v_snip text := left(regexp_replace(trim(new.body), '\s+', ' ', 'g'), 70);
  v_post_author uuid;
  v_parent_author uuid;
begin
  if new.is_hidden then
    return null;
  end if;

  select author_id into v_post_author
  from public.posts
  where id = new.post_id;

  if new.parent_id is not null then
    select author_id into v_parent_author
    from public.comments
    where id = new.parent_id;

    if v_parent_author is not null and v_parent_author is distinct from new.author_id then
      insert into public.notifications (user_id, post_id, comment_id, kind, actor_name, snippet)
      values (v_parent_author, new.post_id, new.id, 'reply', v_actor, v_snip);
    end if;

    if v_post_author is not null
       and v_post_author is distinct from new.author_id
       and v_post_author is distinct from v_parent_author then
      insert into public.notifications (user_id, post_id, comment_id, kind, actor_name, snippet)
      values (v_post_author, new.post_id, new.id, 'comment', v_actor, v_snip);
    end if;
  else
    if v_post_author is not null and v_post_author is distinct from new.author_id then
      insert into public.notifications (user_id, post_id, comment_id, kind, actor_name, snippet)
      values (v_post_author, new.post_id, new.id, 'comment', v_actor, v_snip);
    end if;
  end if;

  return null;
end;
$$;

revoke execute on function app_private.notify_on_comment() from public, anon, authenticated;

drop trigger if exists trg_notify_on_comment on public.comments;
create trigger trg_notify_on_comment
after insert on public.comments
for each row execute function app_private.notify_on_comment();

-- ============================================================================
-- 12. 최소 권한 부여 (anon 전면 차단) 및 전 테이블 RLS 정책
-- ============================================================================
grant usage on schema public to authenticated;
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
revoke insert on public.notifications from authenticated;

alter table public.allowed_domains enable row level security;
alter table public.profiles enable row level security;
alter table public.user_private enable row level security;
alter table public.posts enable row level security;
alter table public.comments enable row level security;
alter table public.post_likes enable row level security;
alter table public.post_scraps enable row level security;
alter table public.reports enable row level security;
alter table public.notifications enable row level security;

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

-- notifications
drop policy if exists "notifications_select" on public.notifications;
create policy "notifications_select" on public.notifications
  for select to authenticated
  using ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

drop policy if exists "notifications_update" on public.notifications;
create policy "notifications_update" on public.notifications
  for update to authenticated
  using ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()))
  with check ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

drop policy if exists "notifications_delete" on public.notifications;
create policy "notifications_delete" on public.notifications
  for delete to authenticated
  using ((select app_private.is_approved_teacher()) and user_id = (select auth.uid()));

-- ============================================================================
-- 13. 고정 별명제(30일 쿨다운·기본 '전북쌤' 금지·관리자 예외) 및 신규 익명 차단 트리거
-- ============================================================================
create or replace function app_private.good_name(n text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select n ~ '^[가-힣A-Za-z0-9]{2,12}$'
     and n ~ '[가-힣A-Za-z]'
     and n !~ '^[iIlLoO01]+$'
     and lower(n) !~ '(.)\1\1\1|(..)\2\2'
     and n not in ('전북쌤','익명쌤','관리자','운영자','전북스쿨');
$$;

create or replace function app_private.name_policy()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_is_admin boolean := coalesce((select app_private.is_admin()), false);
begin
  if new.nickname is distinct from old.nickname or (new.onboarded and not old.onboarded) then
    if not app_private.good_name(new.nickname) then
      raise exception 'bad_nickname';
    end if;
    if new.nickname is distinct from old.nickname
       and not v_is_admin
       and old.nickname_changed_at > now() - interval '30 days' then
      raise exception 'nickname_cooldown';
    end if;
    if new.nickname is distinct from old.nickname or old.nickname_changed_at is null then
      new.nickname_changed_at := now();
    else
      new.nickname_changed_at := old.nickname_changed_at;
    end if;
  else
    new.nickname_changed_at := old.nickname_changed_at;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_name_policy on public.profiles;
create trigger trg_name_policy
before update on public.profiles
for each row execute function app_private.name_policy();

create or replace function app_private.named_only()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.is_anon then
      raise exception 'anonymous_disabled';
    end if;
    if (select auth.uid()) is not null and not exists (
      select 1 from public.profiles
      where id = new.author_id and app_private.good_name(nickname)
    ) then
      raise exception 'bad_nickname';
    end if;
  elsif new.is_anon is distinct from old.is_anon then
    raise exception 'anonymous_locked';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_named_only on public.posts;
create trigger trg_named_only
before insert or update on public.posts
for each row execute function app_private.named_only();

drop trigger if exists trg_named_only on public.comments;
create trigger trg_named_only
before insert or update on public.comments
for each row execute function app_private.named_only();

revoke execute on function app_private.good_name(text) from public, anon, authenticated;
revoke execute on function app_private.name_policy() from public, anon, authenticated;
revoke execute on function app_private.named_only() from public, anon, authenticated;

-- ============================================================================
-- 14. 익명 마스킹·작성자 UUID 비노출·프로필 아이콘·파일명 검색 뷰 (security_invoker = true)
-- ============================================================================
create or replace view public.posts_feed
with (security_invoker = true)
as
select
  p.id,
  p.board,
  p.category,
  p.title,
  p.body,
  p.link_url,
  p.attachments,
  case when p.is_anon then '익명쌤' else p.author_name end as author_name,
  case when p.is_anon then '비공개' else p.author_region end as author_region,
  p.is_anon,
  p.is_notice,
  p.is_edited,
  p.is_hidden,
  p.like_count,
  p.comment_count,
  p.report_count,
  p.created_at,
  p.updated_at,
  (p.author_id = (select auth.uid())) as is_own,
  case when not p.is_anon and coalesce(pr.has_icon, false) then (p.author_id::text || '/profile-icon.webp') else null end as author_icon,
  case when p.is_anon then '' else coalesce((
    select string_agg(coalesce(elem->>'name', ''), ' ')
    from jsonb_array_elements(p.attachments) elem
  ), '') end as file_names
from public.posts p
left join public.profiles pr on pr.id = p.author_id;

create or replace view public.comments_feed
with (security_invoker = true)
as
select
  c.id,
  c.post_id,
  c.parent_id,
  case when c.is_anon then '익명쌤' else c.author_name end as author_name,
  c.body,
  c.is_anon,
  c.is_edited,
  c.is_hidden,
  c.report_count,
  c.created_at,
  c.updated_at,
  (c.author_id = (select auth.uid())) as is_own,
  case when not c.is_anon and coalesce(pr.has_icon, false) then (c.author_id::text || '/profile-icon.webp') else null end as author_icon
from public.comments c
left join public.profiles pr on pr.id = c.author_id;

create or replace view public.admin_pending_users
with (security_invoker = true)
as
select
  p.id,
  p.nickname,
  p.region,
  p.role,
  p.status,
  u.email,
  p.created_at
from public.profiles p
join public.user_private u on u.id = p.id
where (select app_private.is_admin());

revoke all on public.posts_feed from public, anon;
revoke all on public.comments_feed from public, anon;
revoke all on public.admin_pending_users from public, anon;
grant select on public.posts_feed to authenticated;
grant select on public.comments_feed to authenticated;
grant select on public.admin_pending_users to authenticated;

-- ============================================================================
-- 14. 비공개 첨부파일 Storage 버킷(attachments, 15MB) · 확장자/MIME 화이트리스트 RLS
-- ============================================================================
-- 허용 확장자(16종): jpg jpeg png webp gif pdf hwp hwpx doc docx xls xlsx ppt pptx zip txt
-- allowed_mime_types는 아래 확장자 화이트리스트와 1:1 대응하는 MIME만 담는다(다른 확장자·HTML/SVG/실행파일 없음).
-- index.html의 ALLOWED_EXT·MIME_BY_EXT와 같은 목록을 유지할 것.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'attachments', 'attachments', false, 15728640,
  array[
    'image/jpeg', 'image/png', 'image/webp', 'image/gif',
    'application/pdf',
    'application/x-hwp', 'application/haansofthwp', 'application/vnd.hancom.hwp',
    'application/x-hwpx', 'application/haansofthwpx', 'application/vnd.hancom.hwpx', 'application/hwp+zip',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'application/zip', 'application/x-zip-compressed',
    'text/plain'
  ]
)
on conflict (id) do update
set public = false,
    file_size_limit = 15728640,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "attachments_select_approved" on storage.objects;
create policy "attachments_select_approved" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'attachments'
    and (select app_private.is_approved_teacher())
  );

drop policy if exists "attachments_insert_own" on storage.objects;
create policy "attachments_insert_own" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'attachments'
    and (select app_private.is_approved_teacher())
    and (storage.foldername(name))[1] = ((select auth.uid())::text)
    and lower(storage.extension(name)) in (
      'jpg','jpeg','png','webp','gif',
      'pdf','hwp','hwpx','doc','docx','xls','xlsx','ppt','pptx','zip','txt'
    )
  );

drop policy if exists "attachments_update_own" on storage.objects;
create policy "attachments_update_own" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'attachments'
    and (select app_private.is_approved_teacher())
    and (storage.foldername(name))[1] = ((select auth.uid())::text)
  )
  with check (
    bucket_id = 'attachments'
    and (select app_private.is_approved_teacher())
    and (storage.foldername(name))[1] = ((select auth.uid())::text)
    and lower(storage.extension(name)) in (
      'jpg','jpeg','png','webp','gif',
      'pdf','hwp','hwpx','doc','docx','xls','xlsx','ppt','pptx','zip','txt'
    )
  );

drop policy if exists "attachments_delete_own_or_admin" on storage.objects;
create policy "attachments_delete_own_or_admin" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'attachments'
    and (
      ((select app_private.is_approved_teacher()) and (storage.foldername(name))[1] = ((select auth.uid())::text))
      or (select app_private.is_admin())
    )
  );
