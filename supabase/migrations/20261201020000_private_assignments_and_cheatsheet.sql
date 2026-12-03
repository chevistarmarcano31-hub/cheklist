create or replace function public.list_checklist_assignees()
returns table (user_id uuid, username text)
language sql
stable
security definer
set search_path = public
as $$
  select profile.id, nullif(btrim(profile.username), '')
  from public.user_profiles as profile
  order by nullif(lower(btrim(profile.username)), '') nulls last, profile.id;
$$;

revoke all on function public.list_checklist_assignees() from public, anon;
grant execute on function public.list_checklist_assignees() to authenticated;

create or replace function public.admin_list_checklist_users()
returns table (
  user_id uuid,
  email text,
  created_at timestamptz,
  last_sign_in_at timestamptz,
  username text,
  avatar_path text,
  can_manage_schedules boolean,
  full_page_access boolean
)
language plpgsql
stable
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if not public.is_checklist_admin() then
    raise exception 'Solo el administrador puede consultar usuarios.'
      using errcode = '42501';
  end if;

  return query
  select
    auth_user.id,
    auth_user.email,
    auth_user.created_at,
    auth_user.last_sign_in_at,
    coalesce(profile.username, ''),
    profile.avatar_path,
    coalesce(permission.can_manage_schedules, false),
    coalesce(permission.full_page_access, true)
  from auth.users as auth_user
  left join public.user_profiles as profile on profile.id = auth_user.id
  left join public.app_user_permissions as permission on permission.user_id = auth_user.id
  order by auth_user.created_at desc;
end;
$$;

create or replace function public.admin_update_user_permissions(
  p_target_user_id uuid,
  p_can_manage_schedules boolean,
  p_full_page_access boolean
)
returns boolean
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare target_email text;
begin
  if not public.is_checklist_admin() then
    raise exception 'Solo el administrador puede cambiar permisos.'
      using errcode = '42501';
  end if;

  select lower(auth_user.email)
  into target_email
  from auth.users as auth_user
  where auth_user.id = p_target_user_id;

  if not found then
    raise exception 'No se encontró el usuario seleccionado.'
      using errcode = 'P0002';
  end if;
  if target_email = 'chevistarmarcano31@gmail.com' then
    raise exception 'No se pueden cambiar los permisos de la cuenta administradora.'
      using errcode = '22023';
  end if;

  insert into public.app_user_permissions (
    user_id, can_manage_schedules, full_page_access, updated_by, updated_at
  )
  values (
    p_target_user_id, p_can_manage_schedules, p_full_page_access, auth.uid(), now()
  )
  on conflict (user_id) do update
  set can_manage_schedules = excluded.can_manage_schedules,
      full_page_access = excluded.full_page_access,
      updated_by = excluded.updated_by,
      updated_at = excluded.updated_at;

  return true;
end;
$$;

revoke all on function public.admin_list_checklist_users() from public, anon;
revoke all on function public.admin_update_user_permissions(uuid, boolean, boolean) from public, anon;
grant execute on function public.admin_list_checklist_users() to authenticated;
grant execute on function public.admin_update_user_permissions(uuid, boolean, boolean) to authenticated;

drop policy if exists checklist_data_read_authenticated on public.checklist_data;
create policy checklist_data_read_authenticated
on public.checklist_data for select to authenticated
using (
  case
    when tipo = 'tarea_asignatura' then
      public.is_checklist_admin()
      or coalesce(datos ->> 'creadoPor', '') = auth.uid()::text
      or coalesce(datos ->> 'asignadoA', '') = auth.uid()::text
    when tipo = 'chuleta' then
      coalesce(datos ->> 'creadoPor', '') = auth.uid()::text
    else true
  end
);

drop policy if exists checklist_data_insert_authorized on public.checklist_data;
create policy checklist_data_insert_authorized
on public.checklist_data for insert to authenticated
with check (
  case
    when tipo = 'chuleta' then
      auth.uid() is not null
      and coalesce(datos ->> 'creadoPor', '') = auth.uid()::text
    when tipo = 'tarea_asignatura' then
      public.can_edit_checklist_row(tipo)
      and coalesce(datos ->> 'creadoPor', '') = auth.uid()::text
      and coalesce(datos ->> 'asignadoA', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    else public.can_edit_checklist_row(tipo)
  end
);

drop policy if exists checklist_data_update_authorized on public.checklist_data;
create policy checklist_data_update_authorized
on public.checklist_data for update to authenticated
using (
  case
    when tipo = 'chuleta' then
      coalesce(datos ->> 'creadoPor', '') = auth.uid()::text
    when tipo = 'tarea_asignatura' then
      public.can_edit_checklist_row(tipo)
      and (public.is_checklist_admin() or coalesce(datos ->> 'creadoPor', '') = auth.uid()::text)
    else public.can_edit_checklist_row(tipo)
  end
)
with check (
  case
    when tipo = 'chuleta' then
      coalesce(datos ->> 'creadoPor', '') = auth.uid()::text
    when tipo = 'tarea_asignatura' then
      public.can_edit_checklist_row(tipo)
      and (public.is_checklist_admin() or coalesce(datos ->> 'creadoPor', '') = auth.uid()::text)
      and coalesce(datos ->> 'asignadoA', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    else public.can_edit_checklist_row(tipo)
  end
);

drop policy if exists checklist_data_delete_authorized on public.checklist_data;
create policy checklist_data_delete_authorized
on public.checklist_data for delete to authenticated
using (
  case
    when tipo = 'chuleta' then
      coalesce(datos ->> 'creadoPor', '') = auth.uid()::text
    when tipo = 'tarea_asignatura' then
      public.can_edit_checklist_row(tipo)
      and (public.is_checklist_admin() or coalesce(datos ->> 'creadoPor', '') = auth.uid()::text)
    else public.can_edit_checklist_row(tipo)
  end
);
