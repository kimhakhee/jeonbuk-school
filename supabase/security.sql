begin;
create or replace function app_private.session_verified()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt()->>'aal','') = 'aal2' or not exists (
    select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified'
  );
$$;
revoke all on function app_private.session_verified() from public,anon;
grant execute on function app_private.session_verified() to authenticated;
do $migrate$
declare target regclass;
begin
  foreach target in array array['public.allowed_domains','public.profiles','public.user_private','public.posts','public.comments','public.post_likes','public.post_scraps','public.reports','public.notifications','storage.objects']::regclass[] loop
    execute format('drop policy if exists require_enrolled_mfa on %s',target);
    execute format('create policy require_enrolled_mfa on %s as restrictive for all to authenticated using ((select app_private.session_verified())) with check ((select app_private.session_verified()))',target);
  end loop;
end $migrate$;
alter policy attachments_select_approved on storage.objects to authenticated using (
 bucket_id='attachments' and (select app_private.is_approved_teacher()) and (
   (select app_private.is_admin())
   or (storage.foldername(name))[1]=(select auth.uid())::text
   or exists (select 1 from public.profiles pr where pr.has_icon and pr.status='approved'
      and storage.objects.name=pr.id::text||'/profile-icon.webp')
   or exists (select 1 from public.posts p where not p.is_hidden
      and (storage.foldername(storage.objects.name))[1]=p.author_id::text
      and p.attachments @> jsonb_build_array(jsonb_build_object('path',storage.objects.name)))
 )
);
commit;
