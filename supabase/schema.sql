-- =====================================================================
-- Spice Route POS · database setup (v1.2)
-- Run once in Supabase: SQL Editor → New query → paste all → Run.
-- Safe to run again: it only creates what is missing and replaces functions.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------- tables ----------------------------------------------------

-- One row per business (e.g. Karak Chaa). Owned by one owner login.
create table if not exists public.clients (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null unique references auth.users(id) on delete cascade,
  name        text not null default 'My business',
  settings    jsonb not null default '{}'::jsonb,      -- footer, default GST, discount limit…
  created_at  timestamptz not null default now()
);

-- One row per outlet / store.
create table if not exists public.outlets (
  id               uuid primary key default gen_random_uuid(),
  client_id        uuid not null references public.clients(id) on delete cascade,
  code             text not null check (code ~ '^[A-Z0-9]{1,5}$'),   -- bill prefix, e.g. KC01
  name             text not null,
  address          text not null default '',
  city             text not null default '',
  state            text not null default '',
  gstin            text not null default '',
  phone            text not null default '',
  settings         jsonb not null default '{}'::jsonb,               -- tables, GST %, service charge…
  manager_name     text not null default '',
  manager_pin_hash text,                                              -- bcrypt hash, never the PIN
  pair_code        text unique,                                       -- one-time code to register a tablet
  active           boolean not null default true,
  created_at       timestamptz not null default now(),
  unique (client_id, code)
);

-- Tablets registered to an outlet. Only a hash of the device token is stored.
create table if not exists public.devices (
  id          uuid primary key default gen_random_uuid(),
  outlet_id   uuid not null references public.outlets(id) on delete cascade,
  token_hash  text not null unique,
  name        text not null default 'Device',
  active      boolean not null default true,
  last_seen   timestamptz,
  created_at  timestamptz not null default now()
);

-- Central menu, shared by all outlets of a client.
create table if not exists public.menu_items (
  client_id   uuid not null references public.clients(id) on delete cascade,
  id          text not null,
  name        text not null,
  cat         text not null default 'Other',
  price       numeric(10,2) not null default 0 check (price >= 0),
  veg         boolean not null default true,
  art         text not null default 'roll',
  color       text not null default '#e2a24a',
  on_sale     boolean not null default true,
  deleted     boolean not null default false,
  sort        int not null default 0,
  updated_at  timestamptz not null default now(),
  primary key (client_id, id)
);

-- Every bill from every outlet.
create table if not exists public.orders (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients(id) on delete cascade,
  outlet_id     uuid not null references public.outlets(id) on delete cascade,
  device_id     uuid references public.devices(id) on delete set null,
  inv           text not null,                 -- GST bill number, e.g. KC01/2627/00001
  token         int,
  day           date not null,
  billed_at     timestamptz not null,
  mode          text,                          -- Counter / Table
  order_type    text,                          -- Dine-in / Takeaway / Delivery / Table
  table_ref     text,
  guests        int,
  customer      text,
  pay           text,                          -- Cash / UPI / Card
  lines         jsonb not null default '[]'::jsonb,   -- [{id,n,p,q,v}]
  subtotal      numeric(12,2) not null default 0,
  discount      numeric(12,2) not null default 0,
  service       numeric(12,2) not null default 0,
  cgst          numeric(12,2) not null default 0,
  sgst          numeric(12,2) not null default 0,
  round_off     numeric(12,2) not null default 0,
  total         numeric(12,2) not null default 0,
  status        text not null default 'paid' check (status in ('paid','cancelled')),
  cancel_reason text,
  cancelled_at  timestamptz,
  created_at    timestamptz not null default now(),
  unique (outlet_id, inv)
);
create index if not exists orders_client_day on public.orders (client_id, day);
create index if not exists orders_outlet_day on public.orders (outlet_id, day);
create index if not exists devices_outlet   on public.devices (outlet_id);

