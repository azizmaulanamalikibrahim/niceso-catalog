-- =====================================================================
-- NICESO CATALOG - MIGRASI v2 (aman dijalankan berulang kali)
-- Jalankan SEKALI di Supabase: SQL Editor -> New query -> tempel -> Run
-- Tidak menghapus / mengubah data lama. Hanya MENAMBAH kolom, tabel, fungsi.
-- Aplikasi tetap berjalan normal walau migrasi ini belum dijalankan
-- (fitur baru akan nonaktif sampai migrasi dijalankan).
-- =====================================================================

-- 1) Kolom tambahan ---------------------------------------------------
alter table categories add column if not exists sort_order int  not null default 0;
alter table categories add column if not exists priority   boolean not null default false;
alter table products   add column if not exists barcode    text;
create index if not exists products_barcode_idx on products (barcode);

-- 2) Tabel views lama (jika belum ada) - dipakai oleh Produk Populer lama --
create table if not exists product_views (
  product_id uuid primary key references products(id) on delete cascade,
  views bigint not null default 0
);
alter table product_views enable row level security;
do $$ begin
  if not exists (select 1 from pg_policies where tablename='product_views' and policyname='views read') then
    create policy "views read" on product_views for select using (true);
  end if;
end $$;

-- 3) Tabel aktivitas pengguna ------------------------------------------
-- kind: 'search' (pencarian, 1 poin) | 'open' (klik/buka detail, 2 poin)
--       'fav' / 'unfav' (hanya statistik, 0 poin)
create table if not exists product_activity (
  id bigint generated always as identity primary key,
  product_id uuid not null references products(id) on delete cascade,
  kind text not null check (kind in ('search','open','fav','unfav')),
  client_id text not null default 'anon',
  created_at timestamptz not null default now()
);
create index if not exists pa_time_idx    on product_activity (created_at desc);
create index if not exists pa_product_idx on product_activity (product_id, kind, created_at desc);
create index if not exists pa_dedupe_idx  on product_activity (client_id, product_id, kind, created_at desc);
alter table product_activity enable row level security;
-- Tidak ada policy insert/select langsung: tulis lewat log_activity(), baca hanya admin.
drop policy if exists "activity admin read" on product_activity;
create policy "activity admin read" on product_activity for select using (is_admin());

-- 4) Catat aktivitas (batch, anti-duplikat 30 detik per perangkat+produk+jenis)
create or replace function log_activity(cid text, items jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare it jsonb; pid uuid; k text; c text := left(coalesce(nullif(cid,''),'anon'), 64);
begin
  if jsonb_typeof(items) <> 'array' then return; end if;
  for it in select * from jsonb_array_elements(items) limit 30 loop
    begin
      pid := (it->>'p')::uuid; k := it->>'k';
    exception when others then continue; end;
    if k not in ('search','open','fav','unfav') then continue; end if;
    if not exists (select 1 from products where id = pid) then continue; end if;
    if k in ('search','open') and exists (
         select 1 from product_activity
         where client_id = c and product_id = pid and kind = k
           and created_at > now() - interval '30 seconds') then
      continue;
    end if;
    insert into product_activity (product_id, kind, client_id) values (pid, k, c);
  end loop;
end $$;
grant execute on function log_activity(text, jsonb) to anon, authenticated;

-- 5) Produk populer: skor = pencarian x1 + klik/buka x2. days=0 -> sepanjang waktu
--    (sepanjang waktu juga menambahkan views lama dari product_views sebagai klik)
create or replace function popular_products(days int default 0, lim int default 100)
returns table (product_id uuid, searches bigint, opens bigint, score bigint)
language sql stable security definer set search_path = public as $$
  with a as (
    select pa.product_id,
           count(*) filter (where kind = 'search') as s,
           count(*) filter (where kind = 'open')   as o
    from product_activity pa
    where kind in ('search','open')
      and (days <= 0 or pa.created_at > now() - make_interval(days => days))
    group by pa.product_id
  ), l as (
    select v.product_id, v.views as o from product_views v where days <= 0
  ), m as (
    select coalesce(a.product_id, l.product_id) as product_id,
           coalesce(a.s, 0) as s,
           coalesce(a.o, 0) + coalesce(l.o, 0) as o
    from a full join l on l.product_id = a.product_id
  )
  select m.product_id, m.s::bigint, m.o::bigint, (m.s + 2 * m.o)::bigint
  from m join products p on p.id = m.product_id
  where (m.s + m.o) > 0
  order by (m.s + 2 * m.o) desc, m.product_id
  limit greatest(lim, 1)
