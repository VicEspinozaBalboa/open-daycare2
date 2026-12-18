# SPEC 08 — Tabla `users` y enums de usuario

> **Estado:** Implementado
> **Depende de:** SPEC 07 (daycares)
> **Fecha:** 2026-12-18
> **Objetivo:** Crear `public.users` y los enums `user_role` y `user_status` en Supabase mediante migraciones versionadas, con un trigger que sincroniza los nuevos usuarios de Auth, RLS activo y un usuario staff de prueba, donde cada usuario pertenece a una guardería y cada guardería tiene muchos usuarios.

## Scope

**In:**

- Dos migraciones versionadas en `supabase/migrations/`, con el mismo patrón de SPEC 07:
  - `20261218120000_create_user_enums_and_users.sql`.
  - `20261218120500_seed_staff_user.sql`.
- Enums `public.user_role` (`staff`, `parent`, `admin`) y `public.user_status` (`pending`, `active`).
- Tabla `public.users` con `id` FK a `auth.users(id) ON DELETE CASCADE`, `daycare_id` FK a `public.daycares(id) NOT NULL`, `role`, `status`, `full_name`, `avatar_url`, `notify_on_post`, `daily_summary_enabled`, `created_at` y `updated_at`.
- Índice en `public.users(daycare_id)` para los joins y la cardinalidad una guardería → muchos usuarios.
- Trigger `set_users_updated_at` reutilizando `public.set_updated_at()` de SPEC 07.
- RLS habilitado en `public.users` sin policies, más `GRANT` explícitos porque las tablas nuevas de `public` ya no se exponen automáticamente en la Data API.
- Esquema `private` (no expuesto) con la función `private.handle_new_user()` `SECURITY DEFINER`, `search_path = ''` y `EXECUTE` revocado a `public`, `anon` y `authenticated`.
- Trigger `on_auth_user_created` `AFTER INSERT` en `auth.users` que crea el perfil con `role = 'parent'`, `daycare_id` y `full_name` desde `raw_user_meta_data`, con fallback al UUID sembrado en SPEC 07 y al prefijo del email.
- Semilla de un usuario staff de demo con UUID fijo, email `vespinoza@google.com`, password `Abc12345@`, metadata de guardería y nombre, fila en `auth.identities` y actualización de `public.users.role` a `staff` después de dispararse el trigger.
- Verificación con `list_tables`, `information_schema`, `pg_policies`, consultas sobre las filas y `get_advisors` (security).
- Documentar que `list_migrations` seguirá vacío porque el historial nativo lo crea el CLI, que no se adopta.

**Out of scope (para specs futuras):**

- Los enums `relationship_type`, `invitation_status`, `post_type` y `child_status`.
- Las demás tablas del esquema (`rooms`, `children`, `parent_children`, `invitations`, `posts`, etc.).
- Policies de RLS en `users` o en `daycares`.
- Auth Hooks, custom claims o JWT con el rol.
- Cliente Supabase en Next.js, variables `NEXT_PUBLIC_*`, login desde la UI.
- Flujo de invitaciones o alta de padres desde la aplicación.
- Adopción del CLI de Supabase, `config.toml` o `supabase_migrations.schema_migrations`.
- Credenciales de producción o envío seguro del password de demo.
- Modificar la tabla `daycares` o su seed.
- Migraciones de rollback.
- Framework de tests o cambios en `app/`, `components/` y `package.json`.

## Data model

Enums nuevos en `public`:

```sql
create type public.user_role as enum ('staff', 'parent', 'admin');
create type public.user_status as enum ('pending', 'active');
```

Tabla nueva `public.users`:

```sql
create table public.users (
  id                    uuid primary key references auth.users (id) on delete cascade,
  daycare_id            uuid not null references public.daycares (id) on delete restrict,
  role                  public.user_role not null default 'parent',
  status                public.user_status not null default 'active',
  full_name             text not null check (length(btrim(full_name)) > 0),
  avatar_url            text,
  notify_on_post        boolean not null default true,
  daily_summary_enabled boolean not null default true,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

create index users_daycare_id_idx on public.users (daycare_id);
```

