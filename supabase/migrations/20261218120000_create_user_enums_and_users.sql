create type public.user_role as enum ('staff', 'parent', 'admin');

create type public.user_status as enum ('pending', 'active');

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

create trigger set_users_updated_at
  before update on public.users
  for each row
  execute function public.set_updated_at();

alter table public.users enable row level security;

revoke insert, update, delete, truncate, references, trigger on public.users from anon;
revoke truncate, references, trigger on public.users from authenticated;
grant select on public.users to anon;
grant select, insert, update, delete on public.users to authenticated;
grant all on public.users to service_role;

create schema if not exists private;

create function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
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

  return new;
end;
$$;

revoke execute on function private.handle_new_user() from public, anon, authenticated;
grant execute on function private.handle_new_user() to supabase_auth_admin;

create trigger on_auth_user_created
  after insert on auth.users
  for each row
  execute function private.handle_new_user();
