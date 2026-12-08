// Transcripción de audio con Whisper large-v3 turbo (API compatible con OpenAI).
// Variables de entorno (solo servidor):
//   TRANSCRIBE_API_KEY  clave del proveedor (sin clave, la ruta responde 503)
//   TRANSCRIBE_API_URL  por defecto Groq: https://api.groq.com/openai/v1/audio/transcriptions
//   TRANSCRIBE_MODEL    por defecto whisper-large-v3-turbo
//
// Con Supabase configurado exige sesión de profesional. Sin Supabase (maqueta) queda abierta,
// por eso NO cargar una clave real sin configurar Supabase.

import { supabaseConfigurado } from '@/lib/supabase/config'
import { getSesion } from '@/lib/auth'

const MAX_BYTES = 4 * 1024 * 1024 // Vercel limita el cuerpo de las funciones a 4,5 MB

// Vocabulario para que el modelo acierte términos médicos y fármacos frecuentes.
const GLOSARIO =
  'Historia clínica cardiológica. Hipertensión arterial, taquicardia, bradicardia, fibrilación auricular, ' +
  'electrocardiograma, ecocardiograma, Holter, ergometría, presurometría, disnea, palpitaciones, edema, ' +
  'enalapril, losartán, atenolol, bisoprolol, amlodipina, atorvastatina, aspirina, apixabán, furosemida.'

export async function POST(request: Request) {
  if (supabaseConfigurado) {
    const s = await getSesion()
    if (!s || s.perfil?.rol !== 'profesional' || !s.perfil.activo) {
      return Response.json({ error: 'no_autorizado', mensaje: 'Solo profesionales con sesión iniciada.' }, { status: 401 })
    }
  }
  const key = process.env.TRANSCRIBE_API_KEY
  if (!key) {
    return Response.json({ error: 'no_configurado', mensaje: 'La transcripción no está configurada en el servidor.' }, { status: 503 })
  }

  let audio: FormDataEntryValue | null
  try {
    audio = (await request.formData()).get('audio')
  } catch {
    return Response.json({ error: 'solicitud_invalida', mensaje: 'Solicitud inválida.' }, { status: 400 })
  }
  if (!(audio instanceof File) || audio.size === 0) {
    return Response.json({ error: 'sin_audio', mensaje: 'No se recibió audio.' }, { status: 400 })
  }
  if (audio.size > MAX_BYTES) {
    return Response.json({ error: 'muy_grande', mensaje: 'El audio es demasiado largo. Dividilo en partes más cortas.' }, { status: 413 })
  }

  const body = new FormData()
  body.append('file', audio, audio.name || 'audio.webm')
  body.append('model', process.env.TRANSCRIBE_MODEL ?? 'whisper-large-v3-turbo')
  body.append('language', 'es')
  body.append('temperature', '0')
  body.append('response_format', 'json')
  body.append('prompt', GLOSARIO)

  const url = process.env.TRANSCRIBE_API_URL ?? 'https://api.groq.com/openai/v1/audio/transcriptions'
  let res: Response
  try {
    res = await fetch(url, { method: 'POST', headers: { Authorization: `Bearer ${key}` }, body, signal: AbortSignal.timeout(55_000) })
  } catch {
    return Response.json({ error: 'proveedor_no_responde', mensaje: 'El servicio de transcripción no respondió.' }, { status: 502 })
  }
  if (!res.ok) {
    // No se reenvía el detalle del proveedor al navegador.
    return Response.json({ error: 'proveedor', mensaje: 'No se pudo transcribir el audio.' }, { status: 502 })
  }
  const data = (await res.json()) as { text?: string }
  return Response.json({ texto: (data.text ?? '').trim() })
}
