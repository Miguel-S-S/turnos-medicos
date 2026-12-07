# Base de datos (Supabase)

Esquema de CardioApp v2 con **RLS activado en todas las tablas desde el primer día**.

| Migración | Contenido |
|---|---|
| `20261207000001_base_usuarios.sql` | Roles (admin / profesional / paciente), perfiles, profesionales, especialidades, pacientes y su vínculo con el profesional, configuración y apariencia, auditoría |
| `20261207000002_clinica.sql` | Consultas, parámetros y formularios versionados, registros (alimentan los gráficos), alertas, indicaciones, estudios, paneles |
| `20261207000003_agenda_citas.sql` | Agenda y bloqueos del profesional, citas sin superposición, `horarios_libres()` |
| `20261207000004_chat_cobros.sql` | Consultas por chat (texto, audio y transcripción), clasificación simple/compleja, métodos de cobro, tarifas, pagos, webhook de Mercado Pago |
| `20261207000005_medicacion_almacenamiento.sql` | Medicación y tomas, alimentación, notificaciones push y buckets privados con sus políticas |

## Crear el proyecto (una sola vez)

1. En Supabase: **New project** (proyecto nuevo, no el del piloto).
2. **Authentication → Providers → Email**: activar *Confirm email*. **Authentication → Sign In / Providers**: dejar el registro abierto solo si querés el autorregistro de pacientes.
3. **SQL Editor**: ejecutar los 5 archivos de `supabase/migrations/` en orden. (O con la CLI: `supabase link` y `supabase db push`.)
4. **Authentication → Users → Add user**: crear la cuenta del administrador y la del Dr. Manuel Saucedo.
5. Editar los dos emails en `supabase/seed.sql` y ejecutarlo **una vez** en el SQL Editor. Deja listos el perfil del profesional, sus estudios, formación, el cuestionario inicial del piloto (editable desde la app), el registro diario con rangos normales y las categorías de alimentación.
6. **Database → Extensions**: activar `pg_cron` y programar la generación diaria de tomas de medicación:
   ```sql
   select cron.schedule('generar-tomas', '0 3 * * *', $$ select public.generar_tomas(3) $$);
   ```
7. Variables de entorno en Vercel (ver `.env.example`): `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY` y, solo en el servidor, `SUPABASE_SERVICE_ROLE_KEY`.

## Reglas de seguridad principales

- Todo usuario nuevo es **paciente**. Solo un administrador cambia roles (`admin_designar_profesional`).
- El **administrador no ve datos clínicos** (pacientes, consultas, chats, estudios). Ve estadísticas, médicos, usuarios, citas y pagos.
- Un profesional ve únicamente a los pacientes **vinculados** a él; el paciente que se registra solo da su consentimiento al elegir profesional.
- Estados de consultas y pagos solo cambian con funciones (`clasificar_conversacion`, `iniciar_pago`, `confirmar_pago_manual`…). Un pago de Mercado Pago solo lo aprueba `registrar_pago_mp`, ejecutable únicamente con la clave de servicio, tras verificar la firma del webhook.
- La historia clínica no se borra: los registros y mensajes son inmutables y las indicaciones se anulan con motivo.
- Buckets de archivos privados; se leen con URLs firmadas. Las credenciales de Mercado Pago (`mp_credenciales`) no tienen políticas: solo las lee el servidor.

## Probar las políticas

`tests/rls_smoke.sql` ejecuta ~80 comprobaciones (aislamiento entre profesionales, escalada de privilegios, pagos, chat, almacenamiento). Corre en un Postgres común con `tests/stubs_supabase.sql`, que imita lo mínimo de Supabase:

```bash
createdb prueba
psql -d prueba -v ON_ERROR_STOP=1 -f supabase/tests/stubs_supabase.sql
for f in supabase/migrations/*.sql; do psql -d prueba -v ON_ERROR_STOP=1 -f $f; done
psql -d prueba -v ON_ERROR_STOP=1 -f supabase/tests/rls_smoke.sql
```

Límites conocidos: la auditoría registra escrituras, no lecturas; la prueba no cubre el cliente de Supabase real ni Realtime.
