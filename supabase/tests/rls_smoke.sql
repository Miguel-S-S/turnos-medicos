-- Prueba de humo de seguridad (RLS, funciones y triggers). Requiere stubs_supabase.sql + migraciones aplicadas.
-- Uso:  psql -v ON_ERROR_STOP=1 -f stubs_supabase.sql; for f in ../migrations/*.sql; do psql -v ON_ERROR_STOP=1 -f $f; done; psql -v ON_ERROR_STOP=1 -f rls_smoke.sql
\set ON_ERROR_STOP on
\set QUIET on
set client_min_messages = notice;

create schema t;
grant usage on schema t to public;
create function t.login(u uuid) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u::text, false); execute 'reset role'; execute 'set role authenticated'; end $$;
create function t.anon() returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', '', false); execute 'reset role'; execute 'set role anon'; end $$;
create function t.svc() returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', '', false); execute 'reset role'; execute 'set role service_role'; end $$;
create function t.su() returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', '', false); execute 'reset role'; end $$;
create function t.ok(c boolean, msg text) returns void language plpgsql as $$ begin if c is not true then raise exception 'FALLÓ: %', msg; end if; raise notice 'ok   %', msg; end $$;
create function t.fails(q text, msg text) returns void language plpgsql as $$ begin
  begin execute q; exception when others then raise notice 'ok   % [%]', msg, left(sqlerrm, 70); return; end;
  raise exception 'FALLÓ (debía fallar): %', msg; end $$;

-- Usuarios: la cuenta nueva siempre es paciente
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@t.com', now(), '{"rol":"admin"}'),
  ('00000000-0000-0000-0000-0000000000b1', 'p1@t.com', now(), '{}'),
  ('00000000-0000-0000-0000-0000000000b2', 'p2@t.com', now(), '{}'),
  ('00000000-0000-0000-0000-0000000000c1', 'u1@t.com', now(), '{"nombre":"Ana","apellido":"Quiroga"}'),
  ('00000000-0000-0000-0000-0000000000c2', 'u2@t.com', now(), '{}');
select t.ok((select rol from public.perfiles where id = '00000000-0000-0000-0000-0000000000a1') = 'paciente', 'metadatos no pueden otorgar rol admin');
update public.perfiles set rol = 'admin' where id = '00000000-0000-0000-0000-0000000000a1';
select public.admin_designar_profesional('00000000-0000-0000-0000-0000000000b1', 'Manuel', 'Saucedo', 'Médico cardiólogo');
select public.admin_designar_profesional('00000000-0000-0000-0000-0000000000b2', 'Otro', 'Medico');
insert into public.especialidades (nombre) values ('Cardiología');

-- ── Escalada de privilegios ──
select t.login('00000000-0000-0000-0000-0000000000c1');
select t.fails($$ update public.perfiles set rol = 'admin' where id = '00000000-0000-0000-0000-0000000000c1' $$, 'paciente no puede autopromoverse a admin');
select t.fails($$ select public.admin_designar_profesional('00000000-0000-0000-0000-0000000000c1', 'x', 'y') $$, 'paciente no puede designarse profesional');
select t.fails($$ select public.alta_paciente('X', 'Y', '11111111', null) $$, 'paciente no puede dar de alta pacientes');
select t.fails($$ select public.generar_tomas(1) $$, 'paciente no puede ejecutar generar_tomas');
select t.fails($$ select public.registrar_pago_mp(gen_random_uuid(), '1', 'approved', 1, 'ARS') $$, 'paciente no puede registrar pagos de Mercado Pago');
select t.ok((select count(*) from public.pacientes) = 0, 'paciente sin ficha no ve pacientes');

-- ── Alta de paciente por el profesional ──
select t.login('00000000-0000-0000-0000-0000000000b1');
insert into public.parametros (profesional_id, nombre, tipo, unidad, min_normal, max_normal)
  values ('00000000-0000-0000-0000-0000000000b1', 'Presión sistólica', 'numero', 'mmHg', 90, 130);
insert into public.parametros (profesional_id, nombre, tipo) values ('00000000-0000-0000-0000-0000000000b1', 'Fuma', 'si_no');
select public.alta_paciente('José Luis', 'Saucedo', '30898197', '1980-05-01', 'jl@t.com', '3644000000', 'Control',
  (select jsonb_agg(jsonb_build_object('parametro_id', id, 'valor_bool', true)) from public.parametros where nombre = 'Fuma')) as pac1 \gset
select t.ok((select count(*) from public.pacientes) = 1, 'profesional ve a su paciente');
select t.ok((select count(*) from public.registros) = 1 and (select etiqueta from public.registros) = 'Fuma', 'alta_paciente guarda respuestas con etiqueta copiada');
select t.fails($$ select public.alta_paciente('Dup', 'Dup', '30898197', null) $$, 'DNI duplicado rechazado');
select t.fails($$ insert into public.pacientes (nombre, apellido, dni) values ('a', 'b', '12345678') $$, 'INSERT directo en pacientes bloqueado');
update public.registros set valor_bool = false;
select t.ok((select valor_bool from public.registros), 'registros no se pueden modificar (sin política de UPDATE)');
select t.ok((select count(*) from public.auditoria) = 0, 'el profesional no puede leer la auditoría');
select t.su();
select t.ok((select count(*) from public.auditoria where tabla = 'pacientes') >= 1, 'auditoría registra el alta');
select t.login('00000000-0000-0000-0000-0000000000b1');

-- ── Aislamiento entre profesionales, administrador y anónimos ──
select t.login('00000000-0000-0000-0000-0000000000b2');
select t.ok((select count(*) from public.pacientes) = 0, 'otro profesional NO ve pacientes ajenos');
select t.ok((select count(*) from public.registros) = 0, 'otro profesional NO ve registros ajenos');
select t.fails(format($$ insert into public.consultas (paciente_id, profesional_id, motivo) values (%L, '00000000-0000-0000-0000-0000000000b2', 'x') $$, :'pac1'), 'otro profesional no puede crear consultas de pacientes ajenos');
select t.login('00000000-0000-0000-0000-0000000000a1');
select t.ok((select count(*) from public.pacientes) = 0 and (select count(*) from public.consultas) = 0, 'administrador NO ve datos clínicos');
select t.ok((public.estadisticas_admin() ->> 'pacientes')::int = 1, 'administrador ve estadísticas agregadas');
select t.anon();
select t.ok((select count(*) from public.pacientes) = 0 and (select count(*) from public.consultas) = 0 and (select count(*) from public.estudios) = 0, 'anónimo no ve pacientes ni historia');
select t.ok((select count(*) from public.profesionales) = 2, 'anónimo ve el perfil público de los profesionales');
select t.fails($$ select * from public.horarios_libres('00000000-0000-0000-0000-0000000000b1', current_date) $$, 'anónimo no consulta horarios_libres');
select t.ok((select count(*) from public.mp_credenciales) = 0 and (select count(*) from public.mp_webhook_eventos) = 0, 'credenciales y eventos de Mercado Pago no son legibles por clientes');

-- ── Paciente que se registra solo ──
select t.login('00000000-0000-0000-0000-0000000000c1');
select t.fails($$ select public.registrar_mi_paciente('Ana', 'Quiroga', '30898197', null) $$, 'no se puede reclamar un DNI existente');
select public.registrar_mi_paciente('Ana', 'Quiroga', '35002771', '1990-01-01', '3644111111') as pac2 \gset
select t.ok((select count(*) from public.pacientes) = 1, 'paciente ve solo su propia ficha');
select t.fails($$ update public.pacientes set dni = '99999999' where user_id = auth.uid() $$, 'paciente no puede cambiar su DNI');
update public.pacientes set telefono = '3644222222' where user_id = auth.uid();
select t.ok((select telefono from public.pacientes) = '3644222222', 'paciente puede actualizar su teléfono');
select t.login('00000000-0000-0000-0000-0000000000b1');
select t.ok((select count(*) from public.pacientes) = 1, 'sin vínculo, el profesional no ve al paciente que se registró solo');
select t.login('00000000-0000-0000-0000-0000000000c1');
select public.elegir_profesional('00000000-0000-0000-0000-0000000000b1');
select t.login('00000000-0000-0000-0000-0000000000b1');
select t.ok((select count(*) from public.pacientes) = 2, 'al elegir profesional (consentimiento) el profesional ve su ficha');

-- ── Paciente invitado: vínculo por email verificado ──
select t.login('00000000-0000-0000-0000-0000000000b1');
select public.alta_paciente('Carlos', 'Peralta', '22310884', null, 'u2@t.com') as pac3 \gset
select t.login('00000000-0000-0000-0000-0000000000c2');
select t.ok(public.vincular_mi_paciente() = :'pac3'::uuid, 'invitación: la ficha se vincula al email verificado');
select t.ok((select count(*) from public.pacientes) = 1, 'el paciente invitado ve su ficha');
select t.login('00000000-0000-0000-0000-0000000000c1');

-- ── Agenda y citas ──
select t.login('00000000-0000-0000-0000-0000000000b1');
insert into public.agenda_horarios (profesional_id, dia_semana, desde, hasta, duracion_min)
  select '00000000-0000-0000-0000-0000000000b1', d, '09:00', '12:00', 30 from generate_series(1, 7) d;
select t.login('00000000-0000-0000-0000-0000000000c1');
select ((now() at time zone 'America/Argentina/Buenos_Aires')::date + 2) as dia \gset
select t.ok((select count(*) from public.horarios_libres('00000000-0000-0000-0000-0000000000b1', :'dia'::date)) = 6, 'horarios_libres devuelve 6 turnos de 30 min entre 9 y 12');
select (select min(inicio) from public.horarios_libres('00000000-0000-0000-0000-0000000000b1', :'dia'::date)) as slot \gset
select t.fails(format($$ insert into public.citas (profesional_id, paciente_id, inicio, fin) values ('00000000-0000-0000-0000-0000000000b1', %L, %L::timestamptz + interval '7 minutes', now()) $$, :'pac2', :'slot'), 'turno fuera de grilla rechazado');
insert into public.citas (profesional_id, paciente_id, inicio, fin, estado, motivo)
  values ('00000000-0000-0000-0000-0000000000b1', :'pac2', :'slot', :'slot', 'confirmada', 'Control');
select t.ok((select estado from public.citas) = 'solicitada' and (select fin - inicio from public.citas) = interval '30 minutes', 'cita del paciente queda solicitada y con duración de la agenda');
select t.ok((select count(*) from public.horarios_libres('00000000-0000-0000-0000-0000000000b1', :'dia'::date)) = 5, 'el turno tomado deja de estar libre');
select t.fails(format($$ insert into public.citas (profesional_id, paciente_id, inicio, fin) values ('00000000-0000-0000-0000-0000000000b1', %L, %L, %L) $$, :'pac2', :'slot', :'slot'), 'no se puede reservar dos veces el mismo turno');
select t.fails($$ update public.citas set motivo = 'otro' $$, 'paciente no puede editar su cita');
select t.fails($$ update public.citas set estado = 'confirmada' $$, 'paciente no puede confirmar su cita');
select t.login('00000000-0000-0000-0000-0000000000b1');
update public.citas set estado = 'confirmada';
select t.ok((select estado from public.citas) = 'confirmada', 'el profesional confirma la cita');
select t.login('00000000-0000-0000-0000-0000000000a1');
select t.ok((select count(*) from public.citas) = 1, 'administrador ve la agenda general');
select t.login('00000000-0000-0000-0000-0000000000c1');
update public.citas set estado = 'cancelada';
select t.ok((select estado from public.citas) = 'cancelada', 'el paciente puede cancelar una cita futura');
select t.ok((select count(*) from public.horarios_libres('00000000-0000-0000-0000-0000000000b1', :'dia'::date)) = 6, 'el turno cancelado vuelve a estar libre');

-- ── Registro diario y alertas ──
insert into public.registros (paciente_id, parametro_id, origen, valor_numerico)
  select :'pac2', id, 'registro_diario', 150 from public.parametros where nombre = 'Presión sistólica' and false;
select t.login('00000000-0000-0000-0000-0000000000b1');
select t.ok((select count(*) from public.parametros) = 2, 'profesional ve sus parámetros');
select t.login('00000000-0000-0000-0000-0000000000c1');
select t.ok((select count(*) from public.parametros) = 2, 'paciente vinculado ve los parámetros de su profesional');
insert into public.registros (paciente_id, parametro_id, origen, valor_numerico)
  select :'pac2', id, 'registro_diario', 150 from public.parametros where nombre = 'Presión sistólica';
select t.ok((select fuera_de_rango from public.registros where valor_numerico = 150), 'valor fuera de rango marcado por el sistema');
select t.fails(format($$ insert into public.registros (paciente_id, origen, valor_texto, fuera_de_rango) values (%L, 'consulta', 'x', true) $$, :'pac2'), 'paciente no puede registrar como consulta');
select t.login('00000000-0000-0000-0000-0000000000b1');
select t.ok((select count(*) from public.alertas where paciente_id = :'pac2') = 1, 'el profesional recibe la alerta del valor fuera de rango');

-- ── Consultas, indicaciones (inmutables) ──
insert into public.consultas (paciente_id, profesional_id, motivo, evolucion) values (:'pac2', '00000000-0000-0000-0000-0000000000b1', 'Control', 'Estable') returning id as cons \gset
insert into public.indicaciones (consulta_id, paciente_id, profesional_id, descripcion) values (:'cons', :'pac2', '00000000-0000-0000-0000-0000000000b1', 'Reducir sal') returning id as ind \gset
delete from public.indicaciones;
select t.ok((select count(*) from public.indicaciones) = 1, 'las indicaciones no se pueden borrar');
select t.fails(format($$ select public.anular_indicacion(%L, '') $$, :'ind'), 'anular exige motivo');
select public.anular_indicacion(:'ind', 'Error de carga');
select t.ok((select anulada_at is not null from public.indicaciones), 'anulación con motivo registrada');
select t.login('00000000-0000-0000-0000-0000000000c1');
select t.fails(format($$ insert into public.indicaciones (consulta_id, paciente_id, profesional_id, descripcion) values (%L, %L, '00000000-0000-0000-0000-0000000000b1', 'x') $$, :'cons', :'pac2'), 'paciente no puede escribir indicaciones');

-- ── Chat, clasificación y pagos ──
select t.login('00000000-0000-0000-0000-0000000000c1');
select t.fails(format($$ insert into public.conversaciones (paciente_id, profesional_id, asunto, estado) values (%L, '00000000-0000-0000-0000-0000000000b1', 'Mareos', 'pagada') $$, :'pac2'), 'paciente no crea consultas ya pagadas');
insert into public.conversaciones (paciente_id, profesional_id, asunto) values (:'pac2', '00000000-0000-0000-0000-0000000000b1', 'Mareos al levantarme') returning id as conv \gset
insert into public.mensajes (conversacion_id, autor_rol, cuerpo) values (:'conv', 'paciente', 'Doctor, me mareo');
select t.fails(format($$ insert into public.mensajes (conversacion_id, autor_rol, cuerpo) values (%L, 'profesional', 'me hago pasar por el médico') $$, :'conv'), 'paciente no puede escribir como profesional');
select t.fails(format($$ select public.clasificar_conversacion(%L, 'simple') $$, :'conv'), 'paciente no puede clasificar');
select t.ok((select count(*) from public.mensajes) = 1, 'paciente ve el mensaje');
select t.login('00000000-0000-0000-0000-0000000000a1');
select t.ok((select count(*) from public.conversaciones) = 0 and (select count(*) from public.mensajes) = 0, 'administrador NO lee conversaciones');
select t.login('00000000-0000-0000-0000-0000000000b2');
select t.ok((select count(*) from public.conversaciones) = 0, 'otro profesional NO lee conversaciones ajenas');
select t.login('00000000-0000-0000-0000-0000000000b1');
select t.fails(format($$ select public.clasificar_conversacion(%L, 'compleja') $$, :'conv'), 'compleja exige monto');
select public.clasificar_conversacion(:'conv', 'compleja', 18000);
select t.ok((select estado from public.conversaciones) = 'pago_pendiente', 'compleja pasa a pago pendiente');
select t.fails(format($$ insert into public.mensajes (conversacion_id, autor_rol, tipo, audio_path, cuerpo) values (%L, 'profesional', 'audio', %L, 'transcripción') $$, :'conv', :'conv' || '/a.webm'), 'sin pago el profesional no puede responder una consulta compleja');
select t.login('00000000-0000-0000-0000-0000000000c1');
select t.fails(format($$ select public.iniciar_pago(%L, 'mercado_pago') $$, :'conv'), 'sin método activo no se puede iniciar el pago');
select t.login('00000000-0000-0000-0000-0000000000b1');
insert into public.metodos_cobro (profesional_id, tipo, etiqueta, datos) values
  ('00000000-0000-0000-0000-0000000000b1', 'mercado_pago', 'Mercado Pago', '{}'),
  ('00000000-0000-0000-0000-0000000000b1', 'transferencia', 'Transferencia', '{"alias":"manuel.saucedo"}');
select t.login('00000000-0000-0000-0000-0000000000c1');
select public.iniciar_pago(:'conv', 'mercado_pago') as pago \gset
update public.pagos set estado = 'aprobado' where id = :'pago';
select t.ok((select estado from public.pagos where id = :'pago') = 'pendiente', 'el pago sigue pendiente');
select t.fails(format($$ select public.confirmar_pago_manual(%L, true) $$, :'pago'), 'paciente no puede confirmar pagos');
select t.login('00000000-0000-0000-0000-0000000000b1');
select t.fails(format($$ select public.confirmar_pago_manual(%L, true) $$, :'pago'), 'Mercado Pago no se confirma a mano');
select t.fails(format($$ select public.registrar_pago_mp((select external_reference from public.pagos where id = %L), 'mp1', 'approved', 18000, 'ARS') $$, :'pago'), 'el profesional tampoco ejecuta el registro de Mercado Pago');
select t.svc();
select t.fails(format($$ select public.registrar_pago_mp((select external_reference from public.pagos where id = %L), 'mp1', 'approved', 1, 'ARS') $$, :'pago'), 'monto distinto al esperado rechazado');
select public.registrar_pago_mp((select external_reference from public.pagos where id = :'pago'), 'mp1', 'approved', 18000, 'ARS');
select public.registrar_pago_mp((select external_reference from public.pagos where id = :'pago'), 'mp1', 'approved', 18000, 'ARS');
select t.ok((select estado from public.conversaciones where id = :'conv') = 'pagada', 'webhook aprobado → consulta pagada (idempotente)');
select t.login('00000000-0000-0000-0000-0000000000b1');
insert into public.mensajes (conversacion_id, tipo, autor_rol, audio_path, cuerpo, duracion_seg)
  values (:'conv', 'audio', 'profesional', :'conv' || '/respuesta.webm', 'Tome agua y controle la presión', 20);
select t.ok((select estado from public.conversaciones) = 'respondida', 'respuesta con audio y transcripción → respondida');
select t.fails($$ update public.mensajes set cuerpo = 'editado' $$, 'los mensajes no se editan');
select t.login('00000000-0000-0000-0000-0000000000a1');
select t.ok((select count(*) from public.pagos) = 1, 'administrador ve el reporte de pagos');

-- transferencia con comprobante
select t.login('00000000-0000-0000-0000-0000000000c1');
insert into public.conversaciones (paciente_id, profesional_id, asunto) values (:'pac2', '00000000-0000-0000-0000-0000000000b1', 'Resultado de estudio') returning id as conv2 \gset
select t.login('00000000-0000-0000-0000-0000000000b1');
select public.clasificar_conversacion(:'conv2', 'compleja', 12000);
select t.login('00000000-0000-0000-0000-0000000000c1');
select public.iniciar_pago(:'conv2', 'transferencia') as pago2 \gset
select public.adjuntar_comprobante(:'pago2', :'pago2' || '/comprobante.jpg');
select t.login('00000000-0000-0000-0000-0000000000b1');
select t.ok((select estado from public.pagos where id = :'pago2') = 'en_revision', 'comprobante adjunto → en revisión');
select public.confirmar_pago_manual(:'pago2', true);
select t.ok((select estado from public.conversaciones where id = :'conv2') = 'pagada', 'transferencia confirmada por el profesional → consulta pagada');

-- ── Medicación ──
select t.login('00000000-0000-0000-0000-0000000000b1');
insert into public.medicaciones (paciente_id, profesional_id, droga, dosis, horarios, fecha_inicio)
  values (:'pac2', '00000000-0000-0000-0000-0000000000b1', 'Enalapril', '10 mg', array['08:00', '20:00']::time[], (now() at time zone 'America/Argentina/Buenos_Aires')::date);
select t.ok((select count(*) from public.tomas) = 4, 'se generan las tomas de hoy y mañana (2 horarios × 2 días)');
select t.login('00000000-0000-0000-0000-0000000000c1');
update public.tomas set estado = 'tomada' where id = (select id from public.tomas order by programada_at limit 1);
select t.ok((select count(*) from public.tomas where estado = 'tomada' and registrada_at is not null) = 1, 'el paciente marca una toma');
select t.fails($$ update public.tomas set programada_at = now() $$, 'el paciente no cambia el horario de la toma');

-- ── Almacenamiento privado ──
select t.login('00000000-0000-0000-0000-0000000000c1');
insert into storage.objects (bucket_id, name) values ('estudios', :'pac2' || '/ecg.pdf');
select t.fails(format($$ insert into storage.objects (bucket_id, name) values ('estudios', %L) $$, :'pac1' || '/robado.pdf'), 'paciente no sube archivos a la carpeta de otro paciente');
select t.login('00000000-0000-0000-0000-0000000000b1');
select t.ok((select count(*) from storage.objects where bucket_id = 'estudios') = 1, 'profesional vinculado ve el estudio');
select t.login('00000000-0000-0000-0000-0000000000b2');
select t.ok((select count(*) from storage.objects where bucket_id = 'estudios') = 0, 'otro profesional no ve estudios ajenos');
select t.login('00000000-0000-0000-0000-0000000000b1');
select t.fails($$ insert into storage.objects (bucket_id, name) values ('estudios', 'no-es-uuid/x.pdf') $$, 'carpeta inválida rechazada');

-- ── Formularios versionados ──
select t.login('00000000-0000-0000-0000-0000000000b1');
insert into public.formularios (profesional_id, nombre, uso) values ('00000000-0000-0000-0000-0000000000b1', 'Seguimiento', 'seguimiento') returning id as form \gset
select public.publicar_formulario(:'form', (select jsonb_agg(jsonb_build_object('parametro_id', id, 'obligatorio', true)) from public.parametros)) as ver \gset
select t.ok((select count(*) from public.formulario_items where version_id = :'ver') = 2, 'formulario publicado con sus parámetros');
select t.su();
select t.fails($$ update public.formulario_items set etiqueta = 'cambiada' $$, 'versión publicada inmutable (trigger, incluso para el dueño de la base)');
select t.fails($$ delete from public.registros $$, 'registros inmutables (trigger, incluso para el dueño de la base)');
select t.login('00000000-0000-0000-0000-0000000000b2');
select t.ok((select count(*) from public.formularios) = 0 and (select count(*) from public.parametros) = 0, 'otro profesional no ve parámetros ni formularios ajenos');

select t.su();
\echo
\echo '=== TODAS LAS PRUEBAS PASARON ==='
