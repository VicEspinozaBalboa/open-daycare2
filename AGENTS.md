<!-- BEGIN:nextjs-agent-rules -->

# This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` before writing any code. Heed deprecation notices.

<!-- END:nextjs-agent-rules -->

## Commands

- `npm run dev` — dev server at http://localhost:3000
- `npm run lint` — runs `eslint` (flat config, ESLint 9). This is **not** `next lint`; don't run `next lint`.
- Typecheck: `npx tsc --noEmit` (there is no `typecheck` script).
- No test framework is configured — don't invent test commands.

## Stack notes

- Next.js 16.2.10 (App Router) + React 19.2.4. TypeScript strict, `noEmit`, `moduleResolution: bundler`.
- Path alias `@/*` maps to the repo root (`./*`), not `src/`.
- Tailwind CSS v4: configured inline via `@import "tailwindcss"` + `@theme` in `app/globals.css` and the `@tailwindcss/postcss` plugin. There is **no** `tailwind.config.ts`; do not create one.

## Project context

- `open-daycare`: a Spanish-language daycare management app (staff + family/parent flows). UI copy is in Spanish.
- `app/page.tsx` is still the default create-next-app scaffold — the real UI has not been built yet.
- `references/pantallas/*.dc.html` are the design source of truth for each screen; open `references/pantallas/index.dc.html` for the catalog of 15 screens. `references/screenshots/*.png` are rendered previews. Implement against these: fonts are Fredoka (headings) + Nunito (body) on a warm palette (background `#f6ecdf`, accent `#d9583c`/`#f2937a`, staff blue `#2e89a6`, family purple `#7b5fc0`).

## Supabase / Database

- The backend runs on Supabase (Postgres). The full schema reference lives at `../../07-DB-Schema/opendaycare-database-schema.md` (also exposed as the `docs` reference in `opencode.json`). Read it before designing queries, migrations, or RLS.
- App-to-DB access uses Supabase's Next.js packages: `@supabase/supabase-js` + `@supabase/ssr`. Use the shared helpers: `utils/supabase/client.ts` (`createBrowserClient`, client components), `utils/supabase/server.ts` (`createServerClient` + `cookies()`, server components/actions/route handlers), and `utils/supabase/middleware.ts` (`updateSession`) wired from `proxy.ts` (Next.js 16 entrypoint; not `middleware.ts`) to refresh sessions via `auth.getClaims()`.
- Env: `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` in `.env.local`; `SUPABASE_DB_PASSWORD` in `.env` (template in `.env.template`). Never commit `.env*` (except `.env.template`) and never expose `service_role`/secret keys to the browser — only `NEXT_PUBLIC_*` reaches the client.
- Supabase MCP tools are available: use `list_tables`/`execute_sql` to inspect and query, `apply_migration` for DDL, and `get_advisors`/`get_issues` to check security and performance after changes.
- Supabase changes frequently. Before implementing, load the `supabase` skill (it points to current docs/changelog) instead of relying on training data.

## MCPs

- Playwright: screenshots and any Playwright output go in `.playwright-mcp/` (gitignored).
- Context7: use it to fetch current framework docs instead of relying on training data.
- Supabase: inspect schema/data, run migrations, and audit security/performance (see the Supabase section above).

## Agents

- `spec-verifier`: Verifies acceptance criteria of a spec file. Reviews implementation against each criterion, fixes code/spec issues found, and marks checkboxes. Uses Playwright MCP with vision to compare screenshots against references, and Context7 MCP to validate Next.js best practices.

## Skills

- `/spec` — diseña especificaciones (spec-driven) antes de escribir código.
- `/spec-impl` — implementa una spec aprobada en una rama propia, paso a paso.
- `/verify-spec` — verifica los criterios de aceptación de una spec.
- `supabase` — **cargar antes de cualquier tarea con Supabase** (Auth, RLS, Storage, Edge Functions, `supabase-js`/`@supabase/ssr`, migraciones, CLI/MCP, debugging/logs). Apunta a docs y changelog actuales.
- `supabase-postgres-best-practices` — **cargar antes de escribir/cambiar cualquier cosa en Postgres**: esquema, tipos de columnas, migraciones, RLS y políticas, índices, triggers, funciones, pg_cron/pgmq, pgvector, y al diagnosticar queries lentas/timeouts/bloqueos.

## Specs

- Save specs under `spec/`.
- Database-related specs (schema, migrations, RLS, tables, SQL functions, indexes, policies, etc.) must go in `spec/database/`.

## Reglas de código

- Usar código limpio, nombres, funciones, variables, etc. en inglés.
