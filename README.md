# Turnos médicos (CardioApp v2)

Maqueta navegable de la v2: panel del administrador, consultorio del profesional y app del paciente.
Next.js 16 (App Router) + Tailwind 4. Todos los datos son de ejemplo (`data/mock.ts`); todavía no hay base de datos.

## Rutas
- `/` sitio público (directorio de médicos)
- `/admin/*` inicio, citas, médicos, especialidades, usuarios, apariencia, configuración
- `/profesional/*` panel de gráficos, citas y agenda, consultas (chat), pacientes, formularios, cobros
- `/paciente/*` app móvil: inicio, chat, citas, medicación, mi día

## Desarrollo
```bash
npm install
npm run dev
```

## Base de datos
Esquema, políticas RLS, datos iniciales y pruebas en [`supabase/`](supabase/README.md).

Próximas fases: conectar la app a Supabase, login por rol, citas, chat y cobros con Mercado Pago.

## Transcripción de voz
`POST /api/transcribir` recibe el audio y lo transcribe con `whisper-large-v3-turbo` (API compatible con OpenAI; por defecto Groq).
Configurá `TRANSCRIBE_API_KEY` (ver `.env.example`). Sin clave, el dictado responde que no está configurado.
Antes de publicar con una clave real, la ruta debe exigir sesión de profesional (llega con el login).
