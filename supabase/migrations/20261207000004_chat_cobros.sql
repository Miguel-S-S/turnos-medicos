-- CardioApp v2 · 4/5 · Consultas por chat (con audio y transcripción) y cobros
-- Consulta simple: sin costo. Consulta compleja: la clasifica el profesional, fija el monto y el paciente paga.
-- El pago solo pasa a "aprobado" por el webhook firmado de Mercado Pago (service_role) o por confirmación manual del profesional.

create table public.conversaciones (
  id uuid primary key default gen_random_uuid(),
  paciente_id uuid not null references public.pacientes (id) on delete restrict,
  profesional_id uuid not null references public.profesionales (id) on delete restrict,
  asunto text not null check (char_length(asunto) between 3 and 200),
  estado public.estado_conversacion not null default 'abierta',
  complejidad public.complejidad not null default 'sin_clasificar',
  monto numeric(12, 2) check (monto is null or monto > 0),
  moneda text not null default 'ARS',
  clasificada_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (complejidad <> 'compleja' or monto is not null)
);
create index conversaciones_prof_idx on public.conversaciones (profesional_id, estado, updated_at desc);
create index conversaciones_paciente_idx on public.conversaciones (paciente_id, created_at desc);

alter table public.consultas
  add constraint consultas_conversacion_fk foreign key (conversacion_id) references public.conversaciones (id) on delete set null;

create table public.mensajes (
  id uuid primary key default gen_random_uuid(),
  conversacion_id uuid not null references public.conversaciones (id) on delete cascade,
  autor_id uuid not null default auth.uid() references public.perfiles (id),
  autor_rol text not null check (autor_rol in ('paciente', 'profesional')),
  tipo public.tipo_mensaje not null default 'texto',
  cuerpo text check (cuerpo is null or char_length(cuerpo) <= 4000),   -- texto, o la transcripción si es audio
  audio_path text,                    -- bucket 'audios': {conversacion_id}/{uuid}.webm
  duracion_seg int check (duracion_seg is null or duracion_seg between 1 and 900),
  adjunto_path text,                  -- bucket 'audios' también sirve para adjuntos: {conversacion_id}/...
  created_at timestamptz not null default now(),
  leido_at timestamptz,
  check (
    (tipo = 'texto' and cuerpo is not null and btrim(cuerpo) <> '')
    or (tipo = 'audio' and audio_path is not null)
    or (tipo = 'adjunto' and adjunto_path is not null)
  ),
  check (audio_path is null or split_part(audio_path, '/', 1) = conversacion_id::text),
  check (adjunto_path is null or split_part(adjunto_path, '/', 1) = conversacion_id::text)
);
create index mensajes_conv_idx on public.mensajes (conversacion_id, created_at);

-- Cobros ------------------------------------------------------------------
create table public.metodos_cobro (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  tipo public.metodo_cobro not null,
  etiqueta text not null,
  datos jsonb not null default '{}'::jsonb,   -- transferencia: {"cbu","alias","titular"}. Nunca credenciales de Mercado Pago.
  activo boolean not null default true,
  created_at timestamptz not null default now(),
  unique (profesional_id, tipo, etiqueta)
);

-- Credenciales de Mercado Pago de cada profesional: sin ninguna política, solo las lee el servidor (service_role).
create table public.mp_credenciales (
  profesional_id uuid primary key references public.profesionales (id) on delete cascade,
  mp_user_id text,
  access_token text not null,
  refresh_token text,
  vence_at timestamptz,
  updated_at timestamptz not null default now()
);

create table public.tarifas (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  concepto text not null,
  monto numeric(12, 2) not null check (monto > 0),
  moneda text not null default 'ARS',
  activa boolean not null default true,
  unique (profesional_id, concepto)
);

create table public.pagos (
  id uuid primary key default gen_random_uuid(),
  conversacion_id uuid references public.conversaciones (id) on delete restrict,
  cita_id uuid references public.citas (id) on delete restrict,
  paciente_id uuid not null references public.pacientes (id) on delete restrict,
  profesional_id uuid not null references public.profesionales (id) on delete restrict,
  metodo public.metodo_cobro not null,
  concepto text not null,
  monto numeric(12, 2) not null check (monto > 0),
  moneda text not null default 'ARS',
  estado public.estado_pago not null default 'pendiente',
  external_reference uuid not null unique default gen_random_uuid(),
  mp_preference_id text unique,
  mp_payment_id text unique,
  comprobante_path text,              -- bucket 'comprobantes': {pago_id}/{uuid}.jpg
  confirmado_por uuid references public.perfiles (id),
  confirmado_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (num_nonnulls(conversacion_id, cita_id) = 1),
  check (comprobante_path is null or split_part(comprobante_path, '/', 1) = id::text)
);
create unique index pagos_conversacion_activo on public.pagos (conversacion_id)
  where conversacion_id is not null and estado in ('pendiente', 'en_revision', 'aprobado');
