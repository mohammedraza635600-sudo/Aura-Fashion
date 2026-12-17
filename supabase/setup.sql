-- Aura Fashion: tables already created in the Supabase project "aurelia".
-- Kept here for reference, and to recreate the setup in another project.

create table public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text not null check (category in ('T-shirts','Shirts','Shoes','Watches','Sunglasses')),
  description text not null default '',
  price integer not null check (price >= 0),
  image_url text,
  in_stock boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);
alter table public.products enable row level security;
create policy "Anyone can view products in stock" on public.products
  for select to anon, authenticated using (in_stock);

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null check (char_length(customer_name) between 1 and 100),
  phone text not null check (char_length(phone) between 7 and 20),
  items jsonb not null check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) between 1 and 50),
  total integer not null default 0 check (total >= 0),
  status text not null default 'new',
  created_at timestamptz not null default now()
);
alter table public.orders enable row level security;
create policy "Anyone can place an order" on public.orders
  for insert to anon, authenticated with check (status = 'new');

-- The total is always calculated on the server from the product prices.
create function public.set_order_total() returns trigger
language plpgsql security definer set search_path = public as $$
declare t integer;
begin
  select coalesce(sum(p.price * greatest((i->>'qty')::int, 1)), 0) into t
  from jsonb_array_elements(new.items) i
  join public.products p on p.id = (i->>'id')::uuid;
  if t = 0 then raise exception 'invalid order'; end if;
  new.total := t;
  new.status := 'new';
  return new;
end $$;
revoke execute on function public.set_order_total() from public, anon, authenticated;
create trigger orders_set_total before insert on public.orders
  for each row execute function public.set_order_total();

insert into public.products (name, category, description, price, sort_order) values
 ('Heavyweight cotton tee','T-shirts','240 GSM, boxy fit',1900,1),
 ('Supima crew tee','T-shirts','Soft, lightweight, slim fit',2400,2),
 ('Washed linen shirt','Shirts','Pure linen, mother-of-pearl buttons',4900,3),
 ('Oxford cotton shirt','Shirts','Brushed cotton, button-down',3900,4),
 ('Leather sneakers','Shoes','Full-grain leather, rubber sole',8900,5),
 ('Suede loafers','Shoes','Hand-stitched, leather sole',10900,6),
 ('Automatic dress watch','Watches','Steel case, leather strap',18900,7),
 ('Minimal quartz watch','Watches','Sapphire glass, mesh strap',9900,8),
 ('Aviator sunglasses','Sunglasses','Polarised lenses, steel frame',7900,9),
 ('Acetate wayfarers','Sunglasses','UV400 lenses, acetate frame',6500,10);
