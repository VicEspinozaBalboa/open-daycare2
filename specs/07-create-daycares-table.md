# SPEC 07 — Migración inicial de la tabla `daycares`

> **Estado:** Implementado
> **Depende de:** Ninguna (primera spec de base de datos)
> **Fecha:** 2026-12-04
> **Objetivo:** Crear `public.daycares` en Supabase mediante migraciones SQL versionadas, con RLS activo y una guardería inicial sembrada.

## Por qué existe esta spec

La base de Supabase está vacía (0 tablas y 0 migraciones). Antes de construir las demás tablas del esquema, esta spec establece una sola cosa: el patrón de migraciones versionadas en `supabase/migrations/` y la entidad raíz `daycares`. Sin este patrón, cada tabla futura se aplicaría de forma improvisada y sin historial en el repositorio.

## Scope

**In:**

- Crear la carpeta `supabase/migrations/` como fuente de verdad de las migraciones, sin instalar el CLI de Supabase ni fabricar tablas internas del CLI.
- Migración DDL `supabase/migrations/20261204120000_create_daycares.sql`:
  - Crear `public.daycares` con `id`, `name`, `created_at` y `updated_at`.
  - `id uuid` PK con `default gen_random_uuid()`.
  - `name text NOT NULL` con `CHECK` que rechaza cadenas vacías o solo espacios.
  - `created_at` y `updated_at` `timestamptz NOT NULL DEFAULT now()`.
  - Trigger `BEFORE UPDATE` que actualiza `updated_at`.
  - `ALTER TABLE public.daycares ENABLE ROW LEVEL SECURITY`.
- Migración de datos `supabase/migrations/20261204120500_seed_daycares.sql`:
  - Insertar una guardería inicial con UUID fijo `00000000-0000-0000-0000-000000000001` y nombre `Guardería Sala Soles`.
  - El `INSERT` usa `ON CONFLICT (id) DO NOTHING` para poder aplicarse más de una vez sin duplicar.
- Aplicar ambas migraciones con el MCP `execute_sql`, en orden, pasando el contenido exacto de cada archivo.
- Verificar el resultado con `list_tables`, consultas SQL directas y `get_advisors` (security).
- Documentar en la spec que `list_migrations` seguirá vacío porque el historial nativo lo crea el CLI.

**Out of scope (para specs futuras):**

- El resto de las tablas del esquema (`users`, `rooms`, `children`, `parent_children`, `invitations`, `posts`, etc.).
- Crear enums (`user_role`, `user_status`, `relationship_type`, `invitation_status`, `post_type`, `child_status`).
- Policies de RLS. En esta spec RLS queda habilitado pero sin policies.
- Cliente Supabase en la app: `supabase-js`, `@supabase/ssr`, variables `NEXT_PUBLIC_*`, consultas desde Next.js.
- Adoptar el CLI de Supabase, `config.toml` o la tabla `supabase_migrations.schema_migrations`.
- Seeds adicionales o datos de demo de otras tablas.
- Migraciones de rollback (`down`).
- Cambios de UI o de código de la aplicación.

## Data model

Tabla nueva `public.daycares`:

```sql
create table public.daycares (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(btrim(name)) > 0),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
```

Convenciones:

- `id` es `uuid` con default `gen_random_uuid()` (pgcrypto 1.3 ya disponible en el proyecto).
- `name` no es único: dos guarderías podrían tener el mismo nombre en el futuro.
- `updated_at` se mantiene con una función trigger reutilizable `public.set_updated_at()` y un trigger `set_daycares_updated_at`.
- RLS habilitado en la tabla, sin policies en esta spec.

Fila sembrada:

```sql
insert into public.daycares (id, name)
values ('00000000-0000-0000-0000-000000000001', 'Guardería Sala Soles')
on conflict (id) do nothing;
```

## Implementation plan