-- Device health, reported on every sync (v1.2).
alter table public.devices add column if not exists app_version   text;
alter table public.devices add column if not exists pending       int not null default 0;
alter table public.devices add column if not exists failed        int not null default 0;
alter table public.devices add column if not exists user_agent    text;
alter table public.devices add column if not exists last_error    text;
alter table public.devices add column if not exists last_error_at timestamptz;

-- Error and event log for support (v1.2): from devices, the admin panel and the server.
create table if not exists public.app_logs (
  id           bigint generated always as identity primary key,
  client_id    uuid references public.clients(id) on delete cascade,
  outlet_id    uuid references public.outlets(id) on delete cascade,
  device_id    uuid references public.devices(id) on delete set null,
  source       text not null default 'device',          -- device / admin / server
  level        text not null default 'error' check (level in ('info','warn','error')),
  kind         text not null default 'app',             -- network, sync, storage, app, hang, print, clock, auth
  message      text not null,
  detail       jsonb not null default '{}'::jsonb,
  app_version  text,
  user_agent   text,
  occurred_at  timestamptz not null default now(),
  created_at   timestamptz not null default now()
);
create index if not exists app_logs_client_time on public.app_logs (client_id, occurred_at desc);
create index if not exists app_logs_device_time on public.app_logs (device_id, occurred_at desc);

-- ---------- security: row level security -----------------------------

alter table public.clients    enable row level security;
alter table public.outlets    enable row level security;
alter table public.devices    enable row level security;
alter table public.menu_items enable row level security;
alter table public.orders     enable row level security;
alter table public.app_logs   enable row level security;

-- The signed-in owner's client id (null for anyone else).
create or replace function public.my_client_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.clients where owner_id = auth.uid()
$$;

drop policy if exists clients_owner on public.clients;
create policy clients_owner on public.clients for all to authenticated
  using (owner_id = auth.uid()) with check (owner_id = auth.uid());

drop policy if exists outlets_owner on public.outlets;
create policy outlets_owner on public.outlets for all to authenticated
  using (client_id = public.my_client_id()) with check (client_id = public.my_client_id());

drop policy if exists menu_owner on public.menu_items;
create policy menu_owner on public.menu_items for all to authenticated
  using (client_id = public.my_client_id()) with check (client_id = public.my_client_id());

drop policy if exists orders_owner on public.orders;
create policy orders_owner on public.orders for all to authenticated
  using (client_id = public.my_client_id()) with check (client_id = public.my_client_id());

drop policy if exists devices_owner on public.devices;
create policy devices_owner on public.devices for all to authenticated
  using (outlet_id in (select id from public.outlets where client_id = public.my_client_id()))
  with check (outlet_id in (select id from public.outlets where client_id = public.my_client_id()));

drop policy if exists logs_owner on public.app_logs;
create policy logs_owner on public.app_logs for all to authenticated
  using (client_id = public.my_client_id()) with check (client_id = public.my_client_id());

-- Tablets never read tables directly: they only call the device_* functions below.
revoke all on public.clients, public.outlets, public.devices, public.menu_items, public.orders from anon;
revoke all on public.app_logs from anon;
grant select, insert, delete on public.app_logs to authenticated;
grant select, insert, update, delete on public.clients, public.outlets, public.devices, public.menu_items, public.orders to authenticated;

-- ---------- owner functions -------------------------------------------

-- Creates the owner's business on first login (or returns it).
create or replace function public.ensure_client(p_name text default null) returns public.clients
language plpgsql security definer set search_path = public as $$
declare c public.clients;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into c from public.clients where owner_id = auth.uid();
  if not found then
    insert into public.clients (owner_id, name)
    values (auth.uid(), coalesce(nullif(trim(p_name), ''), 'My business'))
    returning * into c;
  end if;
  return c;
end $$;

