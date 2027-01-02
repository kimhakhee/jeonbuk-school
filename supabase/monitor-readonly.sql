-- 전북스쿨 열람 전용 운영 담당자 지원. 이메일은 운영 DB에서 별도로 등록.
begin;
-- 지정된 읽기 전용 운영 담당자 계정. 운영 DB에서만 이메일을 등록합니다.
create table if not exists app_private.monitor_accounts (
  email text primary key check (email = lower(trim(email)) and email ~ '^[^@[:space:]]+@[^@[:space:]]+$' and email !~* '@jbedu[.]kr$'),
  user_id uuid unique references auth.users(id) on delete cascade,
  enabled boolean not null default true,
  created_at timestamptz not null default now()
);
alter table app_private.monitor_accounts enable row level security;
revoke all on table app_private.monitor_accounts from public, anon, authenticated;
create or replace function app_private.guard_jb_webmail()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- A monitor account cannot change into an ordinary teacher account or another email.
  if tg_op = 'UPDATE' then
    if exists (select 1 from app_private.monitor_accounts m where m.user_id=old.id) then
      if lower(coalesce(new.email,'')) is distinct from lower(coalesce(old.email,'')) then
        raise exception '열람 전용 계정의 이메일은 변경할 수 없습니다.';
      end if;
      return new;
    end if;
  elsif exists (
    select 1 from app_private.monitor_accounts m
    where m.enabled and m.user_id is null and m.email=lower(coalesce(new.email,''))
  ) then
    return new;
  end if;
  if tg_op = 'INSERT' and coalesce(new.raw_user_meta_data->>'jbs_monitor_signup','') = 'true' then
    raise exception '지정된 열람 전용 계정만 사용할 수 있습니다.';
  end if;
  if coalesce(new.email,'') !~* '^[^@[:space:]]+@jbedu[.]kr$' then
    raise exception '전북교육청 JB웹메일(@jbedu.kr)만 사용할 수 있습니다.';
  end if;
  return new;
end;
$$;
revoke execute on function app_private.guard_jb_webmail() from public, anon, authenticated;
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
  -- Monitoring accounts have no community profile or private member-data row.
  if exists (
    select 1 from app_private.monitor_accounts m 
    where m.email=lower(coalesce(new.email,'')) and (m.user_id is null or m.user_id=new.id)
  ) then
    update app_private.monitor_accounts m set user_id=new.id
      where m.email=lower(coalesce(new.email,'')) and m.user_id is null;
    return new;
  end if;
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
-- Dedicated masked read-only RPCs. Do not widen any normal RLS policy or table grants.
create or replace function app_private.monitor_authorized()
returns boolean language sql stable security definer set search_path='' as $$
  select exists (
    select 1 from app_private.monitor_accounts m join auth.users u on u.id=m.user_id
    where m.enabled and m.user_id=auth.uid() and m.email=lower(coalesce(u.email,''))
      and u.email_confirmed_at is not null
  ) and (
    coalesce(auth.jwt()->>'aal','') = 'aal2' or not exists (
      select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified'
    )
  );
$$;
revoke all on function app_private.monitor_authorized() from public, anon, authenticated;

create or replace function public.monitor_access()
returns boolean language sql stable security definer set search_path='' as $$
  select app_private.monitor_authorized();
$$;
revoke all on function public.monitor_access() from public, anon, authenticated;
grant execute on function public.monitor_access() to authenticated;

create or replace function public.monitor_posts(p_board text default '', p_offset integer default 0)
returns table(id uuid, board text, category text, title text, body text, author_name text, created_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
  if not app_private.monitor_authorized() then
    raise exception '열람 권한이 없습니다.' using errcode='42501';
  end if;
  return query select p.id,
    case when p.board='work' then 'files' else p.board end,
    p.category, p.title, p.body, case when p.is_anon then '익명쌤' else p.author_name end,
    p.created_at
    from public.posts p where not p.is_hidden
      and (coalesce(p_board,'')='' or p.board=p_board or (p_board='files' and p.board='work'))
    order by p.created_at desc,p.id desc limit 21 offset greatest(0,least(coalesce(p_offset,0),100000));
end;
$$;
revoke all on function public.monitor_posts(text,integer) from public, anon, authenticated;
grant execute on function public.monitor_posts(text,integer) to authenticated;

create or replace function public.monitor_comments(p_id uuid, p_offset integer default 0)
returns table(body text, author_name text, created_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
  if not app_private.monitor_authorized() then
    raise exception '열람 권한이 없습니다.' using errcode='42501';
  end if;
  return query select c.body, case when c.is_anon then '익명쌤' else c.author_name end, c.created_at
    from public.comments c where c.post_id=p_id and not c.is_hidden
      and exists(select 1 from public.posts p where p.id=p_id and not p.is_hidden)
      and (c.parent_id is null or exists(select 1 from public.comments pc where pc.id=c.parent_id and pc.post_id=p_id and not pc.is_hidden))
    order by c.created_at,c.id limit 51 offset greatest(0,least(coalesce(p_offset,0),100000));
end;
$$;
revoke all on function public.monitor_comments(uuid,integer) from public, anon, authenticated;
grant execute on function public.monitor_comments(uuid,integer) to authenticated;
commit;
