-- CardioApp v2 · 2/5 · Historia clínica, formularios configurables, estudios
-- La historia clínica no se borra: las indicaciones se anulan con motivo y los registros solo se agregan.

create table public.consultas (
  id uuid primary key default gen_random_uuid(),
  paciente_id uuid not null references public.pacientes (id) on delete restrict,
  profesional_id uuid not null references public.profesionales (id) on delete restrict,
  tipo text not null default 'presencial' check (tipo in ('presencial', 'videollamada', 'chat')),
  cita_id uuid,                       -- se enlaza en la migración de citas
  conversacion_id uuid,               -- se enlaza en la migración de chat
  motivo text,
  examen_fisico text,
  evolucion text,
  plan text,
  fecha timestamptz not null default now(),
  created_by uuid not null default auth.uid() references public.perfiles (id),
  created_at timestamptz not null default now()
);
create index consultas_paciente_idx on public.consultas (paciente_id, fecha desc);
create index consultas_prof_idx on public.consultas (profesional_id, fecha desc);

-- Parámetros que define el profesional (nombre, descripción, tipo, unidad, rango normal)
create table public.parametros (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  nombre text not null check (btrim(nombre) <> ''),
  descripcion text,
  tipo public.tipo_parametro not null,
  unidad text,
  min_normal numeric,
  max_normal numeric,
  opciones jsonb,                     -- para tipo 'opcion': ["a","b"]
  activo boolean not null default true,
  created_at timestamptz not null default now(),
  check (min_normal is null or max_normal is null or min_normal <= max_normal),
  check (tipo <> 'opcion' or jsonb_typeof(opciones) = 'array')
);
create index parametros_prof_idx on public.parametros (profesional_id) where activo;

create table public.formularios (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  nombre text not null,
  uso public.uso_formulario not null,
  activo boolean not null default true,
  created_at timestamptz not null default now()
);

-- Cada edición publica una versión nueva; las respuestas viejas conservan lo que se preguntó entonces.
create table public.formulario_versiones (
  id uuid primary key default gen_random_uuid(),
  formulario_id uuid not null references public.formularios (id) on delete cascade,
  version int not null,
  publicada_at timestamptz not null default now(),
  unique (formulario_id, version)
);

create table public.formulario_items (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references public.formulario_versiones (id) on delete cascade,
  parametro_id uuid not null references public.parametros (id) on delete restrict,
  orden int not null default 0,
  obligatorio boolean not null default false,
  -- copia de lo que se preguntaba al publicar
  etiqueta text not null,
  tipo public.tipo_parametro not null,
  unidad text,
  min_normal numeric,
  max_normal numeric,
  opciones jsonb,
  unique (version_id, parametro_id)
);

-- Respuestas y mediciones: una fila por valor. Alimenta los gráficos del panel.
create table public.registros (
  id uuid primary key default gen_random_uuid(),
  paciente_id uuid not null references public.pacientes (id) on delete restrict,
  parametro_id uuid references public.parametros (id) on delete set null,
  consulta_id uuid references public.consultas (id) on delete restrict,
  origen text not null default 'consulta' check (origen in ('consulta', 'registro_diario')),
  etiqueta text not null default '',
  tipo public.tipo_parametro,
  unidad text,
  valor_bool boolean,
  valor_numerico numeric,
  valor_texto text,
  valor_fecha date,
  fuera_de_rango boolean not null default false,
  registrado_por uuid not null default auth.uid() references public.perfiles (id),
  fecha timestamptz not null default now(),
  check (num_nonnulls(valor_bool, valor_numerico, valor_texto, valor_fecha) = 1)
);
create index registros_paciente_param_idx on public.registros (paciente_id, parametro_id, fecha desc);
create index registros_consulta_idx on public.registros (consulta_id);

create table public.alertas (
  id uuid primary key default gen_random_uuid(),
  paciente_id uuid not null references public.pacientes (id) on delete cascade,
  registro_id uuid references public.registros (id) on delete cascade,
  mensaje text not null,
  leida_at timestamptz,
  created_at timestamptz not null default now()
);
create index alertas_paciente_idx on public.alertas (paciente_id, created_at desc) where leida_at is null;

