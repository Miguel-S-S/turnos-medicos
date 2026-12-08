-- CardioApp v2 · datos iniciales. Ejecutar UNA VEZ después de las migraciones y de crear los usuarios en Authentication.
-- Reemplazá los dos emails por los de las cuentas ya creadas (Authentication → Users → Add user).

do $$
declare
  v_admin uuid;
  v_prof  uuid;
  v_esp   uuid;
  v_form  uuid;
  v_par   uuid;
  v_items jsonb := '[]'::jsonb;
  p text;
begin
  select id into v_admin from auth.users where email = 'CAMBIAR-admin@ejemplo.com';
  select id into v_prof  from auth.users where email = 'CAMBIAR-profesional@ejemplo.com';
  if v_admin is null or v_prof is null then
    raise exception 'Creá primero los dos usuarios y corregí los emails en seed.sql';
  end if;

  update public.perfiles set rol = 'admin', nombre = 'Administrador', apellido = 'del sistema' where id = v_admin;

  -- Dr. Manuel Saucedo (datos del flyer y del perfil enviados por Miguel; confirmar matrícula)
  perform public.admin_designar_profesional(v_prof, 'Manuel', 'Saucedo', 'Médico cardiólogo');
  update public.profesionales
     set tratamiento = 'Dr.', clinica = 'Clínica Sáenz Peña', ciudad = 'Presidencia Roque Sáenz Peña', whatsapp = '3644-515026', telefono = '3644-515026'
   where id = v_prof;

  insert into public.especialidades (nombre) values ('Cardiología') on conflict (nombre) do nothing;
  select id into v_esp from public.especialidades where nombre = 'Cardiología';
  insert into public.profesional_especialidades values (v_prof, v_esp) on conflict do nothing;

  insert into public.profesional_servicios (profesional_id, nombre, orden) values
    (v_prof, 'Electrocardiograma', 1), (v_prof, 'Ecocardiograma', 2), (v_prof, 'Holter', 3),
    (v_prof, 'Ergometría', 4), (v_prof, 'Presurometría', 5);

  insert into public.profesional_antecedentes (profesional_id, tipo, titulo, detalle, orden) values
    (v_prof, 'trayectoria', 'Cardiólogo · Clínica Santa María', 'Desde abril de 2022', 1),
    (v_prof, 'formacion', 'Instituto Cardiológico Corrientes', null, 1),
    (v_prof, 'formacion', 'Asociación Médica Argentina', null, 2),
    (v_prof, 'formacion', 'UNNE · Universidad Nacional del Nordeste', null, 3),
    (v_prof, 'formacion', 'Instituto Cordis', null, 4);

  -- Métodos de cobro iniciales (los datos bancarios los completa el profesional desde la app)
  insert into public.metodos_cobro (profesional_id, tipo, etiqueta, activo) values
    (v_prof, 'mercado_pago', 'Mercado Pago', false),
    (v_prof, 'transferencia', 'Transferencia bancaria', false);

  -- Parámetros del cuestionario inicial del piloto (el profesional puede editarlos desde "Formularios")
  insert into public.formularios (profesional_id, nombre, uso) values (v_prof, 'Motivo de consulta inicial', 'motivo_inicial') returning id into v_form;
  foreach p in array array['Dolor en el pecho', 'Dificultad para respirar', 'Palpitaciones', 'Hinchazón en piernas', 'Mareos o desmayos',
    'Fuma o fumó', 'Mala alimentación', 'Sedentarismo', 'Antecedentes familiares', 'Estrés elevado', 'Hipertensión', 'Diabetes',
    'Colesterol alto', 'Medicamentos actuales', 'Cirugías cardíacas previas'] loop
    insert into public.parametros (profesional_id, nombre, tipo) values (v_prof, p, 'si_no') returning id into v_par;
    v_items := v_items || jsonb_build_object('parametro_id', v_par, 'obligatorio', false);
  end loop;
  -- Publicar como el profesional (publicar_formulario usa auth.uid())
  perform set_config('request.jwt.claim.sub', v_prof::text, true);
  perform public.publicar_formulario(v_form, v_items);

  -- Registro diario del paciente: mediciones con rango normal (fuera de rango genera alerta)
  insert into public.formularios (profesional_id, nombre, uso) values (v_prof, 'Registro diario', 'registro_diario') returning id into v_form;
  v_items := '[]'::jsonb;
  for v_par in
    insert into public.parametros (profesional_id, nombre, descripcion, tipo, unidad, min_normal, max_normal) values
      (v_prof, 'Presión sistólica', 'Presión arterial máxima', 'numero', 'mmHg', 90, 130),
      (v_prof, 'Presión diastólica', 'Presión arterial mínima', 'numero', 'mmHg', 60, 85),
      (v_prof, 'Frecuencia cardíaca', 'Pulso en reposo', 'numero', 'lpm', 50, 100),
      (v_prof, 'Peso', null, 'numero', 'kg', null, null)
    returning id
  loop
    v_items := v_items || jsonb_build_object('parametro_id', v_par);
  end loop;
  perform public.publicar_formulario(v_form, v_items);
  perform set_config('request.jwt.claim.sub', '', true);

  insert into public.categorias_alimentacion (profesional_id, nombre, orden) values
    (v_prof, 'Desayuno', 1), (v_prof, 'Almuerzo', 2), (v_prof, 'Colación', 3), (v_prof, 'Cena', 4);

  insert into public.configuracion_sistema (nombre, telefono, acerca_de) values
    ('CardioApp', '3644-515026', 'Atención cardiológica: turnos, consultas a distancia y seguimiento de tu salud.')
  on conflict (id) do nothing;
  insert into public.apariencia default values on conflict (id) do nothing;
end $$;