-- Sets an outlet manager's PIN (stored as a bcrypt hash).
create or replace function public.set_manager_pin(p_outlet uuid, p_pin text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_pin !~ '^[0-9]{4,6}$' then raise exception 'PIN must be 4 to 6 digits'; end if;
  update public.outlets set manager_pin_hash = crypt(p_pin, gen_salt('bf'))
   where id = p_outlet and client_id = public.my_client_id();
  if not found then raise exception 'Outlet not found'; end if;
end $$;

-- Makes a new one-time pairing code for registering a tablet at an outlet.
create or replace function public.new_pair_code(p_outlet uuid) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare c text;
begin
  loop
    c := upper(substr(encode(gen_random_bytes(6), 'hex'), 1, 8));
    exit when not exists (select 1 from public.outlets where pair_code = c);
  end loop;
  update public.outlets set pair_code = c
   where id = p_outlet and client_id = public.my_client_id();
  if not found then raise exception 'Outlet not found'; end if;
  return c;
end $$;

-- Totals for the owner's reports (respects row level security).
create or replace function public.report_summary(p_from date, p_to date, p_outlet uuid default null) returns json
language sql stable security invoker set search_path = public as $$
  with f as (
    select * from public.orders
     where client_id = public.my_client_id()
       and day between p_from and p_to
       and (p_outlet is null or outlet_id = p_outlet)
  ), p as (select * from f where status = 'paid')
  select json_build_object(
    'net',           coalesce((select sum(total) from p), 0),
    'bills',         (select count(*) from p),
    'gst',           coalesce((select sum(cgst + sgst) from p), 0),
    'disc',          coalesce((select sum(discount) from p), 0),
    'cancelled',     (select count(*) from f where status = 'cancelled'),
    'cancelled_amt', coalesce((select sum(total) from f where status = 'cancelled'), 0),
    'by_outlet', coalesce((select json_agg(r order by r.net desc) from (
        select o.id, o.code, o.name, o.city, coalesce(sum(p.total), 0) as net, count(p.id) as bills
          from public.outlets o left join p on p.outlet_id = o.id
         where o.client_id = public.my_client_id() and (p_outlet is null or o.id = p_outlet)
         group by o.id) r), '[]'::json),
    'by_pay', coalesce((select json_object_agg(pay, amt) from (
        select coalesce(pay, 'Other') as pay, sum(total) as amt from p group by 1) s), '{}'::json),
    'by_day', coalesce((select json_agg(s order by s.day) from (
        select day, sum(total) as net, count(*) as bills from p group by day) s), '[]'::json),
    'top_items', coalesce((select json_agg(s) from (
        select l->>'n' as name, sum((l->>'q')::numeric) as qty,
               sum((l->>'q')::numeric * (l->>'p')::numeric) as amt
          from p, jsonb_array_elements(p.lines) l
         group by 1 order by 3 desc limit 10) s), '[]'::json)
  )
$$;

-- ---------- device (outlet tablet) functions --------------------------

-- Internal: finds an active device from its secret token.
create or replace function public._device(p_token text) returns public.devices
language sql stable security definer set search_path = public, extensions as $$
  select d.* from public.devices d join public.outlets o on o.id = d.outlet_id
   where d.token_hash = encode(digest(p_token, 'sha256'), 'hex') and d.active and o.active
$$;

-- Registers a tablet with a pairing code. Returns the secret device token (shown once).
create or replace function public.pair_device(p_code text, p_name text default 'Device') returns json
language plpgsql security definer set search_path = public, extensions as $$
declare o public.outlets; tok text; d uuid;
begin
  select * into o from public.outlets where pair_code = upper(trim(p_code)) and active;
  if not found then raise exception 'Invalid or already used pairing code'; end if;
  tok := encode(gen_random_bytes(24), 'hex');
  insert into public.devices (outlet_id, token_hash, name, last_seen)
  values (o.id, encode(digest(tok, 'sha256'), 'hex'), coalesce(nullif(trim(p_name), ''), 'Device'), now())
  returning id into d;
  update public.outlets set pair_code = null where id = o.id;
  return json_build_object('token', tok, 'device_id', d, 'outlet_id', o.id, 'code', o.code);
end $$;

-- Uploads new or changed bills and device logs, reports device health, and returns
-- the latest outlet settings and menu. A bill the server cannot save is returned in
-- "rejected" (and logged) instead of failing the whole upload.
drop function if exists public.device_sync(text, jsonb);
create or replace function public.device_sync(p_token text, p_orders jsonb default '[]'::jsonb,
                                              p_logs jsonb default '[]'::jsonb, p_info jsonb default '{}'::jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare d public.devices; o public.outlets; c public.clients; x jsonb;
        saved text[] := '{}'; rejected jsonb := '[]'::jsonb; ver text := left(p_info->>'v', 20);
begin
  d := public._device(p_token);
  if d.id is null then raise exception 'Device not registered or deactivated'; end if;
  select * into o from public.outlets where id = d.outlet_id;
  select * into c from public.clients where id = o.client_id;

  for x in select * from jsonb_array_elements(coalesce(p_orders, '[]'::jsonb)) loop
    begin
      insert into public.orders (client_id, outlet_id, device_id, inv, token, day, billed_at, mode, order_type,
                                 table_ref, guests, customer, pay, lines, subtotal, discount, service, cgst, sgst,
                                 round_off, total, status, cancel_reason, cancelled_at)
      values (o.client_id, o.id, d.id, x->>'inv', nullif(x->>'token', '')::int, (x->>'day')::date,
              to_timestamp((x->>'t')::double precision / 1000), x->>'mode', x->>'type', x->>'table',
              nullif(x->>'guests', '')::int, nullif(x->>'cust', ''), x->>'pay', coalesce(x->'lines', '[]'::jsonb),
              coalesce((x->'c'->>'sub')::numeric, 0), coalesce((x->'c'->>'disc')::numeric, 0),
              coalesce((x->'c'->>'sc')::numeric, 0), coalesce((x->'c'->>'cg')::numeric, 0),
              coalesce((x->'c'->>'sg')::numeric, 0), coalesce((x->'c'->>'ro')::numeric, 0),
              coalesce((x->'c'->>'tot')::numeric, 0),
              case when x->>'st' = 'cancelled' then 'cancelled' else 'paid' end,
              x->>'reason',
              case when x->>'ct' is not null then to_timestamp((x->>'ct')::double precision / 1000) end)
      on conflict (outlet_id, inv) do update set   -- a cancellation is never reverted
        status        = case when public.orders.status = 'cancelled' then 'cancelled' else excluded.status end,
        cancel_reason = coalesce(public.orders.cancel_reason, excluded.cancel_reason),
        cancelled_at  = coalesce(public.orders.cancelled_at, excluded.cancelled_at);
      saved := saved || (x->>'inv');
    exception when others then
      rejected := rejected || jsonb_build_object('inv', x->>'inv', 'error', sqlerrm);
      insert into public.app_logs (client_id, outlet_id, device_id, source, level, kind, message, detail, app_version)
      values (o.client_id, o.id, d.id, 'server', 'error', 'sync',
              'Bill ' || coalesce(x->>'inv', '?') || ' could not be saved: ' || sqlerrm,
              jsonb_build_object('bill', x), ver);
    end;
  end loop;

  for x in select * from jsonb_array_elements(coalesce(p_logs, '[]'::jsonb)) limit 100 loop
    insert into public.app_logs (client_id, outlet_id, device_id, source, level, kind, message, detail,
                                 app_version, user_agent, occurred_at)
    values (o.client_id, o.id, d.id, 'device',
            case when x->>'level' in ('info', 'warn', 'error') then x->>'level' else 'error' end,
            left(coalesce(x->>'kind', 'app'), 20), left(coalesce(x->>'msg', '(no message)'), 500),
            case when jsonb_typeof(x->'detail') = 'object' then x->'detail' else '{}'::jsonb end,
            ver, left(p_info->>'ua', 200),
            coalesce(to_timestamp(nullif(x->>'t', '')::double precision / 1000), now()));
  end loop;
  delete from public.app_logs where device_id = d.id and occurred_at < now() - interval '90 days';

  update public.devices set
    last_seen     = now(),
    app_version   = coalesce(ver, app_version),
    pending       = greatest(0, coalesce((p_info->>'pending')::int, 0) - coalesce(array_length(saved, 1), 0)),
    failed        = coalesce((p_info->>'failed')::int, 0) + jsonb_array_length(rejected),
    user_agent    = coalesce(left(p_info->>'ua', 200), user_agent),
    last_error    = coalesce(left(nullif(p_info->>'last_error', ''), 300), last_error),
    last_error_at = case when nullif(p_info->>'last_error', '') is not null
                         then coalesce(to_timestamp(nullif(p_info->>'last_error_t', '')::double precision / 1000), now())
                         else last_error_at end
  where id = d.id;

  return json_build_object(
    'saved',    saved,
    'rejected', rejected,
    'now',      floor(extract(epoch from now()) * 1000),
    'client',   json_build_object('name', c.name, 'settings', c.settings),
    'outlet',   json_build_object('id', o.id, 'code', o.code, 'name', o.name, 'address', o.address,
                                  'city', o.city, 'state', o.state, 'gstin', o.gstin, 'phone', o.phone,
                                  'settings', o.settings, 'manager_name', o.manager_name,
                                  'has_pin', o.manager_pin_hash is not null),
    'seq', coalesce((select json_object_agg(fy, mx) from (
              select split_part(inv, '/', 2) as fy, max(split_part(inv, '/', 3)::int) as mx
                from public.orders
               where outlet_id = o.id and inv ~ '^[A-Z0-9]+/[0-9]{4}/[0-9]{1,9}$'
               group by 1) s), '{}'::json),
    'cancelled', coalesce((select json_agg(inv) from public.orders
                            where outlet_id = o.id and status = 'cancelled'
                              and day >= current_date - 7), '[]'::json),
    'menu', coalesce((select json_agg(json_build_object('id', m.id, 'name', m.name, 'cat', m.cat,
                                'p', m.price, 'veg', m.veg, 'art', m.art, 'a', m.color, 'on', m.on_sale)
                                order by m.sort, m.name)
                        from public.menu_items m where m.client_id = o.client_id and not m.deleted), '[]'::json)
  );
end $$;

-- Checks the outlet manager's PIN on a registered tablet.
create or replace function public.device_check_pin(p_token text, p_pin text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare d public.devices; h text;
begin
  d := public._device(p_token);
  if d.id is null then return false; end if;
  select manager_pin_hash into h from public.outlets where id = d.outlet_id;
  return h is not null and crypt(p_pin, h) = h;
end $$;

-- ---------- who may call which function -------------------------------

revoke all on function public._device(text) from public, anon, authenticated;
revoke all on function public.my_client_id() from public, anon;
revoke all on function public.ensure_client(text) from public, anon;
revoke all on function public.set_manager_pin(uuid, text) from public, anon;
revoke all on function public.new_pair_code(uuid) from public, anon;
revoke all on function public.report_summary(date, date, uuid) from public, anon;

grant execute on function public.my_client_id() to authenticated;
grant execute on function public.ensure_client(text) to authenticated;
grant execute on function public.set_manager_pin(uuid, text) to authenticated;
grant execute on function public.new_pair_code(uuid) to authenticated;
grant execute on function public.report_summary(date, date, uuid) to authenticated;

grant execute on function public.pair_device(text, text) to anon, authenticated;
grant execute on function public.device_sync(text, jsonb, jsonb, jsonb) to anon, authenticated;
grant execute on function public.device_check_pin(text, text) to anon, authenticated;

-- Done. Next: Authentication → Users → Add user (owner email + password, tick "Auto Confirm User").