$$;
grant execute on function popular_products(int, int) to anon, authenticated;

-- 6) Ringkasan dashboard admin ------------------------------------------
create or replace function admin_overview()
returns json language plpgsql stable security definer set search_path = public as $$
declare r json;
begin
  if not is_admin() then raise exception 'forbidden'; end if;
  select json_build_object(
    'searches_total', (select count(*) from product_activity where kind='search')
                    ,
    'opens_total',    (select count(*) from product_activity where kind='open')
                    + (select coalesce(sum(views),0) from product_views),
    'clients_total',  (select count(distinct client_id) from product_activity),
    'activity_7d',    (select count(*) from product_activity where kind in ('search','open')
                        and created_at > now() - interval '7 days'),
    'fav_total',      (select count(*) from (
                         select distinct on (client_id, product_id) kind
                         from product_activity where kind in ('fav','unfav')
                         order by client_id, product_id, created_at desc) f where kind='fav'),
    'fav_products',   (select count(distinct product_id) from (
                         select distinct on (client_id, product_id) product_id, kind
                         from product_activity where kind in ('fav','unfav')
                         order by client_id, product_id, created_at desc) f where kind='fav')
  ) into r;
  return r;
end $$;
grant execute on function admin_overview() to authenticated;

-- 7) Grafik aktivitas per hari (admin) ----------------------------------
create or replace function admin_activity_daily(days int default 7)
returns table (day date, searches bigint, opens bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'forbidden'; end if;
  return query
  select d::date,
         count(pa.id) filter (where pa.kind='search'),
         count(pa.id) filter (where pa.kind='open')
  from generate_series(((now() at time zone 'Asia/Jakarta')::date) - (greatest(days,1) - 1),
                       (now() at time zone 'Asia/Jakarta')::date, interval '1 day') d
  left join product_activity pa
         on (pa.created_at at time zone 'Asia/Jakarta')::date = d::date and pa.kind in ('search','open')
  group by d order by d;
end $$;
grant execute on function admin_activity_daily(int) to authenticated;

-- 8) Manajemen pengguna (hanya admin; role diubah lewat fungsi aman ini) --
create or replace function admin_list_users()
returns table (id uuid, email text, created_at timestamptz, last_sign_in_at timestamptz, is_admin boolean)
language plpgsql stable security definer set search_path = public, auth as $$
begin
  if not is_admin() then raise exception 'forbidden'; end if;
  return query
  select u.id, u.email::text, u.created_at, u.last_sign_in_at,
         exists (select 1 from public.admins a where a.user_id = u.id)
  from auth.users u order by u.created_at desc;
end $$;
grant execute on function admin_list_users() to authenticated;

create or replace function admin_set_role(uid uuid, make_admin boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'forbidden'; end if;
  if make_admin then
    insert into admins (user_id) values (uid) on conflict do nothing;
  else
    if uid = auth.uid() then raise exception 'Tidak bisa mencabut hak admin akun sendiri'; end if;
    if (select count(*) from admins) <= 1 then raise exception 'Minimal harus ada 1 admin'; end if;
    delete from admins where user_id = uid;
  end if;
end $$;
grant execute on function admin_set_role(uuid, boolean) to authenticated;

-- Selesai. Setelah Run: muat ulang aplikasi / dashboard admin.