create index pagos_prof_idx on public.pagos (profesional_id, created_at desc);

-- Eventos del webhook de Mercado Pago (idempotencia). Sin políticas: solo service_role.
create table public.mp_webhook_eventos (
  id bigint generated always as identity primary key,
  x_request_id text not null unique,
  tipo text,
  data_id text,
  payload jsonb not null,
  recibido_at timestamptz not null default now(),
  procesado_at timestamptz
);

-- ───────────── Funciones auxiliares ─────────────
create function public.participa_conversacion(c uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.conversaciones
                 where id = c and (profesional_id = auth.uid() or paciente_id = public.mi_paciente_id()))
$$;

create function public.participa_pago(p uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.pagos
                 where id = p and (profesional_id = auth.uid() or paciente_id = public.mi_paciente_id()))
$$;

-- ───────────── Triggers ─────────────
-- El estado de la conversación avanza con los mensajes.
create function public.mensajes_avanzar() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c public.conversaciones;
begin
  select * into c from public.conversaciones where id = new.conversacion_id for update;
  if new.autor_rol = 'profesional' and c.estado in ('abierta', 'en_revision', 'pagada') then
    update public.conversaciones set estado = 'respondida', updated_at = now() where id = c.id;
  elsif new.autor_rol = 'paciente' and c.estado = 'respondida' then
    update public.conversaciones
       set estado = case when exists (select 1 from public.pagos where conversacion_id = c.id and estado = 'aprobado')
                         then 'pagada'::public.estado_conversacion else 'en_revision'::public.estado_conversacion end,
           updated_at = now()
     where id = c.id;
  else
    update public.conversaciones set updated_at = now() where id = c.id;
  end if;
  return new;
end $$;
create trigger mensajes_avanzar after insert on public.mensajes
  for each row execute function public.mensajes_avanzar();

-- Los mensajes no se editan ni se borran (solo se marca leído).
create function public.mensajes_proteger() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and (to_jsonb(new) - 'leido_at') is distinct from (to_jsonb(old) - 'leido_at') then
    raise exception 'Los mensajes no se pueden modificar' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger mensajes_proteger before update on public.mensajes
  for each row execute function public.mensajes_proteger();

create trigger auditar_pagos after insert or update or delete on public.pagos
  for each row execute function public.auditar();

-- ───────────── Funciones de negocio ─────────────
create function public.clasificar_conversacion(p_id uuid, p_complejidad public.complejidad, p_monto numeric default null)
returns void
language plpgsql security definer set search_path = '' as $$
declare c public.conversaciones;
begin
  select * into c from public.conversaciones where id = p_id and profesional_id = auth.uid() for update;
  if not found then raise exception 'Consulta inexistente' using errcode = '42501'; end if;
  if c.estado not in ('abierta', 'en_revision', 'respondida', 'pago_pendiente') then
    raise exception 'La consulta no se puede reclasificar en estado %', c.estado;
  end if;
  if exists (select 1 from public.pagos where conversacion_id = p_id and estado in ('en_revision', 'aprobado')) then
    raise exception 'La consulta ya tiene un pago en curso o aprobado';
  end if;
  if p_complejidad = 'sin_clasificar' then raise exception 'Elegí simple o compleja'; end if;
  if p_complejidad = 'compleja' and (p_monto is null or p_monto <= 0) then raise exception 'Indicá el monto a cobrar'; end if;
  update public.conversaciones
     set complejidad = p_complejidad,
         monto = case when p_complejidad = 'compleja' then p_monto end,
         estado = case when p_complejidad = 'compleja' then 'pago_pendiente' else 'en_revision' end::public.estado_conversacion,
         clasificada_at = now(), updated_at = now()
   where id = p_id;
  -- si pasa de compleja a simple, se cancela el pago pendiente
  if p_complejidad = 'simple' then
    update public.pagos set estado = 'cancelado', updated_at = now() where conversacion_id = p_id and estado = 'pendiente';
  end if;
end $$;

