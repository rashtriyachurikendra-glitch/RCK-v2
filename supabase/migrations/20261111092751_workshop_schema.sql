-- Glass Bangle Manager: shared workshop database.
-- Staff share one set of designs and stock. Anonymous users have no access.

create schema if not exists private;

create table public.staff (
  user_id uuid primary key references auth.users (id) on delete cascade,
  role text not null default 'staff' check (role in ('owner', 'staff')),
  created_at timestamptz not null default now()
);

create or replace function private.is_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.staff
    where user_id = (select auth.uid())
  );
$$;

revoke all on function private.is_staff() from public;
grant execute on function private.is_staff() to authenticated;

create table public.designs (
  id bigint generated always as identity primary key,
  name text not null,
  design_type text not null check (design_type in ('Rhinestone Sheet Design', 'Hand Made Design')),
  bangle_type text not null check (bangle_type in ('Chaupela', 'Panali')),
  model jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index designs_name_lower_idx on public.designs (lower(name));

create table public.design_materials (
  id bigint generated always as identity primary key,
  design_id bigint not null references public.designs (id) on delete cascade,
  material_name text not null,
  cost_method text not null,
  price numeric(18, 6) not null check (price >= 0),
  usage numeric(18, 6) not null check (usage >= 0),
  derived_cost numeric(18, 6) not null check (derived_cost >= 0),
  units_per_bangle numeric(18, 6) not null default 0,
  weight_20_units_g numeric(18, 6) not null default 0,
  price_per_kg numeric(18, 6) not null default 0,
  cost_per_bangle numeric(18, 6) not null default 0,
  sample_units numeric(18, 6) not null default 20,
  sample_weight_g numeric(18, 6) not null default 0
);

create index design_materials_design_id_idx on public.design_materials (design_id);

create table public.global_prices (
  key text primary key,
  label text not null,
  value numeric(18, 6) not null check (value >= 0),
  unit text not null,
  updated_at timestamptz not null default now()
);

create table public.price_history (
  id bigint generated always as identity primary key,
  design_id bigint not null references public.designs (id) on delete cascade,
  design_name text not null,
  field_name text not null,
  previous_value numeric(18, 6) not null,
  new_value numeric(18, 6) not null,
  changed_at timestamptz not null default now()
);

create index price_history_design_id_idx on public.price_history (design_id);
create index price_history_changed_at_idx on public.price_history (changed_at desc);

create table public.global_update_history (
  id bigint generated always as identity primary key,
  global_key text not null,
  old_value numeric(18, 6) not null,
  new_value numeric(18, 6) not null,
  affected_count integer not null,
  applied_at timestamptz not null default now()
);

create table public.material_measurements (
  material_name text primary key,
  sample_units numeric(18, 6) not null check (sample_units > 0),
  sample_weight_g numeric(18, 6) not null check (sample_weight_g > 0),
  price_per_kg numeric(18, 6) not null check (price_per_kg >= 0),
  category text not null default 'Hand Made Bangle Material Cost',
  updated_at timestamptz not null default now()
);

create unique index material_measurements_name_lower_idx
  on public.material_measurements (lower(material_name));

create table public.material_update_history (
  id bigint generated always as identity primary key,
  material_name text not null,
  old_price_per_kg numeric(18, 6) not null,
  new_price_per_kg numeric(18, 6) not null,
  affected_count integer not null,
  applied_at timestamptz not null default now()
);

create table public.coloring_batches (
  id bigint generated always as identity primary key,
  note text not null default '',
  purchased_at timestamptz not null default now(),
  sent_to_coloring_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.coloring_batch_lines (
  id bigint generated always as identity primary key,
  batch_id bigint not null references public.coloring_batches (id) on delete cascade,
  size text not null,
  purchased_toda numeric(18, 6) not null check (purchased_toda > 0),
  purchased_bangles numeric(18, 6) not null check (purchased_bangles > 0),
  received_bangles numeric(18, 6) not null default 0 check (received_bangles >= 0),
  received_katta numeric(18, 6) not null default 0 check (received_katta >= 0),
  unique (batch_id, size)
);

create unique index coloring_batch_lines_batch_size_lower_idx
  on public.coloring_batch_lines (batch_id, lower(size));
create index coloring_batch_lines_batch_id_idx on public.coloring_batch_lines (batch_id);

create table public.coloring_batch_allocations (
  id bigint generated always as identity primary key,
  line_id bigint not null references public.coloring_batch_lines (id) on delete cascade,
  color text not null,
  allocated_toda numeric(18, 6) not null check (allocated_toda > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index coloring_alloc_line_color_lower_idx
  on public.coloring_batch_allocations (line_id, lower(color));
create index coloring_batch_allocations_line_id_idx
  on public.coloring_batch_allocations (line_id);

create table public.inventory_sheet_batches (
  id bigint generated always as identity primary key,
  material_name text not null,
  sheet_count numeric(18, 6) not null check (sheet_count > 0),
  lines_per_sheet numeric(18, 6) not null check (lines_per_sheet > 0),
  total_lines numeric(18, 6) not null check (total_lines > 0),
  purchased_at timestamptz not null default now(),
  note text not null default '',
  created_at timestamptz not null default now()
);

create index inventory_sheet_batches_name_idx
  on public.inventory_sheet_batches (lower(material_name));

create table public.inventory_transactions (
  id bigint generated always as identity primary key,
  category text not null check (category in ('colored_bangle', 'rhinestone', 'sheet', 'packing')),
  item_name text not null,
  size text,
  unit text not null,
  quantity numeric(18, 6) not null check (quantity > 0),
  direction smallint not null check (direction in (-1, 1)),
  reference_type text,
  reference_id bigint,
  note text not null default '',
  created_at timestamptz not null default now()
);

create index inventory_transactions_category_item_idx
  on public.inventory_transactions (category, lower(item_name));
create index inventory_transactions_category_size_idx
  on public.inventory_transactions (category, lower(size));

create table public.inventory_rhinestone_items (
  material_name text primary key,
  rhinestone_type text not null default '',
  color text not null default '',
  gurus_per_packet numeric(18, 6) not null default 0 check (gurus_per_packet >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index inventory_rhinestone_items_name_lower_idx
  on public.inventory_rhinestone_items (lower(material_name));
create index inventory_rhinestone_items_type_idx
  on public.inventory_rhinestone_items (rhinestone_type);

insert into public.global_prices (key, label, value, unit) values
  ('chaupela_toda', 'Chaupela Toda price', 0, '₹ / Toda'),
  ('panali_toda', 'Panali Toda price', 0, '₹ / Toda'),
  ('making_cost', 'Making / designing cost', 0, '₹ / Katta'),
  ('colouring', 'Colouring price', 11, '₹ / Katta'),
  ('other_expenses', 'Other expenses', 10, '₹ / Katta'),
  ('dibbi_packing', '12-Churi dibbi packing', 3, '₹ / box'),
  ('lunchbox_packing', 'Lunchbox packing', 22, '₹ / lunchbox'),
  ('dhekedari_cost', 'Thekedari price (Hand Made)', 0, '₹ / Katta'),
  ('karigari_per_piece', 'Karigari per piece (Hand Made)', 0, '₹ / piece');

alter table public.staff enable row level security;
alter table public.staff force row level security;

create policy staff_select on public.staff
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or (select private.is_staff())
  );

create policy staff_insert_owner on public.staff
  for insert to authenticated
  with check (
    exists (
      select 1 from public.staff as s
      where s.user_id = (select auth.uid())
        and s.role = 'owner'
    )
  );

create policy staff_delete_owner on public.staff
  for delete to authenticated
  using (
    exists (
      select 1 from public.staff as s
      where s.user_id = (select auth.uid())
        and s.role = 'owner'
    )
    and user_id <> (select auth.uid())
  );

do $$
declare
  t text;
begin
  foreach t in array array[
    'designs',
    'design_materials',
    'global_prices',
    'price_history',
    'global_update_history',
    'material_measurements',
    'material_update_history',
    'coloring_batches',
    'coloring_batch_lines',
    'coloring_batch_allocations',
    'inventory_sheet_batches',
    'inventory_transactions',
    'inventory_rhinestone_items'
  ]
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format(
      'create policy %I on public.%I for select to authenticated using ((select private.is_staff()))',
      t || '_select', t
    );
    execute format(
      'create policy %I on public.%I for insert to authenticated with check ((select private.is_staff()))',
      t || '_insert', t
    );
    execute format(
      'create policy %I on public.%I for update to authenticated using ((select private.is_staff())) with check ((select private.is_staff()))',
      t || '_update', t
    );
    execute format(
      'create policy %I on public.%I for delete to authenticated using ((select private.is_staff()))',
      t || '_delete', t
    );
  end loop;
end $$;

grant usage on schema public to authenticated, service_role;
grant usage on schema private to authenticated;

grant select, insert, delete on public.staff to authenticated;
grant select, insert, update, delete on
  public.designs,
  public.design_materials,
  public.global_prices,
  public.price_history,
  public.global_update_history,
  public.material_measurements,
  public.material_update_history,
  public.coloring_batches,
  public.coloring_batch_lines,
  public.coloring_batch_allocations,
  public.inventory_sheet_batches,
  public.inventory_transactions,
  public.inventory_rhinestone_items
to authenticated;

grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to authenticated, service_role;

create or replace function public.claim_workshop()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in before claiming the workshop.';
  end if;
  lock table public.staff in exclusive mode;
  if exists (select 1 from public.staff) then
    raise exception 'This workshop already has an owner. Ask them to add your email as staff.';
  end if;
  insert into public.staff (user_id, role)
  values ((select auth.uid()), 'owner');
end;
$$;

create or replace function public.add_staff(p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in first.';
  end if;
  if not exists (
    select 1 from public.staff
    where user_id = (select auth.uid())
      and role = 'owner'
  ) then
    raise exception 'Only the workshop owner can add staff.';
  end if;
  select id into v_uid
  from auth.users
  where lower(email) = lower(btrim(p_email));
  if v_uid is null then
    raise exception 'No account exists for that email yet. Ask them to sign up first.';
  end if;
  insert into public.staff (user_id, role)
  values (v_uid, 'staff')
  on conflict (user_id) do nothing;
end;
$$;

create or replace function public.save_design(p_design_id bigint, p_model jsonb)
returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_id bigint;
  v_name text;
  v_old jsonb;
  v_key text;
  v_label text;
  v_old_value numeric;
  v_new_value numeric;
  v_mat jsonb;
  v_old_mat jsonb;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;

  v_name := btrim(coalesce(p_model->>'name', ''));
  if v_name = '' then
    raise exception 'Design name cannot be empty.';
  end if;
  if coalesce(p_model->>'design_type', '') not in ('Rhinestone Sheet Design', 'Hand Made Design') then
    raise exception 'Unknown design type.';
  end if;
  if coalesce(p_model->>'bangle_type', '') not in ('Chaupela', 'Panali') then
    raise exception 'Unknown bangle type.';
  end if;

  if p_design_id is null then
    insert into public.designs (name, design_type, bangle_type, model)
    values (v_name, p_model->>'design_type', p_model->>'bangle_type', p_model)
    returning id into v_id;
  else
    select model into v_old from public.designs where id = p_design_id;
    if v_old is null then
      raise exception 'Design not found.';
    end if;

    for v_key, v_label in
      select * from (values
        ('katta_price', 'Katta price'),
        ('sheet_material_cost_per_bangle', 'Material cost per bangle'),
        ('making_cost', 'Making / designing cost'),
        ('colouring_cost', 'Colouring cost'),
        ('other_expenses', 'Other expenses'),
        ('dibbi_packing', '12-Churi dibbi packing'),
        ('lunchbox_packing', 'Lunchbox packing'),
        ('dhekedari_cost', 'Dhekedari cost'),
        ('karigari_cost', 'Karigari cost')
      ) as fields(key, label)
    loop
      v_old_value := coalesce((v_old->>v_key)::numeric, 0);
      v_new_value := coalesce((p_model->>v_key)::numeric, 0);
      if abs(v_old_value - v_new_value) > 0.000000001 then
        insert into public.price_history (design_id, design_name, field_name, previous_value, new_value)
        values (p_design_id, v_name, v_label, v_old_value, v_new_value);
      end if;
    end loop;

    for v_mat in
      select value from jsonb_array_elements(coalesce(p_model->'materials', '[]'::jsonb))
    loop
      select value into v_old_mat
      from jsonb_array_elements(coalesce(v_old->'materials', '[]'::jsonb)) as value
      where lower(btrim(value->>'material_name')) = lower(btrim(v_mat->>'material_name'))
      limit 1;
      if v_old_mat is not null
         and abs(coalesce((v_old_mat->>'derived_cost')::numeric, 0) - coalesce((v_mat->>'derived_cost')::numeric, 0)) > 0.000000001
      then
        insert into public.price_history (design_id, design_name, field_name, previous_value, new_value)
        values (
          p_design_id,
          v_name,
          'Material: ' || btrim(v_mat->>'material_name') || ' (cost per Katta)',
          coalesce((v_old_mat->>'derived_cost')::numeric, 0),
          coalesce((v_mat->>'derived_cost')::numeric, 0)
        );
      end if;
    end loop;

    update public.designs
    set name = v_name,
        design_type = p_model->>'design_type',
        bangle_type = p_model->>'bangle_type',
        model = p_model,
        updated_at = now()
    where id = p_design_id;
    v_id := p_design_id;
    delete from public.design_materials where design_id = v_id;
  end if;

  for v_mat in
    select value from jsonb_array_elements(coalesce(p_model->'materials', '[]'::jsonb))
  loop
    insert into public.design_materials (
      design_id, material_name, cost_method, price, usage, derived_cost,
      units_per_bangle, weight_20_units_g, price_per_kg, cost_per_bangle,
      sample_units, sample_weight_g
    ) values (
      v_id,
      btrim(v_mat->>'material_name'),
      'Per kg',
      coalesce((v_mat->>'price_per_kg')::numeric, (v_mat->>'price')::numeric, 0),
      coalesce((v_mat->>'usage')::numeric, 0),
      coalesce((v_mat->>'derived_cost')::numeric, 0),
      coalesce((v_mat->>'units_per_bangle')::numeric, 0),
      coalesce((v_mat->>'sample_weight_g')::numeric, (v_mat->>'weight_20_units_g')::numeric, 0),
      coalesce((v_mat->>'price_per_kg')::numeric, (v_mat->>'price')::numeric, 0),
      coalesce((v_mat->>'cost_per_bangle')::numeric, 0),
      coalesce((v_mat->>'sample_units')::numeric, 20),
      coalesce((v_mat->>'sample_weight_g')::numeric, (v_mat->>'weight_20_units_g')::numeric, 0)
    );
  end loop;

  return v_id;
end;
$$;

create or replace function public.record_coloring_purchase(p_lines jsonb, p_note text default '')
returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_id bigint;
  v_line jsonb;
  v_size text;
  v_toda numeric;
  v_seen text[] := array[]::text[];
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'Add at least one size line.';
  end if;

  insert into public.coloring_batches (note)
  values (coalesce(p_note, ''))
  returning id into v_id;

  for v_line in select value from jsonb_array_elements(p_lines)
  loop
    v_size := btrim(coalesce(v_line->>'size', ''));
    v_toda := coalesce((v_line->>'toda')::numeric, 0);
    if v_size = '' then
      raise exception 'Bangle size cannot be empty.';
    end if;
    if lower(v_size) = any (v_seen) then
      raise exception 'Do not enter the same bangle size twice in one purchase.';
    end if;
    if v_toda <= 0 then
      raise exception 'Toda quantity must be greater than zero.';
    end if;
    v_seen := array_append(v_seen, lower(v_size));
    insert into public.coloring_batch_lines (batch_id, size, purchased_toda, purchased_bangles)
    values (v_id, v_size, v_toda, v_toda * 298);
  end loop;

  return v_id;
end;
$$;

create or replace function public.save_coloring_allocations(p_batch_id bigint, p_rows jsonb)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row jsonb;
  v_size text;
  v_color text;
  v_toda numeric;
  v_line_id bigint;
  v_seen text[] := array[]::text[];
  v_missing text;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  if not exists (select 1 from public.coloring_batches where id = p_batch_id) then
    raise exception 'Colouring batch not found.';
  end if;
  if not exists (select 1 from public.coloring_batch_lines where batch_id = p_batch_id) then
    raise exception 'Colouring batch has no size entries.';
  end if;

  create temporary table alloc_input (
    size text not null,
    color text not null,
    toda numeric not null
  ) on commit drop;

  for v_row in select value from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb))
  loop
    v_size := btrim(coalesce(v_row->>'size', ''));
    v_color := btrim(coalesce(v_row->>'color', ''));
    v_toda := coalesce((v_row->>'toda')::numeric, 0);
    if v_size = '' then
      raise exception 'Bangle size cannot be empty.';
    end if;
    if v_color = '' then
      raise exception 'Colour cannot be empty.';
    end if;
    if v_toda <= 0 then
      raise exception 'Colour Toda quantity must be greater than zero.';
    end if;
    if (lower(v_size) || '|' || lower(v_color)) = any (v_seen) then
      raise exception 'Do not enter the same colour twice for size %', v_size;
    end if;
    if not exists (
      select 1 from public.coloring_batch_lines
      where batch_id = p_batch_id and lower(size) = lower(v_size)
    ) then
      raise exception 'Size % is not present in this colouring batch.', v_size;
    end if;
    v_seen := array_append(v_seen, lower(v_size) || '|' || lower(v_color));
    insert into alloc_input (size, color, toda) values (v_size, v_color, v_toda);
  end loop;

  select string_agg(l.size, ', ' order by l.id) into v_missing
  from public.coloring_batch_lines as l
  where l.batch_id = p_batch_id
    and not exists (
      select 1 from alloc_input as a
      where lower(a.size) = lower(l.size)
    );
  if v_missing is not null then
    raise exception 'Enter colour allocation for every purchased size: %', v_missing;
  end if;

  if exists (
    select 1
    from public.coloring_batch_lines as l
    join (
      select lower(size) as size_key, sum(toda) as allocated
      from alloc_input
      group by lower(size)
    ) as a on a.size_key = lower(l.size)
    where l.batch_id = p_batch_id
      and abs(a.allocated - l.purchased_toda) > 0.000000001
  ) then
    raise exception 'Colour Toda for each size must exactly equal the Toda purchased for that size.';
  end if;

  delete from public.coloring_batch_allocations
  where line_id in (
    select id from public.coloring_batch_lines where batch_id = p_batch_id
  );

  insert into public.coloring_batch_allocations (line_id, color, allocated_toda)
  select l.id, a.color, a.toda
  from alloc_input as a
  join public.coloring_batch_lines as l
    on l.batch_id = p_batch_id
   and lower(l.size) = lower(a.size);

  update public.coloring_batches set updated_at = now() where id = p_batch_id;
end;
$$;

create or replace function public.receive_colored_bangles(
  p_line_id bigint,
  p_received_katta numeric,
  p_note text default ''
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_line public.coloring_batch_lines%rowtype;
  v_remaining numeric;
  v_bangles numeric;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  if p_received_katta is null or p_received_katta <= 0 then
    raise exception 'Received Katta must be greater than zero.';
  end if;

  select * into v_line from public.coloring_batch_lines where id = p_line_id;
  if v_line.id is null then
    raise exception 'Colouring record not found.';
  end if;

  v_remaining := (v_line.purchased_bangles / 164) - (v_line.received_bangles / 164);
  if p_received_katta > v_remaining + 0.000000001 then
    raise exception 'Received Katta cannot exceed remaining %.3f Katta.', v_remaining;
  end if;

  v_bangles := p_received_katta * 164;
  update public.coloring_batch_lines
  set received_bangles = received_bangles + v_bangles,
      received_katta = received_katta + p_received_katta
  where id = p_line_id;

  insert into public.inventory_transactions (
    category, item_name, size, unit, quantity, direction, reference_type, reference_id, note
  ) values (
    'colored_bangle', 'Colored Bangles', v_line.size, 'bangle', v_bangles, 1,
    'coloring_receipt', p_line_id, coalesce(p_note, '')
  );

  update public.coloring_batches
  set updated_at = now()
  where id = v_line.batch_id;
end;
$$;

create or replace function public.add_rhinestone_stock(
  p_material_name text,
  p_rhinestone_type text,
  p_color text,
  p_gurus_per_packet numeric,
  p_packets numeric default 0,
  p_loose_gurus numeric default 0,
  p_note text default ''
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_name text;
  v_type text;
  v_color text;
  v_existing text;
  v_qty numeric;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  v_name := btrim(coalesce(p_material_name, ''));
  v_type := btrim(coalesce(p_rhinestone_type, ''));
  v_color := btrim(coalesce(p_color, ''));
  if v_name = '' then
    raise exception 'Rhinestone material name cannot be empty.';
  end if;
  if v_type not in ('LCT', 'Shadow', 'White', 'Colored') then
    raise exception 'Select a rhinestone type: LCT, Shadow, White, or Colored.';
  end if;
  if v_type = 'Colored' and v_color = '' then
    raise exception 'Enter the colour for a Colored rhinestone.';
  end if;
  if v_type <> 'Colored' then
    v_color := '';
  end if;
  if coalesce(p_gurus_per_packet, 0) <= 0 then
    raise exception 'Gurus in one packet must be greater than zero.';
  end if;
  if coalesce(p_packets, 0) < 0 or coalesce(p_loose_gurus, 0) < 0 then
    raise exception 'Packet and Guru quantities cannot be negative.';
  end if;
  v_qty := coalesce(p_packets, 0) * p_gurus_per_packet + coalesce(p_loose_gurus, 0);
  if v_qty <= 0 then
    raise exception 'Enter a positive stock quantity.';
  end if;

  select material_name into v_existing
  from public.inventory_rhinestone_items
  where lower(material_name) = lower(v_name);

  if v_existing is null then
    insert into public.inventory_rhinestone_items (material_name, rhinestone_type, color, gurus_per_packet)
    values (v_name, v_type, v_color, p_gurus_per_packet);
  else
    update public.inventory_rhinestone_items
    set rhinestone_type = v_type,
        color = v_color,
        gurus_per_packet = p_gurus_per_packet,
        updated_at = now()
    where material_name = v_existing;
    v_name := v_existing;
  end if;

  insert into public.inventory_transactions (
    category, item_name, unit, quantity, direction, reference_type, note
  ) values (
    'rhinestone', v_name, 'guru', v_qty, 1, 'manual', coalesce(p_note, '')
  );
end;
$$;

create or replace function public.add_sheet_stock(
  p_material_name text,
  p_sheet_count numeric,
  p_lines_per_sheet numeric,
  p_note text default ''
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_name text;
  v_lines numeric;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  v_name := btrim(coalesce(p_material_name, ''));
  if v_name = '' then
    raise exception 'Sheet material name cannot be empty.';
  end if;
  if coalesce(p_sheet_count, 0) <= 0 or coalesce(p_lines_per_sheet, 0) <= 0 then
    raise exception 'Sheet count and lines per sheet must be greater than zero.';
  end if;
  v_lines := p_sheet_count * p_lines_per_sheet;

  insert into public.inventory_sheet_batches (material_name, sheet_count, lines_per_sheet, total_lines, note)
  values (v_name, p_sheet_count, p_lines_per_sheet, v_lines, coalesce(p_note, ''));

  insert into public.inventory_transactions (
    category, item_name, unit, quantity, direction, reference_type, note
  ) values (
    'sheet', v_name, 'line', v_lines, 1, 'manual', coalesce(p_note, '')
  );
end;
$$;

create or replace function public.add_packing_stock(
  p_item_name text,
  p_quantity numeric,
  p_note text default ''
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  if p_item_name not in ('12-Churi Dibbi', 'Lunchbox') then
    raise exception 'Packing item must be 12-Churi Dibbi or Lunchbox.';
  end if;
  if coalesce(p_quantity, 0) <= 0 then
    raise exception 'Packing quantity must be greater than zero.';
  end if;
  insert into public.inventory_transactions (
    category, item_name, unit, quantity, direction, reference_type, note
  ) values (
    'packing', p_item_name, 'piece', p_quantity, 1, 'manual', coalesce(p_note, '')
  );
end;
$$;

create or replace function public.update_global_price(p_key text, p_value numeric)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_old numeric;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  if p_value is null or p_value < 0 then
    raise exception 'Price cannot be negative.';
  end if;
  select value into v_old
  from public.global_prices
  where key = p_key
  for update;
  if v_old is null then
    raise exception 'Workshop price not found.';
  end if;
  if v_old = p_value then
    return;
  end if;
  update public.global_prices
  set value = p_value, updated_at = now()
  where key = p_key;
  insert into public.global_update_history (global_key, old_value, new_value, affected_count)
  values (p_key, v_old, p_value, 0);
end;
$$;

revoke all on function public.claim_workshop() from public;
revoke all on function public.add_staff(text) from public;
revoke all on function public.save_design(bigint, jsonb) from public;
revoke all on function public.record_coloring_purchase(jsonb, text) from public;
revoke all on function public.save_coloring_allocations(bigint, jsonb) from public;
revoke all on function public.receive_colored_bangles(bigint, numeric, text) from public;
revoke all on function public.add_rhinestone_stock(text, text, text, numeric, numeric, numeric, text) from public;
revoke all on function public.add_sheet_stock(text, numeric, numeric, text) from public;
revoke all on function public.add_packing_stock(text, numeric, text) from public;
revoke all on function public.update_global_price(text, numeric) from public;

grant execute on function public.claim_workshop() to authenticated;
grant execute on function public.add_staff(text) to authenticated;
grant execute on function public.save_design(bigint, jsonb) to authenticated;
grant execute on function public.record_coloring_purchase(jsonb, text) to authenticated;
grant execute on function public.save_coloring_allocations(bigint, jsonb) to authenticated;
grant execute on function public.receive_colored_bangles(bigint, numeric, text) to authenticated;
grant execute on function public.add_rhinestone_stock(text, text, text, numeric, numeric, numeric, text) to authenticated;
grant execute on function public.add_sheet_stock(text, numeric, numeric, text) to authenticated;
grant execute on function public.add_packing_stock(text, numeric, text) to authenticated;
grant execute on function public.update_global_price(text, numeric) to authenticated;