Convenciones:

- El `id` es el mismo UUID de `auth.users`; no se duplican `email` ni password.
- `daycare_id NOT NULL` materializa la relación una guardería → muchos usuarios.
- `ON DELETE RESTRICT` evita borrar una guardería con usuarios asociados.
- `status = 'pending'` queda reservado para el futuro flujo de invitaciones.
- `updated_at` usa el trigger `set_users_updated_at` con `public.set_updated_at()`.
- RLS habilitado, sin policies. Se otorga `SELECT` a `anon`, `SELECT/INSERT/UPDATE/DELETE` a `authenticated` y acceso total a `service_role` para exponer la tabla en la Data API.

Trigger de perfil:

```sql
-- private.handle_new_user(), SECURITY DEFINER, search_path = ''
insert into public.users (id, daycare_id, role, status, full_name)
values (
  new.id,
  coalesce((new.raw_user_meta_data ->> 'daycare_id')::uuid,
           '00000000-0000-0000-0000-000000000001'),
  'parent',
  'active',
  coalesce(nullif(btrim(new.raw_user_meta_data ->> 'full_name'), ''),
           split_part(new.email, '@', 1))
);
```

- La función vive en `private`, fuera de los esquemas expuestos, con `EXECUTE` revocado a `public`, `anon` y `authenticated`, y concedido a `supabase_auth_admin`.
- `role` nunca se lee de `raw_user_meta_data`: ese campo es editable por el usuario. El rol se fija a `parent` y el staff se asigna por SQL administrativo.
- Trigger `on_auth_user_created`: `AFTER INSERT ON auth.users FOR EACH ROW`.

Fila staff de demo:

```sql
-- auth.users
id                 = '00000000-0000-0000-0000-000000000002'
email              = 'vespinoza@google.com'
encrypted_password = extensions.crypt('Abc12345@', extensions.gen_salt('bf'))
email_confirmed_at = now()
raw_app_meta_data  = '{"provider":"email","providers":["email"]}'
raw_user_meta_data = '{"daycare_id":"00000000-0000-0000-0000-000000000001","full_name":"Staff Demo"}'

-- auth.identities
id           = '00000000-0000-0000-0000-000000000003'
user_id      = '00000000-0000-0000-0000-000000000002'
provider_id  = '00000000-0000-0000-0000-000000000002'
provider     = 'email'
identity_data = '{"sub":"00000000-0000-0000-0000-000000000002","email":"vespinoza@google.com","email_verified":true}'

-- public.users (tras el trigger)
role = 'staff'
```

- Ambos `INSERT` usan `ON CONFLICT DO NOTHING`; un `UPDATE` posterior fija `role = 'staff'` de forma idempotente.
- La credencial de prueba solo existe en la migración de seed; no se envía a la app ni a variables públicas.

## Implementation plan

1. Crear `supabase/migrations/20261218120000_create_user_enums_and_users.sql` con los enums, `public.users`, el índice `users_daycare_id_idx`, el trigger `set_users_updated_at`, RLS, los `GRANT` explícitos, el esquema `private`, la función `private.handle_new_user()` y el trigger `on_auth_user_created`. _Prueba: el archivo existe y contiene todas las sentencias en el orden de dependencia._

2. Aplicar esa migración con el MCP `execute_sql` usando el contenido exacto del archivo. _Prueba: `list_tables` incluye `public.users`; no aparece `private` en la Data API._

3. Verificar estructura y seguridad de `public.users`. Consultar `information_schema.columns`, `pg_enum`, `pg_indexes`, `pg_class.relrowsecurity`, `pg_policies` y `information_schema.role_table_grants`. _Prueba: 10 columnas con los tipos y defaults del data model, 2 enums con sus valores, 1 índice en `daycare_id`, `relrowsecurity = true`, 0 policies y los grants esperados._

4. Verificar la función y el trigger de Auth. Consultar `pg_proc`, `pg_trigger` y `information_schema.routine_privileges` o `has_function_privilege`. _Prueba: `private.handle_new_user()` es `SECURITY DEFINER`, `anon`, `authenticated` y `public` no tienen `EXECUTE`, `supabase_auth_admin` sí, y `auth.users` tiene el trigger `on_auth_user_created`._

