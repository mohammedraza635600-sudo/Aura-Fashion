-- Aura Fashion: CRM + admin panel setup. Run once in Supabase SQL Editor, AFTER setup.sql.
-- Before running, replace YOUR_EMAIL at the bottom with the email you will log in with.

-- 1. Product media: up to 6 photos and 2 videos per product
alter table public.products
  add column if not exists images text[] not null default '{}',
  add column if not exists videos text[] not null default '{}';
alter table public.products add constraint products_media_limits
  check (cardinality(images) <= 6 and cardinality(videos) <= 2);

-- 2. Admins and their permissions
create table public.admins (
  email text primary key check (email = lower(email)),
  name text not null default '',
  role text not null default 'staff' check (role in ('owner','staff')),
  permissions text[] not null default '{}',
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.admins enable row level security;

create function public.my_email() returns text language sql stable set search_path = ''
as $$ select lower(coalesce(auth.jwt() ->> 'email', '')) $$;
create function public.is_admin() returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.admins a where a.active and a.email = public.my_email()) $$;
create function public.is_owner() returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.admins a where a.active and a.role = 'owner' and a.email = public.my_email()) $$;
create function public.has_perm(p text) returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.admins a where a.active and a.email = public.my_email()
  and (a.role = 'owner' or p = any (a.permissions))) $$;
revoke execute on function public.my_email(), public.is_admin(), public.is_owner(), public.has_perm(text) from public, anon;
grant execute on function public.my_email(), public.is_admin(), public.is_owner(), public.has_perm(text) to authenticated;

create policy "Read own admin row, or all if you manage admins" on public.admins
  for select to authenticated using (email = public.my_email() or public.has_perm('admins.manage'));
create policy "Managers add admins" on public.admins
  for insert to authenticated with check (public.has_perm('admins.manage') and (role = 'staff' or public.is_owner()));
create policy "Managers edit admins" on public.admins
  for update to authenticated using (public.has_perm('admins.manage') and (role = 'staff' or public.is_owner()))
  with check (public.has_perm('admins.manage') and (role = 'staff' or public.is_owner()));
create policy "Managers remove admins" on public.admins
  for delete to authenticated using (public.has_perm('admins.manage') and (role = 'staff' or public.is_owner()));

-- 3. Products: who can see, add, edit, delete
create policy "Admins view all products" on public.products for select to authenticated using (public.is_admin());
create policy "Add products" on public.products for insert to authenticated with check (public.has_perm('products.add'));
create policy "Edit products" on public.products for update to authenticated
  using (public.has_perm('products.edit')) with check (public.has_perm('products.edit'));
create policy "Delete products" on public.products for delete to authenticated using (public.has_perm('products.delete'));

-- 4. Customers (CRM), created automatically from orders
create table public.customers (
  id uuid primary key default gen_random_uuid(),
  phone text not null unique,
  name text not null default '',
  notes text not null default '',
  tags text[] not null default '{}',
  created_at timestamptz not null default now()
);
alter table public.customers enable row level security;
create policy "View customers" on public.customers for select to authenticated using (public.has_perm('customers.view'));
create policy "Edit customers" on public.customers for update to authenticated
  using (public.has_perm('customers.edit')) with check (public.has_perm('customers.edit'));

-- 5. Orders: tracking fields, status list, and who can see or update
alter table public.orders
  add column if not exists order_no bigint generated always as identity,
  add column if not exists customer_id uuid references public.customers(id) on delete set null,
  add column if not exists courier text not null default '',
  add column if not exists tracking_no text not null default '',
  add column if not exists payment_status text not null default 'pending' check (payment_status in ('pending','paid','refunded')),
  add column if not exists notes text not null default '',
  add column if not exists updated_at timestamptz not null default now();
alter table public.orders add constraint orders_status_check
  check (status in ('new','confirmed','packed','shipped','delivered','cancelled','returned'));
create policy "View orders" on public.orders for select to authenticated using (public.has_perm('orders.view'));
create policy "Update orders" on public.orders for update to authenticated
  using (public.has_perm('orders.update')) with check (public.has_perm('orders.update'));

create table public.order_events (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  status text not null,
  note text not null default '',
  by_email text not null default '',
  created_at timestamptz not null default now()
);
alter table public.order_events enable row level security;
create policy "View order events" on public.order_events for select to authenticated using (public.has_perm('orders.view'));
create policy "Add order events" on public.order_events for insert to authenticated with check (public.has_perm('orders.update'));

create function public.link_customer() returns trigger language plpgsql security definer set search_path = public as $$
declare cid uuid; ph text := regexp_replace(new.phone, '\D', '', 'g');
begin
  insert into public.customers (phone, name) values (ph, new.customer_name)
  on conflict (phone) do update set name = excluded.name returning id into cid;
  new.customer_id := cid;
  return new;
end $$;
revoke execute on function public.link_customer() from public, anon, authenticated;
create trigger orders_link_customer before insert on public.orders
  for each row execute function public.link_customer();

insert into public.customers (phone, name)
select distinct on (regexp_replace(phone, '\D', '', 'g')) regexp_replace(phone, '\D', '', 'g'), customer_name
from public.orders order by regexp_replace(phone, '\D', '', 'g'), created_at desc
on conflict (phone) do nothing;
update public.orders o set customer_id = c.id from public.customers c
where c.phone = regexp_replace(o.phone, '\D', '', 'g') and o.customer_id is null;

-- 6. Storage for product photos and videos (max 50 MB per file)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('product-media', 'product-media', true, 52428800,
  array['image/jpeg','image/png','image/webp','video/mp4','video/webm','video/quicktime'])
on conflict (id) do nothing;
create policy "Admins upload product media" on storage.objects for insert to authenticated
  with check (bucket_id = 'product-media' and (public.has_perm('products.add') or public.has_perm('products.edit')));
create policy "Admins delete product media" on storage.objects for delete to authenticated
  using (bucket_id = 'product-media' and (public.has_perm('products.delete') or public.has_perm('products.edit')));

-- 7. Your owner account (full access). Use the same email you sign up with in the admin panel.
insert into public.admins (email, name, role) values (lower('YOUR_EMAIL'), 'Owner', 'owner');
