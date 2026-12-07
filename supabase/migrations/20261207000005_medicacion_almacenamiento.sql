-- CardioApp v2 · 5/5 · Medicación, alimentación, notificaciones y almacenamiento privado
-- Registro de indicaciones y tomas. NO es receta electrónica (Ley 27.553).

create table public.medicaciones (
  id uuid primary key default gen_random_uuid(),
  paciente_id uuid not null references public.pacientes (id) on delete restrict,
  profesional_id uuid not null references public.profesionales (id),
  droga text not null check (btrim(droga) <> ''),
  dosis text,
  indicaciones text,
  horarios time[] not null check (cardinality(horarios) between 1 and 12),
  fecha_inicio date not null default current_date,
  fecha_fin date,
  activa boolean not null default true,
  created_at timestamptz not null default now(),
  check (fecha_fin is null or fecha_fin >= fecha_inicio)
);
create index medicaciones_paciente_idx on public.medicaciones (paciente_id) where activa;

create table public.tomas (
  id uuid primary key default gen_random_uuid(),
  medicacion_id uuid not null references public.medicaciones (id) on delete cascade,
  paciente_id uuid not null references public.pacientes (id) on delete cascade,
  programada_at timestamptz not null,
  estado public.estado_toma not null default 'pendiente',
  registrada_at timestamptz,
  unique (medicacion_id, programada_at)
);
create index tomas_paciente_idx on public.tomas (paciente_id, programada_at desc);
create index tomas_pendientes_idx on public.tomas (programada_at) where estado = 'pendiente';

create table public.categorias_alimentacion (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  nombre text not null,
  orden int not null default 0,
  activa boolean not null default true,
  unique (profesional_id, nombre)
);

create table public.registros_alimentacion (
  id uuid primary key default gen_random_uuid(),
  paciente_id uuid not null references public.pacientes (id) on delete restrict,
  categoria_id uuid references public.categorias_alimentacion (id) on delete set null,
  descripcion text not null check (btrim(descripcion) <> '' and char_length(descripcion) <= 2000),
  foto_path text,
  fecha timestamptz not null default now(),
  registrado_por uuid not null default auth.uid() references public.perfiles (id)
);
create index registros_alimentacion_idx on public.registros_alimentacion (paciente_id, fecha desc);

