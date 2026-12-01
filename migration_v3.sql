-- =====================================================================
-- NICESO CATALOG - MIGRASI v3: PENGUMUMAN & NOTIFIKASI
-- Jalankan SEKALI melalui Supabase Dashboard -> SQL Editor -> New query.
-- Tidak mengubah tabel atau data katalog yang sudah ada.
-- =====================================================================

create table if not exists public.announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(btrim(title)) > 0),
  content text not null check (length(btrim(content)) > 0),
  type text not null default 'info' check (type in ('promo', 'info')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists announcements_created_at_idx
  on public.announcements (created_at desc);

create index if not exists announcements_active_created_at_idx
  on public.announcements (is_active, created_at desc);

alter table public.announcements enable row level security;

-- Pengunjung aplikasi boleh membaca pengumuman aktif tanpa login.
drop policy if exists "announcements public read active" on public.announcements;
create policy "announcements public read active"
  on public.announcements
  for select
  to anon, authenticated
  using (is_active = true);

-- Admin boleh membaca seluruh pengumuman, termasuk yang disembunyikan.
drop policy if exists "announcements admin read all" on public.announcements;
create policy "announcements admin read all"
  on public.announcements
  for select
  to authenticated
  using (public.is_admin());

-- Hanya admin yang boleh membuat, mengubah, atau menghapus pengumuman.
drop policy if exists "announcements admin insert" on public.announcements;
create policy "announcements admin insert"
  on public.announcements
  for insert
  to authenticated
  with check (public.is_admin());

drop policy if exists "announcements admin update" on public.announcements;
create policy "announcements admin update"
  on public.announcements
  for update
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "announcements admin delete" on public.announcements;
create policy "announcements admin delete"
  on public.announcements
  for delete
  to authenticated
  using (public.is_admin());

grant select on public.announcements to anon, authenticated;
grant insert, update, delete on public.announcements to authenticated;

-- Menjaga updated_at tetap akurat pada setiap perubahan baris.
create or replace function public.set_announcement_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists announcements_set_updated_at on public.announcements;
create trigger announcements_set_updated_at
  before update on public.announcements
  for each row execute function public.set_announcement_updated_at();

-- Sinkronisasi realtime agar indikator pengguna ikut berubah tanpa refresh halaman.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'announcements'
     ) then
    alter publication supabase_realtime add table public.announcements;
  end if;
end;
$$;

-- Selesai. Muat ulang NICESO CATALOG setelah menjalankan migration ini.
