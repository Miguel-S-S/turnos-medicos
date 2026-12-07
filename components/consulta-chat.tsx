'use client'

import { Mic, Paperclip, Send, Square, Trash2 } from 'lucide-react'
import { useRef, useState } from 'react'
import { useDictation } from '@/lib/speech'
import { Button, Card, inputCls } from './ui'

type Msg = { id: number; from: 'paciente' | 'profesional'; text?: string; audio?: string; hora: string }
const inicial: Msg[] = [
  { id: 1, from: 'paciente', text: 'Doctora, desde hace tres días me mareo al levantarme de la cama. Adjunto mis últimas presiones.', hora: '09:38' },
  { id: 2, from: 'paciente', text: '📎 presiones_semana.pdf', hora: '09:41' },
  { id: 3, from: 'profesional', text: 'Gracias, José. Veo valores variables. Lo reviso con tu historia y te respondo.', hora: '09:50' },
]
const ahora = () => new Date().toLocaleTimeString('es-AR', { hour: '2-digit', minute: '2-digit' })

export function ConsultaChat() {
  const [msgs, setMsgs] = useState<Msg[]>(inicial)
  const [texto, setTexto] = useState('')
  const [grabando, setGrabando] = useState(false)
  const [borrador, setBorrador] = useState<{ url: string; transcripcion: string } | null>(null)
  const [error, setError] = useState('')
  const mr = useRef<MediaRecorder | null>(null)
  const chunks = useRef<Blob[]>([])
  const transcripcion = useRef('')
  const dict = useDictation((c) => { transcripcion.current = transcripcion.current ? `${transcripcion.current} ${c}` : c })

  const add = (m: Omit<Msg, 'id' | 'hora' | 'from'>) => setMsgs((p) => [...p, { id: p.length + 1, from: 'profesional', hora: ahora(), ...m }])

  const grabar = async () => {
    setError('')
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true })
      const r = new MediaRecorder(stream)
      chunks.current = []
      transcripcion.current = ''
      r.ondataavailable = (e) => chunks.current.push(e.data)
      r.onstop = () => {
        stream.getTracks().forEach((t) => t.stop())
        setBorrador({ url: URL.createObjectURL(new Blob(chunks.current, { type: r.mimeType })), transcripcion: transcripcion.current })
      }
      r.start()
      mr.current = r
      dict.start()
      setGrabando(true)
    } catch {
      setError('No se pudo acceder al micrófono. Revisá el permiso del navegador.')
    }
  }
  const detener = () => { mr.current?.stop(); dict.stop(); setGrabando(false) }

  const enviarTexto = () => { if (texto.trim()) { add({ text: texto.trim() }); setTexto('') } }
  const enviar = (modo: 'audio' | 'texto' | 'ambos') => {
    if (!borrador) return
    if (modo !== 'texto') add({ audio: borrador.url })
    if (modo !== 'audio' && borrador.transcripcion.trim()) add({ text: borrador.transcripcion.trim() })
    setBorrador(null)
  }

  return (
    <Card title="José Luis Saucedo · Mareos al levantarme" action={<div className="flex gap-2"><Button variant="secondary">Es simple</Button><Button>Es compleja · fijar monto</Button></div>}>
      <div className="flex h-[580px] flex-col">
        <div className="flex-1 space-y-3 overflow-y-auto">
          {msgs.map((m) => (
            <div key={m.id} className={`max-w-[80%] rounded-2xl px-4 py-2 text-sm ${m.from === 'profesional' ? 'ml-auto rounded-br-sm bg-primary text-primary-fg' : 'rounded-bl-sm bg-surface-2'}`}>
              {m.audio ? <audio controls src={m.audio} className="h-9 max-w-full" /> : m.text}
              <span className="mt-1 block text-[10px] opacity-70">{m.hora}{m.from === 'profesional' && ' ✓✓'}</span>
            </div>
          ))}
          <p className="mx-auto w-fit rounded-full bg-warn-soft px-3 py-1 text-xs text-warn">Clasificada como compleja · $ 18.000 · esperando pago del paciente</p>
        </div>

        {borrador && (
          <div className="mt-3 space-y-3 rounded-lg border border-line bg-surface-2 p-3">
            <audio controls src={borrador.url} className="h-9 w-full" />
            <textarea rows={3} value={borrador.transcripcion} onChange={(e) => setBorrador({ ...borrador, transcripcion: e.target.value })} placeholder={dict.supported ? 'La transcripción aparece acá y podés corregirla' : 'Este navegador no transcribe. Podés enviar solo el audio.'} className={inputCls} />
            <div className="flex flex-wrap gap-2">
              <Button onClick={() => enviar('audio')}>Enviar audio</Button>
              <Button variant="secondary" onClick={() => enviar('texto')}>Enviar como texto</Button>
              <Button variant="secondary" onClick={() => enviar('ambos')}>Ambos</Button>
              <Button variant="ghost" onClick={() => setBorrador(null)}><Trash2 size={14} /> Descartar</Button>
            </div>
          </div>
        )}

        {grabando && <p className="mt-3 flex items-center gap-2 text-sm text-danger"><span className="h-2.5 w-2.5 animate-pulse rounded-full bg-danger" />Grabando… {dict.interim && <em className="text-muted">{dict.interim}</em>}</p>}
        {error && <p className="mt-3 text-sm text-danger">{error}</p>}

        <div className="mt-3 flex items-center gap-2 border-t border-line pt-3">
          <button aria-label="Adjuntar" className="rounded-lg p-2 text-muted hover:bg-surface-2"><Paperclip size={18} /></button>
          <input value={texto} onChange={(e) => setTexto(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && enviarTexto()} placeholder="Escribí una respuesta o grabá un audio" className="flex-1 rounded-lg border border-line bg-surface-2 px-3 py-2 text-sm outline-none" />
          <button aria-label={grabando ? 'Detener grabación' : 'Grabar audio'} onClick={grabando ? detener : grabar} className={`rounded-lg p-2.5 ${grabando ? 'bg-danger text-white' : 'border border-line text-muted hover:bg-surface-2'}`}>{grabando ? <Square size={16} /> : <Mic size={16} />}</button>
          <Button onClick={enviarTexto}><Send size={15} /></Button>
        </div>
      </div>
    </Card>
  )
}