1. **Crear la carpeta y la migración DDL.** Crear `supabase/migrations/20261204120000_create_daycares.sql` con:
   - `create table public.daycares` según el data model.
   - Función `public.set_updated_at()` con `create or replace function`, `returns trigger`, `language plpgsql`, `set search_path = ''` y cuerpo `new.updated_at = now(); return new;`.
   - Trigger `set_daycares_updated_at` `before update on public.daycares for each row execute function public.set_updated_at()`.
   - `alter table public.daycares enable row level security;`.
   - _Prueba: el archivo existe y su SQL es sintácticamente válido._

2. **Aplicar la migración DDL.** Ejecutar el contenido de `20261204120000_create_daycares.sql` con el MCP `execute_sql`. _Prueba: `list_tables` muestra `public.daycares`; una consulta a `information_schema.columns` devuelve las 4 columnas con sus tipos y defaults._

3. **Verificar RLS y el trigger.** Consultar `pg_class.relrowsecurity` para `public.daycares` (debe ser `true`). Actualizar el nombre de una fila temporal (o la sembrada en el paso 5) y comprobar que `updated_at` cambia. _Prueba: `relrowsecurity = true` y `updated_at` mayor que `created_at` tras el `UPDATE`._

4. **Crear y aplicar la migración de seed.** Crear `supabase/migrations/20261204120500_seed_daycares.sql` con el `INSERT` del data model y aplicarla con `execute_sql`. _Prueba: `select id, name from public.daycares` devuelve la fila con el UUID fijo._

5. **Verificar idempotencia del seed.** Ejecutar de nuevo el contenido de la migración de seed. _Prueba: sigue habiendo exactamente una fila con ese UUID._

6. **Auditar seguridad.** Ejecutar `get_advisors` con tipo `security`. _Prueba: no hay hallazgos críticos. El aviso informativo `rls_enabled_no_policy` sobre `daycares` es esperado y se documenta como intencional._

7. **Cierre.** Registrar en la spec la evidencia de verificación (tabla listada, columnas, RLS, fila sembrada). No se toca código de la app, así que no se ejecutan lint ni typecheck.

## Acceptance criteria

- [x] Existe `supabase/migrations/20261204120000_create_daycares.sql`.
- [x] Existe `supabase/migrations/20261204120500_seed_daycares.sql`.
- [x] `list_tables` (schema `public`) incluye `daycares`.
- [x] `public.daycares` tiene exactamente las columnas `id`, `name`, `created_at`, `updated_at`.
- [x] `id` es `uuid`, PK, con default `gen_random_uuid()`.
- [x] `name` es `text` y `NOT NULL`.
- [x] Insertar `name = ''` o `name = '   '` falla por el `CHECK`.
- [x] `created_at` y `updated_at` son `timestamptz NOT NULL DEFAULT now()`.
- [x] Un `UPDATE` sobre una fila cambia `updated_at` automáticamente.
- [x] `public.daycares` tiene RLS habilitado (`relrowsecurity = true`).
- [x] No existen policies en `public.daycares` (cuenta 0), de forma intencional.
- [x] Existe una fila con `id = '00000000-0000-0000-0000-000000000001'` y `name = 'Guardería Sala Soles'`.
- [x] Aplicar de nuevo el seed no duplica la fila.
- [x] `get_advisors` (security) no reporta hallazgos críticos; el aviso `rls_enabled_no_policy` está documentado como esperado.
- [x] `list_migrations` sigue vacío y eso está documentado como comportamiento esperado sin CLI.
- [x] No se modificó ningún archivo de la aplicación (`app/`, `components/`, `components`, `package.json`).

## Decisions

