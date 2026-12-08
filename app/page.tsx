import Link from 'next/link'
import { Briefcase, Calendar, Check, GraduationCap, HeartPulse, MapPin, MessageCircle, Phone } from 'lucide-react'
import { Badge, Button } from '@/components/ui'
import { ThemeToggle } from '@/components/theme-toggle'
import { listarProfesionalesPublicos } from '@/lib/profesionales'
import { supabaseConfigurado } from '@/lib/supabase/config'
import type { ProfesionalPublico } from '@/lib/tipos'

type Medico = ProfesionalPublico

function Perfil({ m }: { m: Medico }) {
  return (
    <section className="rounded-card border border-line bg-surface p-6 sm:p-8">
      <div className="flex flex-col items-center gap-6 text-center sm:flex-row sm:items-start sm:text-left">
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img src={m.foto} alt={m.nombre} width={160} height={160} className="h-40 w-40 shrink-0 rounded-full object-cover" />
        <div className="flex-1">
          <p className="text-sm text-muted">{m.titulo}</p>
          <h1 className="mt-1 text-3xl font-semibold tracking-tight">Especialista en {m.esp[0]}</h1>
          <p className="mt-1 text-lg text-muted">{m.nombre}</p>
          <div className="mt-5 flex flex-wrap justify-center gap-3 sm:justify-start">
            <Link href="/paciente/citas"><Button><Calendar size={15} /> Solicitá tu turno</Button></Link>
            <Link href="/paciente/chat"><Button variant="secondary"><MessageCircle size={15} /> Hacer una consulta</Button></Link>
          </div>
        </div>
      </div>

      <div className="mt-8 border-t border-line pt-6">
        <h2 className="mb-3 text-sm font-semibold uppercase tracking-wide text-muted">Estudios y servicios</h2>
        <ul className="grid gap-2 sm:grid-cols-3">{m.servicios.map((x) => <li key={x} className="flex items-center gap-2 rounded-lg border border-line bg-surface-2 px-3 py-2 text-sm font-medium"><Check size={16} className="text-accent" />{x}</li>)}</ul>
      </div>

      <div className="mt-8 grid gap-8 border-t border-line pt-6 sm:grid-cols-2">
        <div>
          <h2 className="mb-3 text-sm font-semibold uppercase tracking-wide text-muted">Contacto</h2>
          <ul className="space-y-3 text-sm">
            <li className="flex gap-3"><MapPin size={17} className="mt-0.5 shrink-0 text-muted" /><span>{m.clinica}<br /><span className="text-muted">{m.ciudad}</span></span></li>
            <li className="flex gap-3"><Phone size={17} className="mt-0.5 shrink-0 text-muted" /><span>WhatsApp {m.tel}</span></li>
          </ul>
        </div>
        <div>
          <h2 className="mb-3 text-sm font-semibold uppercase tracking-wide text-muted">Trayectoria y formación</h2>
          <ul className="space-y-2 text-sm">
            {m.trayectoria.map(([t, d]) => <li key={t} className="flex gap-3"><Briefcase size={17} className="mt-0.5 shrink-0 text-muted" /><span>{t}<br /><span className="text-muted">{d}</span></span></li>)}
            {m.formacion.map((f) => <li key={f} className="flex gap-3"><GraduationCap size={17} className="mt-0.5 shrink-0 text-muted" />{f}</li>)}
          </ul>
        </div>
      </div>
    </section>
  )
}

function Tarjeta({ m }: { m: Medico }) {
  return (
    <div className="rounded-card border border-line bg-surface p-5">
      <p className="font-semibold">{m.nombre}</p><p className="text-sm text-muted">{m.clinica}</p>
      <div className="my-3 flex flex-wrap gap-1">{m.esp.map((e) => <Badge key={e}>{e}</Badge>)}</div>
      <Link href="/paciente/citas"><Button>Sacar turno</Button></Link>
    </div>
  )
}

export default async function Home() {
  // Un solo médico: se muestra su perfil. Con más de uno: directorio. Mismo origen de datos.
  const activos = await listarProfesionalesPublicos()
  return (
    <div className="min-h-screen">
      <header className="flex items-center justify-between border-b border-line bg-surface px-6 py-4">
        <span className="flex items-center gap-2 text-lg font-semibold"><HeartPulse className="text-accent" /> CardioApp</span>
        <nav className="flex items-center gap-3 text-sm"><ThemeToggle /><Link href="/login"><Button variant="secondary">Iniciar sesión</Button></Link><Link href="/registro"><Button>Registrarme</Button></Link></nav>
      </header>
      <main className="mx-auto max-w-4xl px-6 py-10">
        {activos.length === 0 ? <p className="rounded-card border border-line bg-surface p-6 text-muted">Todavía no hay profesionales publicados.</p> : activos.length === 1 ? <Perfil m={activos[0]} /> : (
          <>
            <h1 className="mb-4 text-2xl font-semibold">Nuestros médicos</h1>
            <div className="grid gap-4 sm:grid-cols-2">{activos.map((m) => <Tarjeta key={m.id} m={m} />)}</div>
          </>
        )}
      </main>
      {!supabaseConfigurado && <footer className="mx-auto max-w-4xl px-6 pb-10 text-xs text-muted">
        <p className="border-t border-line pt-4">Accesos de la maqueta (se quitan en producción):{' '}
          <Link className="text-primary underline" href="/admin">Administrador</Link> · <Link className="text-primary underline" href="/profesional">Profesional</Link> · <Link className="text-primary underline" href="/paciente">Paciente</Link></p>
      </footer>}
    </div>
  )
}
