'use client'

import { useRef, useState, useSyncExternalStore } from 'react'

type Alt = { transcript: string }
type Res = { isFinal: boolean; 0: Alt }
type Ev = { resultIndex: number; results: ArrayLike<Res> }
type Rec = {
  lang: string; continuous: boolean; interimResults: boolean
  start(): void; stop(): void
  onresult: ((e: Ev) => void) | null; onend: (() => void) | null; onerror: (() => void) | null
}
type Ctor = new () => Rec

const getCtor = (): Ctor | null => {
  const w = window as unknown as { SpeechRecognition?: Ctor; webkitSpeechRecognition?: Ctor }
  return w.SpeechRecognition ?? w.webkitSpeechRecognition ?? null
}

/**
 * Dictado en el navegador (Web Speech API). Es solo para la maqueta:
 * en producción se reemplaza por un servicio de transcripción en el servidor.
 * `onFinal` debe actualizar el estado con la forma funcional (setX(prev => ...)).
 */
export function useDictation(onFinal: (chunk: string) => void) {
  const [listening, setListening] = useState(false)
  const [interim, setInterim] = useState('')
  const rec = useRef<Rec | null>(null)
  const supported = useSyncExternalStore(() => () => {}, () => getCtor() !== null, () => true)

  const start = () => {
    const C = getCtor()
    if (!C || listening) return
    const r = new C()
    r.lang = 'es-AR'
    r.continuous = true
    r.interimResults = true
    r.onresult = (e) => {
      let tmp = ''
      for (let i = e.resultIndex; i < e.results.length; i++) {
        const res = e.results[i]
        if (res.isFinal) onFinal(res[0].transcript.trim())
        else tmp += res[0].transcript
      }
      setInterim(tmp)
    }
    r.onend = () => { setListening(false); setInterim('') }
    r.onerror = () => { setListening(false); setInterim('') }
    r.start()
    rec.current = r
    setListening(true)
  }
  const stop = () => rec.current?.stop()
  return { supported, listening, interim, start, stop }
}
