# Checklist operativo

## Configuración de Supabase

La interfaz está en `index.html`. Las funciones de administración y las reglas
de acceso requieren desplegar la migración y la Edge Function:

1. Revisa y ejecuta `supabase/migrations/20261201000000_operations_and_access.sql`
   en el SQL Editor del proyecto. La migración reemplaza las políticas existentes
   de `public.checklist_data` para que las restricciones nuevas no sean anuladas
   por políticas permisivas anteriores.
2. Despliega la función:

   ```powershell
   supabase functions deploy admin-users
   ```

3. Configura la lista de administradores para la Edge Function:

   ```powershell
   supabase secrets set ADMIN_EMAILS=chevistarmarcano31@gmail.com
   ```

   El correo también está definido en la migración SQL y al inicio del script de
   `index.html`. Si cambia, actualízalo en los tres lugares.
4. Comprueba en Supabase que `checklist_data`, `personal_tasks` y `bug_reports`
   estén incluidos en la publicación `supabase_realtime`.

La clave `SUPABASE_SERVICE_ROLE_KEY` solo se usa dentro de la Edge Function;
nunca debe copiarse a `index.html`. Las fotos se guardan en el bucket público
`avatars` con permisos de escritura limitados a la carpeta del usuario.

Los usuarios nuevos pueden editar el contenido compartido, pero no administrar
usuarios ni modificar horarios. El administrador puede cambiar ambos permisos
desde **Usuarios y permisos**. Las tareas personales están aisladas por usuario.
