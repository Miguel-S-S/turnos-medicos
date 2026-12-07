'use client'

import { Mic, Square } from 'lucide-react'
import { useState } from 'react'
import { useDictation } from '@/lib/speech'
import { inputCls } from './ui'

/** Campo de texto con dictado: lo que se dice se escribe en el campo y queda editable. */
export function DictationField({ label, placeholder, rows = 3 }: { label: string; placeholder?: string; rows?: number }) {
  const [text, setText] = useState('')
  const { supported, listening, interim, start, stop } = useDictation((chunk) => setText((t) => (t ? `${t} ${chunk}` : chunk)))

  return (
    <div className="space-y-1.5">
      <div className="flex items-center justify-between">
        <span className="text-sm font-medium">{label}</span>
        <button
          type="button"
          onClick={listening ? stop : start}
          disabled={!supported}
          title={supported ? undefined : 'Tu navegador no permite dictar. Usá Chrome o Edge.'}
          className={`inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-medium transition disabled:opacity-40 ${listening ? 'bg-danger text-white' : 'border border-line text-muted hover:bg-surface-2'}`}
        >
          {listening ? <><Square size={12} /> Detener</> : <><Mic size={13} /> Dictar</>}
        </button>
      </div>
      <textarea rows={rows} value={text} onChange={(e) => setText(e.target.value)} placeholder={placeholder} className={inputCls} />
      {listening && <p className="flex items-center gap-2 text-xs text-muted"><span className="h-2 w-2 animate-pulse rounded-full bg-danger" />Escuchando… {interim && <em>{interim}</em>}</p>}
    </div>
  )
}
