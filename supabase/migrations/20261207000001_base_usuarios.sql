-- CardioApp v2 · 1/5 · Usuarios, roles, profesionales y pacientes
-- RLS activado en todas las tablas desde esta primera migración.
-- Convención: el rol vive en public.perfiles (nunca en metadatos editables por el usuario).

create extension if not exists pgcrypto with schema extensions;
create extension if not exists btree_gist with schema extensions;
create extension if not exists pg_trgm with schema extensions;

-- ───────────── Tipos ─────────────
create type public.rol_usuario as enum ('admin', 'profesional', 'paciente');
create type public.estado_cita as enum ('solicitada', 'confirmada', 'reprogramada', 'realizada', 'cancelada', 'ausente');
create type public.modalidad as enum ('presencial', 'videollamada');
create type public.tipo_parametro as enum ('si_no', 'numero', 'texto', 'opcion', 'escala', 'fecha');
create type public.uso_formulario as enum ('motivo_inicial', 'seguimiento', 'registro_diario');
create type public.tipo_estudio as enum ('ecg', 'ecocardiograma', 'holter', 'ergometria', 'presurometria', 'laboratorio', 'imagen', 'otro');
create type public.estado_conversacion as enum ('abierta', 'en_revision', 'pago_pendiente', 'pagada', 'respondida', 'cerrada', 'cancelada');
create type public.complejidad as enum ('sin_clasificar', 'simple', 'compleja');
create type public.tipo_mensaje as enum ('texto', 'audio', 'adjunto');
create type public.metodo_cobro as enum ('mercado_pago', 'transferencia', 'efectivo', 'otro');
create type public.estado_pago as enum ('pendiente', 'en_revision', 'aprobado', 'rechazado', 'cancelado', 'reembolsado');
create type public.estado_toma as enum ('pendiente', 'tomada', 'omitida');

-- ───────────── Tablas ─────────────
create table public.perfiles (
  id uuid primary key references auth.users (id) on delete cascade,
  rol public.rol_usuario not null default 'paciente',
  nombre text not null default '',
  apellido text not null default '',
  telefono text,
  activo boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.profesionales (
  id uuid primary key references public.perfiles (id) on delete cascade,
  nombre text not null,
  apellido text not null,
  titulo text not null default 'Médico/a',
  matricula text unique,
  bio text,
  clinica text,
  ciudad text,
  direccion text,
  telefono text,
  whatsapp text,
  foto_path text,
  firma_path text,
  activo boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.especialidades (
  id uuid primary key default gen_random_uuid(),
  nombre text not null unique,
  activa boolean not null default true
);

create table public.profesional_especialidades (
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  especialidad_id uuid not null references public.especialidades (id) on delete restrict,
  primary key (profesional_id, especialidad_id)
);

-- Estudios y servicios que ofrece (electrocardiograma, holter, etc.)
create table public.profesional_servicios (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  nombre text not null,
  descripcion text,
  orden int not null default 0,
  activo boolean not null default true
);

-- Trayectoria y formación que se muestran en el perfil público
create table public.profesional_antecedentes (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  tipo text not null check (tipo in ('trayectoria', 'formacion')),
  titulo text not null,
  detalle text,
  orden int not null default 0
);

create table public.pacientes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique references public.perfiles (id) on delete set null,
  nombre text not null check (btrim(nombre) <> ''),
  apellido text not null check (btrim(apellido) <> ''),
  dni text not null unique check (dni ~ '^[0-9]{6,9}$'),
  fecha_nacimiento date check (fecha_nacimiento is null or fecha_nacimiento <= current_date),
  email text,
  telefono text,
  created_by uuid references public.perfiles (id),
  created_at timestamptz not null default now()
);
create index pacientes_apellido_trgm on public.pacientes using gin (apellido extensions.gin_trgm_ops);
create index pacientes_email_idx on public.pacientes (lower(email));

-- Qué profesional atiende a qué paciente. El profesional solo ve a pacientes vinculados.
create table public.pacientes_profesionales (
  paciente_id uuid not null references public.pacientes (id) on delete cascade,
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  activo boolean not null default true,
  desde timestamptz not null default now(),
  consentimiento_at timestamptz,
  primary key (paciente_id, profesional_id)
);
create index pacientes_profesionales_prof_idx on public.pacientes_profesionales (profesional_id) where activo;

create table public.configuracion_sistema (
  id boolean primary key default true check (id),
  nombre text not null default 'CardioApp',
  email text,
  telefono text,
  zona_horaria text not null default 'America/Argentina/Buenos_Aires',
  acerca_de text,
  portada_path text,
  politica_cancelacion text
);

create table public.apariencia (
  id boolean primary key default true check (id),
  tema text not null default 'light' check (tema in ('light', 'dark', 'system')),
  color_primario text not null default '#2563eb' check (color_primario ~ '^#[0-9a-fA-F]{6}$'),
  densidad text not null default 'comfortable' check (densidad in ('comfortable', 'compact')),
  logo_path text,
  paleta_graficos jsonb not null default '[]'::jsonb,
  membrete jsonb not null default '{}'::jsonb
);

create table public.auditoria (
  id bigint generated always as identity primary key,
  usuario_id uuid,
  accion text not null,
  tabla text not null,
  registro_id text,
  paciente_id uuid,
  at timestamptz not null default now()
);
create index auditoria_paciente_idx on public.auditoria (paciente_id, at desc);

-- ───────────── Funciones auxiliares (security definer, sin search_path) ─────────────
create function public.es_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.perfiles where id = auth.uid() and rol = 'admin' and activo)
$$;