- **Sí:** `supabase/migrations/` como fuente de verdad y `execute_sql` para aplicar. Evita instalar el CLI y mantiene las migraciones versionadas en git.
- **No:** Instalar el CLI de Supabase en esta spec. Añade setup, `config.toml` y linking que no son necesarios para crear la primera tabla.
- **No:** Crear a mano `supabase_migrations.schema_migrations`. La tabla no existe; replicar la estructura interna del CLI es frágil. Cuando se adopte el CLI se hará baseline/repair.
- **Sí:** `updated_at` con trigger, aunque el doc de `daycares` solo lista `created_at`. Alinea la tabla con la convención general del esquema y evita mantenerlo a mano.
- **Sí:** `name NOT NULL` con `CHECK` de no vacío. El doc no lo especifica, pero una guardería sin nombre no tiene sentido.
- **No:** `UNIQUE` en `name`. Dos guarderías podrían llamarse igual; la identidad es el `id`.
- **Sí:** RLS habilitado desde la primera migración. Es la práctica segura en `public`; las policies llegan con la spec de Auth.
- **Sí:** Seed en migración separada del DDL. Permite aplicar el esquema sin datos en otros entornos.
- **Sí:** UUID fijo para la guardería inicial. Da una referencia estable a specs futuras y al frontend.
- **No:** Enums u otras tablas. Cada una va en su propia spec cuando se necesite.
- **No:** Migración de rollback. El proyecto aún no tiene un flujo de `down`; se puede añadir junto con el CLI.

## Risks

| Risk | Mitigation |
| --- | --- |
| `execute_sql` no registra historial de migraciones | `supabase/migrations/` es la fuente de verdad; al adoptar el CLI se hace baseline/repair. `list_migrations` vacío queda documentado. |
| RLS sin policies bloquea lecturas de `anon`/`authenticated` | Es intencional hasta la spec de Auth. No hay cliente Supabase en la app todavía. |
| El seed se aplica en un entorno que no lo quiere | Está en una migración separada; se puede omitir. El `ON CONFLICT` lo hace idempotente. |
| La función `public.set_updated_at()` choca con una futura función con el mismo nombre | Se crea con `create or replace` y un nombre genérico pensado para reutilizar en todas las tablas. |
| Deriva entre el archivo de migración y la base | Se aplica siempre el contenido exacto del archivo y se verifica con `list_tables` e `information_schema`. |

## What is **not** in this spec

- Las demás tablas y enums del esquema.
- Policies de RLS.
- Cliente Supabase en Next.js (`supabase-js`, `@supabase/ssr`, variables de entorno públicas).
- Adopción del CLI de Supabase e historial nativo de migraciones.
- Seeds de otras tablas o datos de demo adicionales.
- Migraciones de rollback.
- Cambios de UI o de código de la aplicación.

Cada uno de esos, si llega, va en su propia spec.

## Verification evidence

Verificado el 2026-12-04 en la rama `spec-07-create-daycares-table`.

- Migraciones versionadas creadas en `supabase/migrations/`:
  - `20261204120000_create_daycares.sql`
  - `20261204120500_seed_daycares.sql`
- Aplicadas con el MCP `execute_sql` usando el contenido exacto de cada archivo.
- `list_tables` (schema `public`) incluye `public.daycares` con `rls_enabled: true`.
- Columnas verificadas con `information_schema.columns`:

  | Columna | Tipo | Nullable | Default |
  | --- | --- | --- | --- |
  | `id` | `uuid` | `NO` | `gen_random_uuid()` |
  | `name` | `text` | `NO` | — |
  | `created_at` | `timestamp with time zone` | `NO` | `now()` |
  | `updated_at` | `timestamp with time zone` | `NO` | `now()` |

- RLS: `pg_class.relrowsecurity = true`; `pg_policies` devuelve `0` policies (intencional).
- Trigger `set_daycares_updated_at` presente. Un `UPDATE` de prueba movió `updated_at` de `2026-12-04 22:42:24.697678+00` a `2026-12-04 22:42:27.786849+00`; la fila temporal se eliminó al terminar.
- Seed: existe `id = '00000000-0000-0000-0000-000000000001'`, `name = 'Guardería Sala Soles'`.
- Idempotencia: reaplicar el seed deja exactamente `1` fila con ese UUID.
- `get_advisors` (security): sin hallazgos críticos. `rls_enabled_no_policy` sobre `daycares` es `INFO` y esperado. Aparecen además dos `WARN` preexistentes sobre `public.rls_auto_enable()` (`SECURITY DEFINER`), ajenos a esta spec.
- `list_migrations` sigue vacío: el historial nativo lo crea el CLI, que no se adopta en esta spec.
- No se modificó ningún archivo de la aplicación.
