import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

const response = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: corsHeaders });

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return response({ error: "Method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    console.error("Missing Supabase environment variables for admin-users.");
    return response({ error: "La función no está configurada." }, 500);
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return response({ error: "Se requiere una sesión válida." }, 401);
  }

  const requester = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: authData, error: authError } = await requester.auth.getUser();
  if (authError || !authData.user) {
    return response({ error: "La sesión no es válida." }, 401);
  }

  const admins = (Deno.env.get("ADMIN_EMAILS") ?? "chevistarmarcano31@gmail.com")
    .split(",")
    .map((email) => email.trim().toLowerCase())
    .filter(Boolean);
  const requesterEmail = authData.user.email?.toLowerCase();
  if (!requesterEmail || !admins.includes(requesterEmail)) {
    return response({ error: "No tienes permisos de administrador." }, 403);
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  let body: { action?: string; userId?: string; canManageSchedules?: boolean; fullPageAccess?: boolean };
  try {
    body = await request.json();
  } catch {
    return response({ error: "El cuerpo de la solicitud no es JSON válido." }, 400);
  }

  if (body.action === "list") {
    const users = [];
    for (let page = 1; ; page += 1) {
      const { data, error } = await adminClient.auth.admin.listUsers({ page, perPage: 1000 });
      if (error) {
        console.error("Could not list Auth users:", error.message);
        return response({ error: "No se pudieron consultar los usuarios." }, 500);
      }
      users.push(...data.users);
      if (data.users.length < 1000) break;
    }

    const userIds = users.map((user) => user.id);
    const [profilesResult, permissionsResult] = await Promise.all([
      userIds.length
        ? adminClient.from("user_profiles").select("id, username, avatar_path").in("id", userIds)
        : Promise.resolve({ data: [], error: null }),
      userIds.length
        ? adminClient.from("app_user_permissions")
          .select("user_id, can_manage_schedules, full_page_access")
          .in("user_id", userIds)
        : Promise.resolve({ data: [], error: null }),
    ]);

    if (profilesResult.error || permissionsResult.error) {
      console.error("Could not load user settings:", profilesResult.error ?? permissionsResult.error);
      return response({ error: "No se pudieron cargar los perfiles y permisos." }, 500);
    }

    const profiles = new Map((profilesResult.data ?? []).map((profile) => [profile.id, profile]));
    const permissions = new Map((permissionsResult.data ?? []).map((item) => [item.user_id, item]));
    return response({
      users: users.map((user) => ({
        id: user.id,
        email: user.email ?? "",
        createdAt: user.created_at,
        lastSignInAt: user.last_sign_in_at,
        isAdmin: admins.includes((user.email ?? "").toLowerCase()),
        profile: profiles.get(user.id) ?? { username: "", avatar_path: null },
        permissions: permissions.get(user.id) ?? {
          can_manage_schedules: false,
          full_page_access: true,
        },
      })),
    });
  }

  if (body.action === "permissions") {
    const validUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
    if (!body.userId || !validUuid.test(body.userId)
      || typeof body.canManageSchedules !== "boolean"
      || typeof body.fullPageAccess !== "boolean") {
      return response({ error: "Los permisos enviados no son válidos." }, 400);
    }

    const { data: target, error: targetError } = await adminClient.auth.admin.getUserById(body.userId);
    if (targetError || !target.user) {
      return response({ error: "No se encontró el usuario seleccionado." }, 404);
    }
    if (admins.includes((target.user.email ?? "").toLowerCase())) {
      return response({ error: "No se pueden cambiar los permisos de una cuenta admin." }, 400);
    }

    const { error } = await adminClient.from("app_user_permissions").upsert({
      user_id: body.userId,
      can_manage_schedules: body.canManageSchedules,
      full_page_access: body.fullPageAccess,
      updated_by: authData.user.id,
      updated_at: new Date().toISOString(),
    }, { onConflict: "user_id" });
    if (error) {
      console.error("Could not update user permissions:", error.message);
      return response({ error: "No se pudieron guardar los permisos." }, 500);
    }
    return response({ ok: true });
  }

  return response({ error: "Acción no reconocida." }, 400);
});
