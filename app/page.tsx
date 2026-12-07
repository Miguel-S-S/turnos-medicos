import Link from 'next/link'
import { Calendar, Clock, HeartPulse, Mail, MapPin, MessageCircle, Phone } from 'lucide-react'
import { Avatar, Badge, Button } from '@/components/ui'
import { ThemeToggle } from '@/components/theme-toggle'
import { medicos } from '@/data/mock'

type Medico = (typeof medicos)[number]

function Perfil({ m }: { m: Medico }) {
  return (
    <section className="rounded-card border border-line bg-surface p-6 sm:p-8">
      <div className="flex flex-col gap-6 sm:flex-row">
        <Avatar name={m.nombre.replace('Dra. ', '').replace('Dr. ', '')} size={96} />
        <div className="flex-1">
          <p className="text-sm text-muted">{m.titulo} · {m.matricula}</p>
          <h1 className="mt-1 text-3xl font-semibold tracking-tight">{m.nombre}</h1>
          <div className="mt-3 flex flex-wrap gap-2">{m.esp.map((e) => <Badge key={e} tone="primary">{e}</Badge>)}</div>
          <p className="mt-4 max-w-xl text-muted">{m.bio}</p>
          <div className="mt-5 flex flex-wrap gap-3"><Link href="/paciente/citas"><Button><Calendar size={15} /> Sacar turno</Button></Link><Link href="/paciente/chat"><Button variant="secondary"><MessageCircle size={15} /> Hacer una consulta</Button></Link></div>
        </div>
      </div>
      <div className="mt-8 grid gap-6 border-t border-line pt-6 sm:grid-cols-2">
        <ul className="space-y-3 text-sm">
          <li className="flex gap-3"><MapPin size={17} className="mt-0.5 text-muted" />{m.clinica}</li>
          <li className="flex gap-3"><Phone size={17} className="mt-0.5 text-muted" />{m.tel}</li>
          <li className="flex gap-3"><Mail size={17} className="mt-0.5 text-muted" />{m.mail}</li>
        </ul>
        <div>
          <p className="mb-2 flex items-center gap-2 text-sm font-medium"><Clock size={16} className="text-muted" /> Horarios de atención</p>
          <dl className="space-y-1 text-sm">{m.horarios.map(([d, h]) => <div key={d} className="flex justify-between border-b border-line py-1 last:border-0"><dt className="text-muted">{d}</dt><dd>{h}</dd></div>)}</dl>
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

export default function Home() {
  // Un solo médico: se muestra su perfil. Con más de uno: directorio. Mismo origen de datos.
  const activos = medicos.filter((m) => m.activo)
  return (
    <div className="min-h-screen">
      <header className="flex items-center justify-between border-b border-line bg-surface px-6 py-4">
        <span className="flex items-center gap-2 text-lg font-semibold"><HeartPulse className="text-accent" /> CardioApp</span>
        <nav className="flex items-center gap-3 text-sm"><ThemeToggle /><Button variant="secondary">Iniciar sesión</Button><Button>Registrarme</Button></nav>
      </header>
      <main className="mx-auto max-w-4xl px-6 py-10">
        {activos.length === 1 ? <Perfil m={activos[0]} /> : (
          <>
            <h1 className="mb-4 text-2xl font-semibold">Nuestros médicos</h1>
            <div className="grid gap-4 sm:grid-cols-2">{activos.map((m) => <Tarjeta key={m.id} m={m} />)}</div>
          </>
        )}
      </main>
      <footer className="mx-auto max-w-4xl px-6 pb-10 text-xs text-muted">
        <p className="border-t border-line pt-4">Accesos de la maqueta (se quitan en producción):{' '}
          <Link className="text-primary underline" href="/admin">Administrador</Link> · <Link className="text-primary underline" href="/profesional">Profesional</Link> · <Link className="text-primary underline" href="/paciente">Paciente</Link></p>
      </footer>
    </div>
  )
}
