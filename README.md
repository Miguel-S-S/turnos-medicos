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

Próximas fases: Supabase (esquema con RLS), login por rol, citas, chat, cobros con Mercado Pago.