5. Crear y aplicar `supabase/migrations/20261218120500_seed_staff_user.sql` con los `INSERT` idempotentes en `auth.users` y `auth.identities` y el `UPDATE` de `public.users.role` a `staff`. _Prueba: el trigger crea automáticamente el perfil; la consulta devuelve 1 usuario con email `vespinoza@google.com`, rol `staff`, `status = 'active'` y `daycare_id = '00000000-0000-0000-0000-000000000001'`._

6. Verificar la credencial de demo sin iniciar sesión desde la UI. Comparar `encrypted_password` con `extensions.crypt('Abc12345@', encrypted_password)`. _Prueba: la comparación devuelve `true`._

7. Reaplicar la migración de seed. _Prueba: sigue habiendo exactamente 1 fila en `auth.users`, 1 identidad y 1 perfil staff; el rol sigue siendo `staff`._

8. Ejecutar `get_advisors` con tipo `security`. _Prueba: sin hallazgos críticos; se documentan el aviso informativo `rls_enabled_no_policy` sobre `users` y los dos `WARN` preexistentes sobre `public.rls_auto_enable()` heredados de SPEC 07._

9. Cerrar sin tocar la aplicación. Registrar la evidencia en la sección de verificación de la spec. _Prueba: `git status` no muestra cambios en `app/`, `components/` ni `package.json`; no se ejecutan lint ni typecheck porque no hay código de la app modificado._

## Acceptance criteria

- [ ] Existen `supabase/migrations/20261218120000_create_user_enums_and_users.sql` y `supabase/migrations/20261218120500_seed_staff_user.sql`.
- [ ] `public.user_role` contiene exactamente `staff`, `parent` y `admin`; `public.user_status` contiene exactamente `pending` y `active`.
- [ ] `list_tables` (schema `public`) incluye `public.users` con `rls_enabled: true`.
- [ ] `public.users` tiene exactamente 10 columnas: `id`, `daycare_id`, `role`, `status`, `full_name`, `avatar_url`, `notify_on_post`, `daily_summary_enabled`, `created_at`, `updated_at`.
- [ ] `id` es `uuid`, PK y FK a `auth.users(id)` con `ON DELETE CASCADE`.
- [ ] `daycare_id` es `uuid`, `NOT NULL` y FK a `public.daycares(id)` con `ON DELETE RESTRICT`.
- [ ] `role` es `public.user_role NOT NULL DEFAULT 'parent'`.
- [ ] `status` es `public.user_status NOT NULL DEFAULT 'active'`.
- [ ] `full_name` es `text NOT NULL` e insertar `''` o `'   '` falla por el `CHECK`.
- [ ] `avatar_url` es `text` nullable.
- [ ] `notify_on_post` y `daily_summary_enabled` son `boolean NOT NULL DEFAULT true`.
- [ ] `created_at` y `updated_at` son `timestamptz NOT NULL DEFAULT now()`.
- [ ] Existe el índice `users_daycare_id_idx` sobre `public.users(daycare_id)`.
- [ ] Un `UPDATE` sobre `public.users` cambia `updated_at` mediante `set_users_updated_at`.
- [ ] `public.users` tiene 0 policies, de forma intencional.
- [ ] `anon` tiene `SELECT` sobre `public.users`, `authenticated` tiene `SELECT/INSERT/UPDATE/DELETE` y `service_role` tiene acceso total.
- [ ] Existe el esquema `private` y no aparece como esquema expuesto en la Data API.
- [ ] `private.handle_new_user()` es `SECURITY DEFINER` con `search_path = ''`.
- [ ] `public`, `anon` y `authenticated` no tienen `EXECUTE` sobre `private.handle_new_user()`; `supabase_auth_admin` sí.
- [ ] `auth.users` tiene el trigger `on_auth_user_created` `AFTER INSERT`.
- [ ] Al insertar un usuario de Auth sin metadata, el trigger crea un perfil con `daycare_id = '00000000-0000-0000-0000-000000000001'`, `role = 'parent'` y `full_name` igual al prefijo del email.
- [ ] Existe 1 fila en `auth.users` con `id = '00000000-0000-0000-0000-000000000002'` y `email = 'vespinoza@google.com'`.
- [ ] Existe 1 fila en `auth.identities` con `user_id` y `provider_id` iguales al UUID del staff y `provider = 'email'`.
- [ ] Existe 1 fila en `public.users` para ese mismo UUID con `role = 'staff'`, `status = 'active'`, `full_name = 'Staff Demo'` y `daycare_id = '00000000-0000-0000-0000-000000000001'`.
- [ ] `encrypted_password` coincide con `extensions.crypt('Abc12345@', encrypted_password)`.
- [ ] Reaplicar la migración de seed no duplica usuarios, identidades ni perfiles.
- [ ] `get_advisors` (security) no reporta hallazgos críticos; `rls_enabled_no_policy` y los `WARN` preexistentes sobre `public.rls_auto_enable()` quedan documentados como esperados.
- [ ] `list_migrations` sigue vacío y eso queda documentado como comportamiento esperado sin CLI.
- [ ] No se modificaron archivos de la aplicación (`app/`, `components/`, `package.json`).