create function public.cerrar_conversacion(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.conversaciones set estado = 'cerrada', updated_at = now()
   where id = p_id and profesional_id = auth.uid() and estado not in ('cerrada', 'cancelada');
  if not found then raise exception 'Consulta inexistente o ya cerrada' using errcode = '42501'; end if;
end $$;

create function public.cancelar_conversacion(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.conversaciones set estado = 'cancelada', updated_at = now()
   where id = p_id and (paciente_id = public.mi_paciente_id() or profesional_id = auth.uid())
     and estado in ('abierta', 'en_revision', 'pago_pendiente', 'respondida')
     and not exists (select 1 from public.pagos p where p.conversacion_id = conversaciones.id and p.estado in ('en_revision', 'aprobado'));
  if not found then raise exception 'No se puede cancelar esta consulta' using errcode = '42501'; end if;
  update public.pagos set estado = 'cancelado', updated_at = now() where conversacion_id = p_id and estado = 'pendiente';
end $$;

-- El paciente elige cómo pagar. Para Mercado Pago, el servidor crea después la preferencia con este pago.
create function public.iniciar_pago(p_conversacion uuid, p_metodo public.metodo_cobro) returns uuid
language plpgsql security definer set search_path = '' as $$
declare c public.conversaciones; v_id uuid;
begin
  select * into c from public.conversaciones where id = p_conversacion and paciente_id = public.mi_paciente_id();
  if not found then raise exception 'Consulta inexistente' using errcode = '42501'; end if;
  if c.estado <> 'pago_pendiente' then raise exception 'La consulta no está esperando un pago'; end if;
  if not exists (select 1 from public.metodos_cobro where profesional_id = c.profesional_id and tipo = p_metodo and activo) then
    raise exception 'El profesional no acepta ese método de pago';
  end if;
  select id into v_id from public.pagos where conversacion_id = c.id and estado in ('pendiente', 'rechazado') order by created_at desc limit 1;
  if v_id is not null then
    update public.pagos set metodo = p_metodo, estado = 'pendiente', updated_at = now() where id = v_id;
  else
    insert into public.pagos (conversacion_id, paciente_id, profesional_id, metodo, concepto, monto, moneda)
    values (c.id, c.paciente_id, c.profesional_id, p_metodo, 'Consulta a distancia', c.monto, c.moneda)
    returning id into v_id;
  end if;
  return v_id;
end $$;

create function public.adjuntar_comprobante(p_pago uuid, p_path text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.pagos set comprobante_path = p_path, estado = 'en_revision', updated_at = now()
   where id = p_pago and paciente_id = public.mi_paciente_id() and metodo = 'transferencia' and estado in ('pendiente', 'rechazado');
  if not found then raise exception 'No se puede adjuntar el comprobante a este pago' using errcode = '42501'; end if;
end $$;

-- El profesional confirma (o rechaza) transferencias y cobros en efectivo. Mercado Pago solo lo confirma el webhook.
create function public.confirmar_pago_manual(p_pago uuid, p_aprobar boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare p public.pagos;
begin
  select * into p from public.pagos where id = p_pago and profesional_id = auth.uid() for update;
  if not found then raise exception 'Pago inexistente' using errcode = '42501'; end if;
  if p.metodo = 'mercado_pago' then raise exception 'Los pagos de Mercado Pago se confirman automáticamente'; end if;
  if p.estado not in ('pendiente', 'en_revision') then raise exception 'El pago está en estado %', p.estado; end if;
  update public.pagos
     set estado = case when p_aprobar then 'aprobado' else 'rechazado' end::public.estado_pago,
         confirmado_por = auth.uid(), confirmado_at = now(), updated_at = now()
   where id = p_pago;
  if p_aprobar and p.conversacion_id is not null then
    update public.conversaciones set estado = 'pagada', updated_at = now() where id = p.conversacion_id and estado = 'pago_pendiente';
  end if;
end $$;

-- Solo el servidor (webhook de Mercado Pago ya verificado y contrastado con la API de pagos).
create function public.registrar_pago_mp(
  p_external_reference uuid, p_payment_id text, p_status text, p_monto numeric, p_moneda text
) returns void
language plpgsql security definer set search_path = '' as $$
declare p public.pagos;
begin
  select * into p from public.pagos where external_reference = p_external_reference and metodo = 'mercado_pago' for update;
  if not found then raise exception 'Pago inexistente'; end if;
  if p.monto <> p_monto or p.moneda <> p_moneda then raise exception 'El monto o la moneda no coinciden'; end if;
  if p_status = 'approved' then
    update public.pagos set estado = 'aprobado', mp_payment_id = p_payment_id, updated_at = now() where id = p.id and estado <> 'aprobado';
    if p.conversacion_id is not null then
      update public.conversaciones set estado = 'pagada', updated_at = now() where id = p.conversacion_id and estado = 'pago_pendiente';
    end if;
  elsif p_status in ('rejected', 'cancelled') then
    update public.pagos set estado = case when p_status = 'rejected' then 'rechazado' else 'cancelado' end::public.estado_pago,
           mp_payment_id = p_payment_id, updated_at = now() where id = p.id and estado in ('pendiente', 'rechazado');
  elsif p_status in ('refunded', 'charged_back') then
    update public.pagos set estado = 'reembolsado', updated_at = now() where id = p.id;
  end if;
end $$;

revoke all on function public.clasificar_conversacion(uuid, public.complejidad, numeric) from public, anon;
revoke all on function public.cerrar_conversacion(uuid) from public, anon;
revoke all on function public.cancelar_conversacion(uuid) from public, anon;
revoke all on function public.iniciar_pago(uuid, public.metodo_cobro) from public, anon;
revoke all on function public.adjuntar_comprobante(uuid, text) from public, anon;
revoke all on function public.confirmar_pago_manual(uuid, boolean) from public, anon;
revoke all on function public.registrar_pago_mp(uuid, text, text, numeric, text) from public, anon, authenticated;
grant execute on function public.clasificar_conversacion(uuid, public.complejidad, numeric) to authenticated;
grant execute on function public.cerrar_conversacion(uuid) to authenticated;
grant execute on function public.cancelar_conversacion(uuid) to authenticated;
grant execute on function public.iniciar_pago(uuid, public.metodo_cobro) to authenticated;
grant execute on function public.adjuntar_comprobante(uuid, text) to authenticated;
grant execute on function public.confirmar_pago_manual(uuid, boolean) to authenticated;
grant execute on function public.registrar_pago_mp(uuid, text, text, numeric, text) to service_role;

-- ───────────── RLS ─────────────
alter table public.conversaciones enable row level security;
alter table public.mensajes enable row level security;
alter table public.metodos_cobro enable row level security;
alter table public.mp_credenciales enable row level security;
alter table public.tarifas enable row level security;
alter table public.pagos enable row level security;
alter table public.mp_webhook_eventos enable row level security;

-- Las conversaciones son clínicas: las ven solo el profesional y el paciente (el administrador no).
create policy conversaciones_select on public.conversaciones for select to authenticated
  using (profesional_id = auth.uid() or paciente_id = public.mi_paciente_id());
create policy conversaciones_insert on public.conversaciones for insert to authenticated
  with check (
    paciente_id = public.mi_paciente_id()
    and estado = 'abierta' and complejidad = 'sin_clasificar' and monto is null
    and exists (select 1 from public.pacientes_profesionales pp
                where pp.paciente_id = conversaciones.paciente_id and pp.profesional_id = conversaciones.profesional_id and pp.activo)
  );
-- Sin UPDATE directo: clasificar_/cerrar_/cancelar_conversacion().

create policy mensajes_select on public.mensajes for select to authenticated
  using (public.participa_conversacion(conversacion_id));
create policy mensajes_insert on public.mensajes for insert to authenticated
  with check (
    autor_id = auth.uid()
    and exists (select 1 from public.conversaciones c
                where c.id = mensajes.conversacion_id
                  and c.estado in ('abierta', 'en_revision', 'pagada', 'respondida')
                  and ((mensajes.autor_rol = 'profesional' and c.profesional_id = auth.uid())
                    or (mensajes.autor_rol = 'paciente' and c.paciente_id = public.mi_paciente_id())))
  );
create policy mensajes_update on public.mensajes for update to authenticated
  using (public.participa_conversacion(conversacion_id) and autor_id <> auth.uid())
  with check (public.participa_conversacion(conversacion_id));

create policy metodos_owner on public.metodos_cobro for all to authenticated
  using (profesional_id = auth.uid()) with check (profesional_id = auth.uid() and public.es_profesional());
create policy metodos_paciente on public.metodos_cobro for select to authenticated
  using (activo and exists (select 1 from public.pacientes_profesionales pp
                 where pp.profesional_id = metodos_cobro.profesional_id and pp.activo and pp.paciente_id = public.mi_paciente_id()));

create policy tarifas_owner on public.tarifas for all to authenticated
  using (profesional_id = auth.uid()) with check (profesional_id = auth.uid() and public.es_profesional());
create policy tarifas_paciente on public.tarifas for select to authenticated
  using (activa and exists (select 1 from public.pacientes_profesionales pp
                 where pp.profesional_id = tarifas.profesional_id and pp.activo and pp.paciente_id = public.mi_paciente_id()));

-- Pagos: las partes los ven; el administrador ve el reporte global. Se escriben solo con funciones o desde el servidor.
create policy pagos_select on public.pagos for select to authenticated
  using (profesional_id = auth.uid() or paciente_id = public.mi_paciente_id() or public.es_admin());

-- Tiempo real para el chat (respeta RLS)
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.mensajes, public.conversaciones;
  end if;
end $$;
