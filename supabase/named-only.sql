begin;
alter table public.profiles
  add column if not exists nickname_changed_at timestamptz,
  add column if not exists has_icon boolean not null default false;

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
commit;