create table public.indicaciones (
  id uuid primary key default gen_random_uuid(),
  consulta_id uuid not null references public.consultas (id) on delete restrict,
  paciente_id uuid not null references public.pacientes (id) on delete restrict,
  profesional_id uuid not null references public.profesionales (id),
  descripcion text not null check (btrim(descripcion) <> ''),
  anulada_at timestamptz,
  anulada_motivo text,
  anulada_por uuid references public.perfiles (id),
  created_at timestamptz not null default now()
);
create index indicaciones_consulta_idx on public.indicaciones (consulta_id);

create table public.estudios (
  id uuid primary key default gen_random_uuid(),
  paciente_id uuid not null references public.pacientes (id) on delete restrict,
  consulta_id uuid references public.consultas (id) on delete set null,
  tipo public.tipo_estudio not null default 'otro',
  nombre text not null,
  fecha_estudio date,
  comentario text,
  path text not null unique,           -- bucket 'estudios': {paciente_id}/{uuid}-{nombre}
  mime text,
  tamano bigint check (tamano is null or tamano <= 26214400),
  subido_por uuid not null default auth.uid() references public.perfiles (id),
  created_at timestamptz not null default now(),
  check (split_part(path, '/', 1) = paciente_id::text)
);
create index estudios_paciente_idx on public.estudios (paciente_id, created_at desc);

-- Paneles de gráficos editables por el profesional (estilo Grafana)
create table public.paneles (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  paciente_id uuid references public.pacientes (id) on delete cascade,   -- null = panel general
  nombre text not null,
  created_at timestamptz not null default now()
);
create table public.panel_widgets (
  id uuid primary key default gen_random_uuid(),
  panel_id uuid not null references public.paneles (id) on delete cascade,
  tipo text not null check (tipo in ('linea', 'barras', 'medidor', 'valor', 'tabla', 'mapa_calor', 'anillo')),
  config jsonb not null default '{}'::jsonb,   -- parámetro, rango de tiempo, umbrales
  posicion jsonb not null default '{}'::jsonb  -- x, y, ancho, alto
);

-- ───────────── Triggers ─────────────
-- Copia etiqueta, tipo y unidad del parámetro y marca los valores fuera del rango normal.
create function public.registros_preparar() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.parametros;
begin
  new.fuera_de_rango := false;  -- lo calcula el sistema, nunca el cliente
  if new.parametro_id is not null then
    select * into p from public.parametros where id = new.parametro_id;
    if found then
      if new.etiqueta = '' then new.etiqueta := p.nombre; end if;
      new.tipo := coalesce(new.tipo, p.tipo);
      new.unidad := coalesce(new.unidad, p.unidad);
      if new.valor_numerico is not null then
        new.fuera_de_rango := (p.min_normal is not null and new.valor_numerico < p.min_normal)
                           or (p.max_normal is not null and new.valor_numerico > p.max_normal);
      end if;
    end if;
  end if;
  return new;
end $$;
create trigger registros_preparar before insert on public.registros
  for each row execute function public.registros_preparar();

create function public.registros_alertar() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.fuera_de_rango then
    insert into public.alertas (paciente_id, registro_id, mensaje)
    values (new.paciente_id, new.id, new.etiqueta || ' fuera de rango: ' || new.valor_numerico || coalesce(' ' || new.unidad, ''));
  end if;
  return new;
end $$;
create trigger registros_alertar after insert on public.registros
  for each row execute function public.registros_alertar();

-- Los formularios publicados no se modifican.
create function public.inmutable() returns trigger
language plpgsql as $$
begin
  raise exception 'Registro inmutable: publicá una versión nueva' using errcode = '42501';
end $$;
create trigger formulario_items_inmutable before update or delete on public.formulario_items
  for each row execute function public.inmutable();
create trigger registros_inmutable before update or delete on public.registros
  for each row execute function public.inmutable();