create table public.push_suscripciones (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.perfiles (id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  created_at timestamptz not null default now()
);

-- Genera las tomas de los próximos días. Se programa una vez por día (pg_cron o Vercel Cron con service_role).
create function public.generar_tomas(p_dias int default 2) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  insert into public.tomas (medicacion_id, paciente_id, programada_at)
  select m.id, m.paciente_id, ((d::date + h) at time zone 'America/Argentina/Buenos_Aires')
  from public.medicaciones m
  cross join lateral generate_series(
      greatest(m.fecha_inicio, (now() at time zone 'America/Argentina/Buenos_Aires')::date)::timestamp,
      least(coalesce(m.fecha_fin, 'infinity'::date), (now() at time zone 'America/Argentina/Buenos_Aires')::date + (p_dias - 1))::timestamp,
      interval '1 day') as d
  cross join lateral unnest(m.horarios) as h
  where m.activa
  on conflict (medicacion_id, programada_at) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.generar_tomas(int) from public, anon, authenticated;
grant execute on function public.generar_tomas(int) to service_role;

-- Al indicar una medicación se generan sus tomas inmediatas.
create function public.medicaciones_generar() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform public.generar_tomas(2);
  return null;
end $$;
create trigger medicaciones_generar after insert or update on public.medicaciones
  for each statement execute function public.medicaciones_generar();

-- El paciente solo puede marcar la toma como tomada u omitida.
create function public.tomas_restringir() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and (to_jsonb(new) - 'estado' - 'registrada_at') is distinct from (to_jsonb(old) - 'estado' - 'registrada_at') then
    raise exception 'Solo podés marcar la toma como tomada u omitida' using errcode = '42501';
  end if;
  if new.estado is distinct from old.estado and new.estado <> 'pendiente' then new.registrada_at := now(); end if;
  return new;
end $$;
create trigger tomas_restringir before update on public.tomas
  for each row execute function public.tomas_restringir();
create trigger auditar_medicaciones after insert or update or delete on public.medicaciones
  for each row execute function public.auditar();

-- ───────────── RLS ─────────────
alter table public.medicaciones enable row level security;
alter table public.tomas enable row level security;
alter table public.categorias_alimentacion enable row level security;
alter table public.registros_alimentacion enable row level security;
alter table public.push_suscripciones enable row level security;

create policy medicaciones_select on public.medicaciones for select to authenticated
  using (public.puede_ver_paciente(paciente_id));
create policy medicaciones_insert on public.medicaciones for insert to authenticated
  with check (profesional_id = auth.uid() and public.es_mi_paciente(paciente_id));
create policy medicaciones_update on public.medicaciones for update to authenticated
  using (profesional_id = auth.uid() and public.es_mi_paciente(paciente_id))
  with check (profesional_id = auth.uid() and public.es_mi_paciente(paciente_id));

create policy tomas_select on public.tomas for select to authenticated
  using (public.puede_ver_paciente(paciente_id));
create policy tomas_update on public.tomas for update to authenticated
  using (paciente_id = public.mi_paciente_id()) with check (paciente_id = public.mi_paciente_id());

create policy cat_alim_owner on public.categorias_alimentacion for all to authenticated
  using (profesional_id = auth.uid()) with check (profesional_id = auth.uid() and public.es_profesional());
create policy cat_alim_paciente on public.categorias_alimentacion for select to authenticated
  using (activa and exists (select 1 from public.pacientes_profesionales pp
                 where pp.profesional_id = categorias_alimentacion.profesional_id and pp.activo and pp.paciente_id = public.mi_paciente_id()));

create policy reg_alim_select on public.registros_alimentacion for select to authenticated
  using (public.puede_ver_paciente(paciente_id));
create policy reg_alim_insert on public.registros_alimentacion for insert to authenticated
  with check (registrado_por = auth.uid() and (paciente_id = public.mi_paciente_id() or public.es_mi_paciente(paciente_id)));

create policy push_owner on public.push_suscripciones for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ───────────── Almacenamiento (Supabase Storage) ─────────────
-- Buckets privados: se leen con URLs firmadas que vencen. 'publico' guarda foto, logo y portada.
insert into storage.buckets (id, name, public, file_size_limit) values
  ('estudios', 'estudios', false, 26214400),
  ('audios', 'audios', false, 10485760),
  ('comprobantes', 'comprobantes', false, 5242880),
  ('alimentacion', 'alimentacion', false, 5242880),
  ('publico', 'publico', true, 5242880)
on conflict (id) do nothing;

-- estudios: {paciente_id}/{archivo}
create policy estudios_obj_select on storage.objects for select to authenticated
  using (bucket_id = 'estudios' and public.puede_ver_paciente(public.uuid_o_null((storage.foldername(name))[1])));
create policy estudios_obj_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'estudios' and public.puede_ver_paciente(public.uuid_o_null((storage.foldername(name))[1])));

-- audios y adjuntos del chat: {conversacion_id}/{archivo}
create policy audios_obj_select on storage.objects for select to authenticated
  using (bucket_id = 'audios' and public.participa_conversacion(public.uuid_o_null((storage.foldername(name))[1])));
create policy audios_obj_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'audios' and public.participa_conversacion(public.uuid_o_null((storage.foldername(name))[1])));

-- comprobantes de transferencia: {pago_id}/{archivo}
create policy comprobantes_obj_select on storage.objects for select to authenticated
  using (bucket_id = 'comprobantes' and public.participa_pago(public.uuid_o_null((storage.foldername(name))[1])));
create policy comprobantes_obj_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'comprobantes' and exists (
    select 1 from public.pagos p where p.id = public.uuid_o_null((storage.foldername(name))[1]) and p.paciente_id = public.mi_paciente_id()));

-- fotos de comidas: {paciente_id}/{archivo}
create policy alimentacion_obj_select on storage.objects for select to authenticated
  using (bucket_id = 'alimentacion' and public.puede_ver_paciente(public.uuid_o_null((storage.foldername(name))[1])));
create policy alimentacion_obj_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'alimentacion' and public.puede_ver_paciente(public.uuid_o_null((storage.foldername(name))[1])));

-- público: {profesional_id}/{archivo} (foto, firma, logo). Lectura abierta, escritura del dueño o administrador.
create policy publico_obj_write on storage.objects for insert to authenticated
  with check (bucket_id = 'publico' and ((storage.foldername(name))[1] = auth.uid()::text or public.es_admin()));
create policy publico_obj_update on storage.objects for update to authenticated
  using (bucket_id = 'publico' and ((storage.foldername(name))[1] = auth.uid()::text or public.es_admin()));
