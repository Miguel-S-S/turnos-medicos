'use client'

import { Loader2, Mic, Square } from 'lucide-react'
import { useState } from 'react'
import { transcribir, useRecorder } from '@/lib/recorder'
import { inputCls } from './ui'

/** Campo de texto con dictado: se graba, se transcribe con Whisper y el texto queda editable en el campo. */
export function DictationField({ label, placeholder, rows = 3 }: { label: string; placeholder?: string; rows?: number }) {
  const [text, setText] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const { recording, start, stop } = useRecorder()

  const iniciar = () => { setError(''); start().catch(() => setError('No se pudo acceder al micrófono. Revisá el permiso del navegador.')) }
  const detener = async () => {
    const blob = await stop()
    setBusy(true)
    try {
      const t = await transcribir(blob)
      if (t) setText((prev) => (prev ? `${prev} ${t}` : t))
    } catch (e) {
      setError(e instanceof Error ? e.message : 'No se pudo transcribir el audio.')
    } finally {
      setBusy(false)
    }
  }

  return (
    <div className="space-y-1.5">
      <div className="flex items-center justify-between">
        <span className="text-sm font-medium">{label}</span>
        <button
          type="button"
          onClick={recording ? detener : iniciar}
          disabled={busy}
          className={`inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-medium transition disabled:opacity-60 ${recording ? 'bg-danger text-white' : 'border border-line text-muted hover:bg-surface-2'}`}
        >
          {busy ? <><Loader2 size={13} className="animate-spin" /> Transcribiendo…</> : recording ? <><Square size={12} /> Detener</> : <><Mic size={13} /> Dictar</>}
        </button>
      </div>
      <textarea rows={rows} value={text} onChange={(e) => setText(e.target.value)} placeholder={placeholder} className={inputCls} />
      {recording && <p className="flex items-center gap-2 text-xs text-muted"><span className="h-2 w-2 animate-pulse rounded-full bg-danger" />Grabando… tocá «Detener» para escribir lo dictado</p>}
      {error && <p className="text-xs text-danger">{error}</p>}
    </div>
  )
}