create function public.es_profesional() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.perfiles where id = auth.uid() and rol = 'profesional' and activo)
$$;

create function public.mi_paciente_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.pacientes where user_id = auth.uid()
$$;

create function public.es_mi_paciente(p uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.pacientes_profesionales
    where paciente_id = p and profesional_id = auth.uid() and activo
  ) and public.es_profesional()
$$;

create function public.puede_ver_paciente(p uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.es_mi_paciente(p) or p = public.mi_paciente_id()
$$;

create function public.uuid_o_null(t text) returns uuid
language sql immutable strict set search_path = '' as $$
  select case when t ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then t::uuid end
$$;

-- ───────────── Alta automática de perfil ─────────────
-- Todo usuario nuevo es paciente. Solo un administrador puede cambiar roles.
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.perfiles (id, nombre, apellido)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'nombre', ''), coalesce(new.raw_user_meta_data ->> 'apellido', ''));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create function public.perfiles_proteger() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- auth.uid() es null en el editor SQL y con la clave de servicio: se permite.
  if auth.uid() is not null and not public.es_admin() then
    if new.rol is distinct from old.rol or new.activo is distinct from old.activo or new.id is distinct from old.id then
      raise exception 'Solo un administrador puede cambiar el rol o el estado de un usuario' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
create trigger perfiles_proteger before update on public.perfiles
  for each row execute function public.perfiles_proteger();

create function public.pacientes_proteger() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- El paciente puede corregir sus datos de contacto, pero no su DNI ni su vínculo de cuenta.
  if auth.uid() is not null and old.user_id = auth.uid() and not public.es_mi_paciente(old.id) then
    if new.dni is distinct from old.dni or new.user_id is distinct from old.user_id
       or new.id is distinct from old.id or new.created_by is distinct from old.created_by then
      raise exception 'No podés modificar el DNI ni el vínculo de la cuenta' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
create trigger pacientes_proteger before update on public.pacientes
  for each row execute function public.pacientes_proteger();