## Verification

Evidencia registrada el 2026-12-18 tras aplicar la spec:

- `list_tables` (`public`) devuelve `public.daycares` y `public.users`, ambos con `rls_enabled: true`; `private` no aparece en la Data API.
- `information_schema.columns` devuelve 10 columnas en `public.users` con los tipos y defaults del data model.
- `pg_enum` devuelve exactamente `staff`, `parent`, `admin` para `user_role` y `pending`, `active` para `user_status`.
- `pg_indexes` devuelve `users_daycare_id_idx` sobre `public.users(daycare_id)` además del índice primario.
- `pg_class.relrowsecurity` es `true` y `pg_policies` devuelve 0 filas para `public.users`.
- `information_schema.role_table_grants` devuelve `anon`: `SELECT`; `authenticated`: `DELETE, INSERT, SELECT, UPDATE`; `service_role`: acceso total. Los permisos por defecto del esquema `public` se revocaron explícitamente en la migración para lograr este resultado.
- `pg_proc` confirma `private.handle_new_user()` con `prosecdef = true` y `search_path=""`; `has_function_privilege` confirma sin `EXECUTE` para `public`, `anon` y `authenticated`, y con `EXECUTE` para `supabase_auth_admin`.
- `pg_trigger` confirma `on_auth_user_created` `AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION private.handle_new_user()`.
- Seed staff: 1 fila en `auth.users`, 1 en `auth.identities` y 1 perfil con `role = 'staff'`, `status = 'active'`, `full_name = 'Staff Demo'` y `daycare_id = '00000000-0000-0000-0000-000000000001'`.
- `encrypted_password = extensions.crypt('Abc12345@', encrypted_password)` devuelve `true`.
- Reaplicar la seed mantiene 1 usuario, 1 identidad, 1 perfil y `role = 'staff'`.
- `get_advisors` (security) no reporta hallazgos críticos. Se documentan como esperados: `rls_enabled_no_policy` en `daycares` y `users`, los dos `WARN` preexistentes sobre `public.rls_auto_enable()` de SPEC 07 y el `WARN` de `auth_leaked_password_protection`, fuera del alcance de esta spec.
- `list_migrations` devuelve una lista vacía porque el historial nativo lo crea el CLI de Supabase, que no se adopta; `supabase/migrations/` es la fuente de verdad.
- `git status` no muestra cambios en `app/`, `components/` ni `package.json`. No se ejecutan lint ni typecheck porque no hay código de la app modificado.

## Decisions

