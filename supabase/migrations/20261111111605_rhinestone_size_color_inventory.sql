-- Each material size may have multiple rhinestone types/colors. Keep variant
-- identity on the material record and on every stock movement.
alter table public.inventory_transactions
  add column rhinestone_type text,
  add column color text;

alter table public.inventory_rhinestone_items
  drop constraint inventory_rhinestone_items_pkey;

drop index public.inventory_rhinestone_items_name_lower_idx;

alter table public.inventory_rhinestone_items
  add constraint inventory_rhinestone_items_pkey
  primary key (material_name, rhinestone_type, color);

create unique index inventory_rhinestone_items_variant_lower_idx
  on public.inventory_rhinestone_items (
    lower(btrim(material_name)), lower(btrim(rhinestone_type)), lower(btrim(color))
  );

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
  v_existing public.inventory_rhinestone_items%rowtype;
  v_qty numeric;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  v_name := btrim(coalesce(p_material_name, ''));
  v_type := btrim(coalesce(p_rhinestone_type, ''));
  v_color := btrim(coalesce(p_color, ''));
  if v_name = '' then
    raise exception 'Rhinestone material size cannot be empty.';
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

  select * into v_existing
  from public.inventory_rhinestone_items
  where lower(btrim(material_name)) = lower(v_name)
    and lower(btrim(rhinestone_type)) = lower(v_type)
    and lower(btrim(color)) = lower(v_color)
  limit 1;

  if v_existing.material_name is null then
    insert into public.inventory_rhinestone_items (
      material_name, rhinestone_type, color, gurus_per_packet
    ) values (v_name, v_type, v_color, p_gurus_per_packet);
  else
    v_name := v_existing.material_name;
    v_type := v_existing.rhinestone_type;
    v_color := v_existing.color;
    update public.inventory_rhinestone_items
    set gurus_per_packet = p_gurus_per_packet,
        updated_at = now()
    where material_name = v_existing.material_name
      and rhinestone_type = v_existing.rhinestone_type
      and color = v_existing.color;
  end if;

  insert into public.inventory_transactions (
    category, item_name, unit, quantity, direction, reference_type, note,
    rhinestone_type, color
  ) values (
    'rhinestone', v_name, 'guru', v_qty, 1, 'manual', coalesce(p_note, ''),
    v_type, v_color
  );
end;
$$;
