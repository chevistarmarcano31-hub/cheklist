create or replace function public.can_edit_checklist_row(row_type text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_checklist_admin()
    or case
      when row_type in ('taquilla_catalogo', 'limite_agente') then false
      when row_type = 'horario' then public.can_manage_checklist_schedules()
      else coalesce((
        select permission.full_page_access
        from public.app_user_permissions as permission
        where permission.user_id = auth.uid()
      ), false)
    end;
$$;