- **Sí:** `daycare_id NOT NULL`. Un usuario siempre pertenece a una guardería; una guardería tiene muchos usuarios.
- **Sí:** `ON DELETE RESTRICT` en la FK a `daycares`. Evita borrar la guardería raíz mientras tenga usuarios.
- **Sí:** Solo `user_role` y `user_status`. Los otros cuatro enums pertenecen a tablas que aún no existen.
- **Sí:** Trigger `AFTER INSERT` en `auth.users`. Es el patrón documentado por Supabase para sincronizar un perfil en `public`.
- **No:** Leer `role` desde `raw_user_meta_data`. Ese campo es editable por el usuario y permitiría autorregistrarse como `staff`; el trigger fija `parent` y el staff se asigna por SQL. Esta es una desviación deliberada del documento de esquema.
- **Sí:** `daycare_id` y `full_name` desde `raw_user_meta_data`, con fallback al UUID de la SPEC 07 y al prefijo del email. Evita que un signup sin metadata falle por los `NOT NULL`.
- **Sí:** Función en `private` en lugar de `public`. Los `SECURITY DEFINER` en esquemas expuestos son invocables por `anon`/`authenticated` si conservan `EXECUTE`; además se revoca `EXECUTE` y se concede solo a `supabase_auth_admin`.
- **Sí:** `SECURITY DEFINER` con `search_path = ''`. El trigger debe insertar en `public.users` aunque la sesión que crea el usuario no tenga permisos directos.
- **Sí:** RLS habilitado sin policies. Mantiene el patrón de SPEC 07; las policies llegan con la spec de Auth.
- **Sí:** `GRANT` explícitos. Desde 2026-10-30 las tablas nuevas de `public` no se exponen automáticamente en la Data API.
- **Sí:** Password de prueba `Abc12345@` fijo en la migración de seed. Permite probar el login sin Dashboard; se documenta como no apto para producción.
- **Sí:** UUIDs fijos para staff e identidad. Dan referencias estables a futuras specs y al frontend.
- **No:** Auth Hooks o custom claims. El rol ya vive en `public.users` y no hace falta meterlo en el JWT para esta spec.
- **No:** Adoptar el CLI de Supabase. SPEC 07 ya estableció `supabase/migrations/` + `execute_sql` como fuente de verdad.
- **No:** Migración de rollback. El proyecto aún no tiene flujo de `down`.
- **No:** Cambios en la app. Esta spec es solo de base de datos; no hay lint ni typecheck que ejecutar.

## Risks

| Risk | Mitigation |
| --- | --- |
| Un error en el trigger bloquea el signup, porque se ejecuta en la misma transacción que `auth.users` | Función pequeña, sin llamadas externas, con fallbacks para los campos `NOT NULL` y probada con la fila staff antes de cerrar. |
| Un usuario edita `raw_user_meta_data` para escalar privilegios | El trigger ignora `role`; siempre crea `parent`. El rol `staff` solo se asigna por SQL administrativo. |
| `SECURITY DEFINER` expuesto vía RPC | Función en `private`, `EXECUTE` revocado a `public`/`anon`/`authenticated` y auditoría con `get_advisors`. |
| RLS sin policies bloquea las lecturas desde el cliente | Intencional hasta la spec de Auth; queda registrado en decisions y criterios. |
| La credencial de prueba acaba en un entorno real | Está solo en la migración de seed, con el email `vespinoza@google.com` y el password `Abc12345@`; documentar que debe eliminarse o rotarse antes de producción. |
| La guardería sembrada no existe en otro entorno | El fallback del trigger y la FK dependen del UUID `00000000-0000-0000-0000-000000000001` de SPEC 07; la spec declara esa dependencia. |
| Deriva entre el archivo de migración y la base remota | Aplicar siempre el contenido exacto del archivo y verificar con `information_schema`, `pg_proc` y `pg_trigger`. |

## What is **not** in this spec

- Los enums `relationship_type`, `invitation_status`, `post_type` y `child_status`.
- Las tablas `rooms`, `children`, `parent_children`, `invitations`, `posts`, `post_children`, `post_photos`, `reactions`, `comments`, `daily_summaries` y `devices`.
- Policies de RLS y autorización por JWT.
- Cliente Supabase en Next.js, login desde la UI y variables públicas.
- Flujo de invitaciones y alta de padres.
- CLI de Supabase, historial nativo de migraciones y rollbacks.
- Credenciales de producción.
- Cambios en `app/`, `components/` o `package.json`.

Cada uno de esos, si llega, va en su propia spec.