-- ───────────── Funciones de negocio ─────────────
-- Alta de paciente + vínculo + consulta inicial + respuestas, todo en una transacción.
-- p_respuestas: [{"parametro_id": "...", "valor_bool": true} | {"valor_numerico": 120} | {"valor_texto": "..."}]
create function public.alta_paciente(
  p_nombre text, p_apellido text, p_dni text, p_fecha_nacimiento date,
  p_email text default null, p_telefono text default null,
  p_motivo text default null, p_respuestas jsonb default '[]'::jsonb
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_pac uuid; v_cons uuid; r jsonb;
begin
  if not public.es_profesional() then raise exception 'Solo profesionales' using errcode = '42501'; end if;
  if exists (select 1 from public.pacientes where dni = p_dni) then
    raise exception 'Ya existe un paciente con ese DNI' using errcode = '23505';
  end if;
  insert into public.pacientes (nombre, apellido, dni, fecha_nacimiento, email, telefono, created_by)
  values (btrim(p_nombre), btrim(p_apellido), p_dni, p_fecha_nacimiento, nullif(btrim(p_email), ''), p_telefono, auth.uid())
  returning id into v_pac;
  insert into public.pacientes_profesionales (paciente_id, profesional_id) values (v_pac, auth.uid());
  insert into public.consultas (paciente_id, profesional_id, tipo, motivo)
  values (v_pac, auth.uid(), 'presencial', p_motivo) returning id into v_cons;
  for r in select * from jsonb_array_elements(coalesce(p_respuestas, '[]'::jsonb)) loop
    insert into public.registros (paciente_id, consulta_id, parametro_id, origen, valor_bool, valor_numerico, valor_texto, valor_fecha)
    values (v_pac, v_cons, (r ->> 'parametro_id')::uuid, 'consulta',
            (r ->> 'valor_bool')::boolean, (r ->> 'valor_numerico')::numeric, r ->> 'valor_texto', (r ->> 'valor_fecha')::date);
  end loop;
  return v_pac;
end $$;

-- Publica una versión nueva de un formulario con los parámetros indicados (en orden).
create function public.publicar_formulario(p_formulario uuid, p_items jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_ver uuid; v_n int; it jsonb; i int := 0; par public.parametros;
begin
  if not exists (select 1 from public.formularios where id = p_formulario and profesional_id = auth.uid()) then
    raise exception 'Formulario inexistente' using errcode = '42501';
  end if;
  select coalesce(max(version), 0) + 1 into v_n from public.formulario_versiones where formulario_id = p_formulario;
  insert into public.formulario_versiones (formulario_id, version) values (p_formulario, v_n) returning id into v_ver;
  for it in select * from jsonb_array_elements(p_items) loop
    select * into par from public.parametros where id = (it ->> 'parametro_id')::uuid and profesional_id = auth.uid();
    if not found then raise exception 'Parámetro inexistente'; end if;
    i := i + 1;
    insert into public.formulario_items (version_id, parametro_id, orden, obligatorio, etiqueta, tipo, unidad, min_normal, max_normal, opciones)
    values (v_ver, par.id, i, coalesce((it ->> 'obligatorio')::boolean, false), par.nombre, par.tipo, par.unidad, par.min_normal, par.max_normal, par.opciones);
  end loop;
  return v_ver;
end $$;

create function public.anular_indicacion(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if btrim(coalesce(p_motivo, '')) = '' then raise exception 'Indicá el motivo de la anulación'; end if;
  update public.indicaciones set anulada_at = now(), anulada_motivo = p_motivo, anulada_por = auth.uid()
   where id = p_id and profesional_id = auth.uid() and anulada_at is null;
  if not found then raise exception 'Indicación inexistente o ya anulada' using errcode = '42501'; end if;
end $$;

revoke all on function public.alta_paciente(text, text, text, date, text, text, text, jsonb) from public, anon;
revoke all on function public.publicar_formulario(uuid, jsonb) from public, anon;
revoke all on function public.anular_indicacion(uuid, text) from public, anon;
grant execute on function public.alta_paciente(text, text, text, date, text, text, text, jsonb) to authenticated;
grant execute on function public.publicar_formulario(uuid, jsonb) to authenticated;
grant execute on function public.anular_indicacion(uuid, text) to authenticated;

-- ───────────── Auditoría de escrituras clínicas ─────────────
create function public.auditar() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v jsonb := to_jsonb(coalesce(new, old));
begin
  insert into public.auditoria (usuario_id, accion, tabla, registro_id, paciente_id)
  values (auth.uid(), tg_op, tg_table_name, v ->> 'id',
          coalesce(public.uuid_o_null(v ->> 'paciente_id'), case when tg_table_name = 'pacientes' then public.uuid_o_null(v ->> 'id') end));
  return coalesce(new, old);
end $$;
create trigger auditar_pacientes after insert or update or delete on public.pacientes for each row execute function public.auditar();
create trigger auditar_consultas after insert or update or delete on public.consultas for each row execute function public.auditar();
create trigger auditar_indicaciones after insert or update or delete on public.indicaciones for each row execute function public.auditar();
create trigger auditar_estudios after insert or update or delete on public.estudios for each row execute function public.auditar();

-- ───────────── RLS ─────────────
alter table public.consultas enable row level security;
alter table public.parametros enable row level security;
alter table public.formularios enable row level security;
alter table public.formulario_versiones enable row level security;
alter table public.formulario_items enable row level security;
alter table public.registros enable row level security;
alter table public.alertas enable row level security;
alter table public.indicaciones enable row level security;
alter table public.estudios enable row level security;
alter table public.paneles enable row level security;
alter table public.panel_widgets enable row level security;

create policy consultas_select on public.consultas for select to authenticated
  using (public.puede_ver_paciente(paciente_id));
create policy consultas_insert on public.consultas for insert to authenticated
  with check (profesional_id = auth.uid() and public.es_mi_paciente(paciente_id));
create policy consultas_update on public.consultas for update to authenticated
  using (profesional_id = auth.uid() and public.es_mi_paciente(paciente_id))
  with check (profesional_id = auth.uid() and public.es_mi_paciente(paciente_id));

-- Parámetros y formularios: del profesional; los pacientes vinculados pueden leer los que les tocan.
create policy parametros_owner on public.parametros for all to authenticated
  using (profesional_id = auth.uid()) with check (profesional_id = auth.uid() and public.es_profesional());
create policy parametros_paciente on public.parametros for select to authenticated
  using (exists (select 1 from public.pacientes_profesionales pp
                 where pp.profesional_id = parametros.profesional_id and pp.activo and pp.paciente_id = public.mi_paciente_id()));

create policy formularios_owner on public.formularios for all to authenticated
  using (profesional_id = auth.uid()) with check (profesional_id = auth.uid() and public.es_profesional());
create policy formularios_paciente on public.formularios for select to authenticated
  using (activo and exists (select 1 from public.pacientes_profesionales pp
                 where pp.profesional_id = formularios.profesional_id and pp.activo and pp.paciente_id = public.mi_paciente_id()));

create policy form_versiones_select on public.formulario_versiones for select to authenticated
  using (exists (select 1 from public.formularios f where f.id = formulario_id));
create policy form_items_select on public.formulario_items for select to authenticated
  using (exists (select 1 from public.formulario_versiones v where v.id = version_id));
-- Las versiones se crean con publicar_formulario().

create policy registros_select on public.registros for select to authenticated
  using (public.puede_ver_paciente(paciente_id));
create policy registros_insert_prof on public.registros for insert to authenticated
  with check (registrado_por = auth.uid() and public.es_mi_paciente(paciente_id));
create policy registros_insert_paciente on public.registros for insert to authenticated
  with check (registrado_por = auth.uid() and paciente_id = public.mi_paciente_id() and origen = 'registro_diario' and consulta_id is null);

create policy alertas_select on public.alertas for select to authenticated
  using (public.es_mi_paciente(paciente_id));
create policy alertas_update on public.alertas for update to authenticated
  using (public.es_mi_paciente(paciente_id)) with check (public.es_mi_paciente(paciente_id));

create policy indicaciones_select on public.indicaciones for select to authenticated
  using (public.puede_ver_paciente(paciente_id));
create policy indicaciones_insert on public.indicaciones for insert to authenticated
  with check (profesional_id = auth.uid() and public.es_mi_paciente(paciente_id)
              and exists (select 1 from public.consultas c where c.id = consulta_id and c.paciente_id = indicaciones.paciente_id));
-- Sin UPDATE ni DELETE directos: se anulan con anular_indicacion().

create policy estudios_select on public.estudios for select to authenticated
  using (public.puede_ver_paciente(paciente_id));
create policy estudios_insert_prof on public.estudios for insert to authenticated
  with check (subido_por = auth.uid() and public.es_mi_paciente(paciente_id));
create policy estudios_insert_paciente on public.estudios for insert to authenticated
  with check (subido_por = auth.uid() and paciente_id = public.mi_paciente_id());
create policy estudios_update on public.estudios for update to authenticated
  using (public.es_mi_paciente(paciente_id)) with check (public.es_mi_paciente(paciente_id));

create policy paneles_owner on public.paneles for all to authenticated
  using (profesional_id = auth.uid()) with check (profesional_id = auth.uid() and public.es_profesional()
    and (paciente_id is null or public.es_mi_paciente(paciente_id)));
create policy panel_widgets_owner on public.panel_widgets for all to authenticated
  using (exists (select 1 from public.paneles p where p.id = panel_id and p.profesional_id = auth.uid()))
  with check (exists (select 1 from public.paneles p where p.id = panel_id and p.profesional_id = auth.uid()));