-- ───────────── Funciones de negocio: usuarios ─────────────
-- Un administrador designa profesional a un usuario existente.
create function public.admin_designar_profesional(
  p_user uuid, p_nombre text, p_apellido text, p_titulo text default 'Médico/a', p_matricula text default null
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and not public.es_admin() then
    raise exception 'Solo un administrador puede designar profesionales' using errcode = '42501';
  end if;
  update public.perfiles set rol = 'profesional', nombre = p_nombre, apellido = p_apellido where id = p_user;
  if not found then raise exception 'Usuario inexistente'; end if;
  insert into public.profesionales (id, nombre, apellido, titulo, matricula)
  values (p_user, p_nombre, p_apellido, p_titulo, p_matricula)
  on conflict (id) do update set nombre = excluded.nombre, apellido = excluded.apellido,
    titulo = excluded.titulo, matricula = coalesce(excluded.matricula, public.profesionales.matricula);
end $$;

-- El paciente que se registra solo completa su ficha.
create function public.registrar_mi_paciente(
  p_nombre text, p_apellido text, p_dni text, p_fecha_nacimiento date, p_telefono text default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Iniciá sesión' using errcode = '42501'; end if;
  if exists (select 1 from public.pacientes where user_id = auth.uid()) then
    raise exception 'Ya tenés una ficha de paciente';
  end if;
  if exists (select 1 from public.pacientes where dni = p_dni) then
    raise exception 'Ya existe un paciente con ese DNI. Pedile a tu profesional que te invite.' using errcode = '23505';
  end if;
  insert into public.pacientes (user_id, nombre, apellido, dni, fecha_nacimiento, telefono, email, created_by)
  values (auth.uid(), p_nombre, p_apellido, p_dni, p_fecha_nacimiento, p_telefono,
          (select email from auth.users where id = auth.uid()), auth.uid())
  returning id into v_id;
  update public.perfiles set nombre = p_nombre, apellido = p_apellido, telefono = coalesce(p_telefono, telefono) where id = auth.uid();
  return v_id;
end $$;

-- Paciente invitado por un profesional: al iniciar sesión con el email invitado (verificado) se vincula la ficha.
create function public.vincular_mi_paciente() returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_email text; v_ok boolean; v_id uuid;
begin
  if auth.uid() is null then raise exception 'Iniciá sesión' using errcode = '42501'; end if;
  select email, email_confirmed_at is not null into v_email, v_ok from auth.users where id = auth.uid();
  if not coalesce(v_ok, false) then raise exception 'Confirmá tu email primero' using errcode = '42501'; end if;
  update public.pacientes set user_id = auth.uid()
   where user_id is null and lower(email) = lower(v_email)
  returning id into v_id;
  return v_id;
end $$;

-- El paciente elige a su profesional y da su consentimiento para que vea su historia.
create function public.elegir_profesional(p_profesional uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_pac uuid := public.mi_paciente_id();
begin
  if v_pac is null then raise exception 'Completá tu ficha de paciente primero'; end if;
  if not exists (select 1 from public.profesionales where id = p_profesional and activo) then
    raise exception 'Profesional inexistente';
  end if;
  insert into public.pacientes_profesionales (paciente_id, profesional_id, consentimiento_at)
  values (v_pac, p_profesional, now())
  on conflict (paciente_id, profesional_id) do update set activo = true, consentimiento_at = now();
end $$;

-- Cifras para el panel del administrador (sin exponer datos clínicos).
create function public.estadisticas_admin() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.es_admin() then raise exception 'Solo administradores' using errcode = '42501'; end if;
  return jsonb_build_object(
    'profesionales_activos', (select count(*) from public.profesionales where activo),
    'pacientes', (select count(*) from public.pacientes),
    'usuarios', (select count(*) from public.perfiles)
  );
end $$;

-- ───────────── RLS ─────────────
alter table public.perfiles enable row level security;
alter table public.profesionales enable row level security;
alter table public.especialidades enable row level security;
alter table public.profesional_especialidades enable row level security;
alter table public.profesional_servicios enable row level security;
alter table public.profesional_antecedentes enable row level security;
alter table public.pacientes enable row level security;
alter table public.pacientes_profesionales enable row level security;
alter table public.configuracion_sistema enable row level security;
alter table public.apariencia enable row level security;
alter table public.auditoria enable row level security;

create policy perfiles_select on public.perfiles for select to authenticated
  using (id = auth.uid() or public.es_admin());
create policy perfiles_update on public.perfiles for update to authenticated
  using (id = auth.uid() or public.es_admin()) with check (id = auth.uid() or public.es_admin());

-- Perfil público del profesional: lo ve cualquiera (incluso sin sesión) mientras esté activo.
create policy profesionales_select on public.profesionales for select to anon, authenticated
  using (activo or id = auth.uid() or public.es_admin());
create policy profesionales_update on public.profesionales for update to authenticated
  using (id = auth.uid() or public.es_admin()) with check (id = auth.uid() or public.es_admin());
create policy profesionales_delete on public.profesionales for delete to authenticated using (public.es_admin());

create policy especialidades_select on public.especialidades for select to anon, authenticated using (true);
create policy especialidades_admin on public.especialidades for all to authenticated
  using (public.es_admin()) with check (public.es_admin());

create policy prof_esp_select on public.profesional_especialidades for select to anon, authenticated using (true);
create policy prof_esp_write on public.profesional_especialidades for all to authenticated
  using (profesional_id = auth.uid() or public.es_admin()) with check (profesional_id = auth.uid() or public.es_admin());

create policy prof_serv_select on public.profesional_servicios for select to anon, authenticated using (true);
create policy prof_serv_write on public.profesional_servicios for all to authenticated
  using (profesional_id = auth.uid() or public.es_admin()) with check (profesional_id = auth.uid() or public.es_admin());

create policy prof_ant_select on public.profesional_antecedentes for select to anon, authenticated using (true);
create policy prof_ant_write on public.profesional_antecedentes for all to authenticated
  using (profesional_id = auth.uid() or public.es_admin()) with check (profesional_id = auth.uid() or public.es_admin());

-- Pacientes: solo el profesional vinculado y el propio paciente. El administrador NO ve datos clínicos.
-- Las altas se hacen con alta_paciente() / registrar_mi_paciente(), no con INSERT directo.
create policy pacientes_select on public.pacientes for select to authenticated
  using (public.puede_ver_paciente(id));
create policy pacientes_update on public.pacientes for update to authenticated
  using (public.puede_ver_paciente(id)) with check (public.puede_ver_paciente(id));

create policy pac_prof_select on public.pacientes_profesionales for select to authenticated
  using (profesional_id = auth.uid() or paciente_id = public.mi_paciente_id());
create policy pac_prof_update on public.pacientes_profesionales for update to authenticated
  using (profesional_id = auth.uid() and public.es_profesional()) with check (profesional_id = auth.uid());

create policy config_select on public.configuracion_sistema for select to anon, authenticated using (true);
create policy config_admin on public.configuracion_sistema for all to authenticated
  using (public.es_admin()) with check (public.es_admin());

create policy apariencia_select on public.apariencia for select to anon, authenticated using (true);
create policy apariencia_admin on public.apariencia for all to authenticated
  using (public.es_admin()) with check (public.es_admin());

create policy auditoria_select on public.auditoria for select to authenticated using (public.es_admin());

-- ───────────── Permisos de funciones ─────────────
revoke all on function public.admin_designar_profesional(uuid, text, text, text, text) from public, anon;
revoke all on function public.registrar_mi_paciente(text, text, text, date, text) from public, anon;
revoke all on function public.vincular_mi_paciente() from public, anon;
revoke all on function public.elegir_profesional(uuid) from public, anon;
revoke all on function public.estadisticas_admin() from public, anon;
grant execute on function public.admin_designar_profesional(uuid, text, text, text, text) to authenticated;
grant execute on function public.registrar_mi_paciente(text, text, text, date, text) to authenticated;
grant execute on function public.vincular_mi_paciente() to authenticated;
grant execute on function public.elegir_profesional(uuid) to authenticated;
grant execute on function public.estadisticas_admin() to authenticated;
