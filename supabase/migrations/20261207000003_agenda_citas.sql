-- CardioApp v2 · 3/5 · Agenda del profesional y citas
-- El profesional marca su disponibilidad; el paciente solo puede pedir turnos entre los horarios libres.

create table public.agenda_horarios (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  dia_semana smallint not null check (dia_semana between 1 and 7),  -- 1 = lunes … 7 = domingo (ISO)
  desde time not null,
  hasta time not null,
  duracion_min int not null default 30 check (duracion_min between 5 and 240),
  activo boolean not null default true,
  check (hasta > desde)
);
create index agenda_horarios_prof_idx on public.agenda_horarios (profesional_id, dia_semana) where activo;

create table public.agenda_bloqueos (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete cascade,
  desde timestamptz not null,
  hasta timestamptz not null,
  motivo text,
  check (hasta > desde)
);
create index agenda_bloqueos_prof_idx on public.agenda_bloqueos (profesional_id, desde);

create table public.citas (
  id uuid primary key default gen_random_uuid(),
  profesional_id uuid not null references public.profesionales (id) on delete restrict,
  paciente_id uuid not null references public.pacientes (id) on delete restrict,
  inicio timestamptz not null,
  fin timestamptz not null,
  estado public.estado_cita not null default 'solicitada',
  modalidad public.modalidad not null default 'presencial',
  enlace_video text,
  motivo text,
  created_by uuid not null default auth.uid() references public.perfiles (id),
  created_at timestamptz not null default now(),
  check (fin > inicio),
  -- Un profesional no puede tener dos citas activas superpuestas.
  exclude using gist (profesional_id with =, tstzrange(inicio, fin) with &&)
    where (estado in ('solicitada', 'confirmada', 'reprogramada'))
);
create index citas_prof_idx on public.citas (profesional_id, inicio);
create index citas_paciente_idx on public.citas (paciente_id, inicio desc);

alter table public.consultas
  add constraint consultas_cita_fk foreign key (cita_id) references public.citas (id) on delete set null;

-- Turnos libres de un profesional en una fecha (hora de Argentina).
create function public.horarios_libres(p_profesional uuid, p_dia date)
returns table (inicio timestamptz, fin timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.ini, s.ini + make_interval(mins => h.duracion_min)
  from public.agenda_horarios h
  cross join lateral generate_series(
      (p_dia + h.desde) at time zone 'America/Argentina/Buenos_Aires',
      (p_dia + h.hasta) at time zone 'America/Argentina/Buenos_Aires' - make_interval(mins => h.duracion_min),
      make_interval(mins => h.duracion_min)) as s(ini)
  where h.profesional_id = p_profesional and h.activo
    and h.dia_semana = extract(isodow from p_dia)
    and s.ini > now()
    and not exists (select 1 from public.citas c
                    where c.profesional_id = p_profesional
                      and c.estado in ('solicitada', 'confirmada', 'reprogramada')
                      and tstzrange(c.inicio, c.fin) && tstzrange(s.ini, s.ini + make_interval(mins => h.duracion_min)))
    and not exists (select 1 from public.agenda_bloqueos b
                    where b.profesional_id = p_profesional
                      and tstzrange(b.desde, b.hasta) && tstzrange(s.ini, s.ini + make_interval(mins => h.duracion_min)))
  order by 1
$$;

-- Validación al crear una cita: el paciente solo elige un turno libre; el profesional puede fijar la duración.
create function public.citas_preparar() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_fin timestamptz;
begin
  if tg_op = 'INSERT' then
    if public.es_profesional() and new.profesional_id = auth.uid() then
      if new.fin is null then new.fin := new.inicio + interval '30 minutes'; end if;
      if not public.es_mi_paciente(new.paciente_id) then
        raise exception 'El paciente no está vinculado a este profesional' using errcode = '42501';
      end if;
    else
      -- paciente: turno libre, en estado solicitada, para sí mismo y con un profesional elegido
      select l.fin into v_fin from public.horarios_libres(new.profesional_id, (new.inicio at time zone 'America/Argentina/Buenos_Aires')::date) l
       where l.inicio = new.inicio;
      if v_fin is null then raise exception 'Ese horario no está disponible' using errcode = '23P01'; end if;
      new.fin := v_fin;
      new.estado := 'solicitada';
    end if;
  end if;
  return new;
end $$;
create trigger citas_preparar before insert on public.citas
  for each row execute function public.citas_preparar();

-- El paciente solo puede cancelar su cita (antes de que empiece).
create function public.citas_restringir_paciente() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and old.profesional_id is distinct from auth.uid() and not public.es_admin() then
    if new.estado <> 'cancelada' or old.inicio <= now()
       or (to_jsonb(new) - 'estado') is distinct from (to_jsonb(old) - 'estado') then
      raise exception 'Solo podés cancelar una cita futura' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
create trigger citas_restringir_paciente before update on public.citas
  for each row execute function public.citas_restringir_paciente();
create trigger auditar_citas after insert or update or delete on public.citas
  for each row execute function public.auditar();

-- ───────────── RLS ─────────────
alter table public.agenda_horarios enable row level security;
alter table public.agenda_bloqueos enable row level security;
alter table public.citas enable row level security;

create policy agenda_horarios_select on public.agenda_horarios for select to anon, authenticated using (activo or profesional_id = auth.uid());
create policy agenda_horarios_write on public.agenda_horarios for all to authenticated
  using (profesional_id = auth.uid()) with check (profesional_id = auth.uid() and public.es_profesional());
create policy agenda_bloqueos_owner on public.agenda_bloqueos for all to authenticated
  using (profesional_id = auth.uid()) with check (profesional_id = auth.uid() and public.es_profesional());

-- El administrador ve todas las citas (agenda general); el resto solo las suyas.
create policy citas_select on public.citas for select to authenticated
  using (profesional_id = auth.uid() or paciente_id = public.mi_paciente_id() or public.es_admin());
create policy citas_insert on public.citas for insert to authenticated
  with check (
    (profesional_id = auth.uid() and public.es_profesional())
    or (paciente_id = public.mi_paciente_id()
        and exists (select 1 from public.pacientes_profesionales pp
                    where pp.paciente_id = citas.paciente_id and pp.profesional_id = citas.profesional_id and pp.activo))
  );
create policy citas_update on public.citas for update to authenticated
  using (profesional_id = auth.uid() or paciente_id = public.mi_paciente_id() or public.es_admin())
  with check (profesional_id = auth.uid() or paciente_id = public.mi_paciente_id() or public.es_admin());

revoke all on function public.horarios_libres(uuid, date) from public, anon;
grant execute on function public.horarios_libres(uuid, date) to authenticated;
