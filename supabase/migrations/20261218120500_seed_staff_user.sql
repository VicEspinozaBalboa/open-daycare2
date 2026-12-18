insert into auth.users (
  id,
  email,
  encrypted_password,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data
)
values (
  '00000000-0000-0000-0000-000000000002',
  'vespinoza@google.com',
  extensions.crypt('Abc12345@', extensions.gen_salt('bf')),
  now(),
  '{"provider":"email","providers":["email"]}'::jsonb,
  '{"daycare_id":"00000000-0000-0000-0000-000000000001","full_name":"Staff Demo"}'::jsonb
)
on conflict (id) do nothing;

insert into auth.identities (
  id,
  user_id,
  provider_id,
  provider,
  identity_data
)
values (
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000002',
  'email',
  '{"sub":"00000000-0000-0000-0000-000000000002","email":"vespinoza@google.com","email_verified":true}'::jsonb
)
on conflict (id) do nothing;

update public.users
set role = 'staff'
where id = '00000000-0000-0000-0000-000000000002';
