create extension if not exists pgcrypto;

create or replace function public.is_checklist_admin()
returns boolean
language sql
stable
set search_path = public, auth
as $$
  select lower(coalesce(auth.jwt() ->> 'email', '')) = 'chevistarmarcano31@gmail.com';
$$;

create table if not exists public.user_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null default '',
  avatar_path text,
  updated_at timestamptz not null default now()
);

create table if not exists public.app_user_permissions (
  user_id uuid primary key references auth.users(id) on delete cascade,
  can_manage_schedules boolean not null default false,
  full_page_access boolean not null default true,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

insert into public.user_profiles (id, username)
select id, coalesce(raw_user_meta_data ->> 'username', '')
from auth.users
on conflict (id) do nothing;

insert into public.app_user_permissions (user_id)
select id from auth.users
on conflict (user_id) do nothing;

create or replace function public.create_checklist_user_records()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.user_profiles (id, username)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'username', ''))
  on conflict (id) do nothing;

  insert into public.app_user_permissions (user_id, can_manage_schedules, full_page_access)
  values (new.id, false, true)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

drop trigger if exists create_checklist_user_records on auth.users;
create trigger create_checklist_user_records
after insert on auth.users
for each row execute function public.create_checklist_user_records();

create or replace function public.can_manage_checklist_schedules()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_checklist_admin()
    or coalesce((
      select p.can_manage_schedules
      from public.app_user_permissions p
      where p.user_id = auth.uid()
    ), false);
$$;

create or replace function public.can_edit_checklist_row(row_type text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_checklist_admin()
    or case
      when row_type = 'horario' then public.can_manage_checklist_schedules()
      else coalesce((
        select p.full_page_access
        from public.app_user_permissions p
        where p.user_id = auth.uid()
      ), false)
    end;
$$;

alter table public.user_profiles enable row level security;
alter table public.app_user_permissions enable row level security;

drop policy if exists user_profiles_read_own on public.user_profiles;
create policy user_profiles_read_own
on public.user_profiles for select to authenticated
using (id = auth.uid() or public.is_checklist_admin());

drop policy if exists user_profiles_insert_own on public.user_profiles;
create policy user_profiles_insert_own
on public.user_profiles for insert to authenticated
with check (id = auth.uid());

drop policy if exists user_profiles_update_own on public.user_profiles;
create policy user_profiles_update_own
on public.user_profiles for update to authenticated
using (id = auth.uid())
with check (id = auth.uid());

drop policy if exists app_user_permissions_read_own on public.app_user_permissions;
create policy app_user_permissions_read_own
on public.app_user_permissions for select to authenticated
using (user_id = auth.uid() or public.is_checklist_admin());

create table if not exists public.personal_tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 200),
  details text not null default '',
  due_date date,
  completed boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.personal_tasks enable row level security;
drop policy if exists personal_tasks_owner_access on public.personal_tasks;
create policy personal_tasks_owner_access
on public.personal_tasks for all to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

create table if not exists public.bug_reports (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references auth.users(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 160),
  description text not null check (length(trim(description)) between 1 and 10000),
  status text not null default 'abierto'
    check (status in ('abierto', 'en_revision', 'resuelto')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.bug_reports enable row level security;
drop policy if exists bug_reports_read_authenticated on public.bug_reports;
create policy bug_reports_read_authenticated
on public.bug_reports for select to authenticated
using (true);

drop policy if exists bug_reports_insert_owner on public.bug_reports;
create policy bug_reports_insert_owner
on public.bug_reports for insert to authenticated
with check (created_by = auth.uid());

drop policy if exists bug_reports_update_admin on public.bug_reports;
create policy bug_reports_update_admin
on public.bug_reports for update to authenticated
using (public.is_checklist_admin())
with check (public.is_checklist_admin());

drop policy if exists bug_reports_delete_admin on public.bug_reports;
create policy bug_reports_delete_admin
on public.bug_reports for delete to authenticated
using (public.is_checklist_admin());

grant select, insert, update on public.user_profiles to authenticated;
grant select on public.app_user_permissions to authenticated;
grant select, insert, update, delete on public.personal_tasks to authenticated;
grant select, insert, update, delete on public.bug_reports to authenticated;
grant select, insert, update, delete on public.checklist_data to authenticated;

alter table public.personal_tasks replica identity full;
alter table public.bug_reports replica identity full;

-- This table already stores the shared checklist. Replace its old policies so
-- older permissive rules cannot bypass the new permission checks.
do $$
declare existing_policy record;
begin
  for existing_policy in
    select policyname
    from pg_policies
    where schemaname = 'public' and tablename = 'checklist_data'
  loop
    execute format('drop policy %I on public.checklist_data', existing_policy.policyname);
  end loop;
end;
$$;

alter table public.checklist_data enable row level security;

create policy checklist_data_read_authenticated
on public.checklist_data for select to authenticated
using (true);

create policy checklist_data_insert_authorized
on public.checklist_data for insert to authenticated
with check (public.can_edit_checklist_row(tipo));

create policy checklist_data_update_authorized
on public.checklist_data for update to authenticated
using (public.can_edit_checklist_row(tipo))
with check (public.can_edit_checklist_row(tipo));

create policy checklist_data_delete_authorized
on public.checklist_data for delete to authenticated
using (public.can_edit_checklist_row(tipo));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists checklist_avatar_read on storage.objects;
create policy checklist_avatar_read
on storage.objects for select to authenticated
using (bucket_id = 'avatars');

drop policy if exists checklist_avatar_insert_own on storage.objects;
create policy checklist_avatar_insert_own
on storage.objects for insert to authenticated
with check (
  bucket_id = 'avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists checklist_avatar_update_own on storage.objects;
create policy checklist_avatar_update_own
on storage.objects for update to authenticated
using (
  bucket_id = 'avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
)
with check (
  bucket_id = 'avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists checklist_avatar_delete_own on storage.objects;
create policy checklist_avatar_delete_own
on storage.objects for delete to authenticated
using (
  bucket_id = 'avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'personal_tasks'
  ) then
    alter publication supabase_realtime add table public.personal_tasks;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'bug_reports'
  ) then
    alter publication supabase_realtime add table public.bug_reports;
  end if;
end;
$$;
