'use client'

import { useRef, useState } from 'react'

/** Graba audio del micrófono. `stop()` devuelve el audio grabado. */
export function useRecorder() {
  const [recording, setRecording] = useState(false)
  const rec = useRef<MediaRecorder | null>(null)
  const chunks = useRef<Blob[]>([])
  const done = useRef<((b: Blob) => void) | null>(null)

  const start = async () => {
    const stream = await navigator.mediaDevices.getUserMedia({ audio: true })
    const r = new MediaRecorder(stream)
    chunks.current = []
    r.ondataavailable = (e) => chunks.current.push(e.data)
    r.onstop = () => {
      stream.getTracks().forEach((t) => t.stop())
      done.current?.(new Blob(chunks.current, { type: r.mimeType || 'audio/webm' }))
    }
    r.start()
    rec.current = r
    setRecording(true)
  }
  const stop = () =>
    new Promise<Blob>((resolve) => {
      done.current = resolve
      rec.current?.stop()
      setRecording(false)
    })
  return { recording, start, stop }
}

/** Envía el audio al servidor y devuelve el texto transcripto con Whisper. */
export async function transcribir(blob: Blob): Promise<string> {
  const ext = blob.type.includes('mp4') ? 'mp4' : blob.type.includes('ogg') ? 'ogg' : 'webm'
  const fd = new FormData()
  fd.append('audio', blob, `audio.${ext}`)
  const res = await fetch('/api/transcribir', { method: 'POST', body: fd })
  const data = (await res.json().catch(() => ({}))) as { texto?: string; mensaje?: string }
  if (!res.ok) throw new Error(data.mensaje ?? 'No se pudo transcribir el audio.')
  return data.texto ?? ''
}
