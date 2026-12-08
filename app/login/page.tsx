import Link from 'next/link'
import { redirect } from 'next/navigation'
import { HeartPulse } from 'lucide-react'
import { createClient } from '@/lib/supabase/server'
import { supabaseConfigurado } from '@/lib/supabase/config'
import { inputCls } from '@/components/ui'

async function ingresar(formData: FormData) {
  'use server'
  const next = String(formData.get('next') ?? '')
  const supabase = await createClient()
  const { error } = await supabase.auth.signInWithPassword({
    email: String(formData.get('email') ?? '').trim(),
    password: String(formData.get('password') ?? ''),
  })
  if (error) redirect(`/login?error=credenciales${next ? `&next=${encodeURIComponent(next)}` : ''}`)
  redirect(next.startsWith('/') && !next.startsWith('//') ? next : '/ir')
}

const errores: Record<string, string> = {
  credenciales: 'Correo o contraseña incorrectos.',
  cuenta_inactiva: 'La cuenta está desactivada. Contactá al administrador.',
  confirmar: 'Revisá tu correo: te enviamos un enlace para confirmar la cuenta.',
}

export default async function Login({ searchParams }: { searchParams: Promise<{ error?: string; next?: string }> }) {
  const { error, next } = await searchParams
  return (
    <main className="mx-auto flex min-h-screen max-w-sm flex-col justify-center gap-6 p-6">
      <Link href="/" className="flex items-center gap-2 text-lg font-semibold"><HeartPulse className="text-accent" /> CardioApp</Link>
      {!supabaseConfigurado ? (
        <p className="rounded-lg border border-line bg-surface p-4 text-sm text-muted">
          Modo maqueta: Supabase no está configurado, por eso no hay inicio de sesión. Podés recorrer las pantallas desde el <Link className="text-primary underline" href="/">inicio</Link>.
        </p>
      ) : (
        <form action={ingresar} className="space-y-4 rounded-xl border border-line bg-surface p-6">
          <h1 className="text-xl font-semibold">Ingresar</h1>
          {error && <p role="alert" className="rounded-lg bg-danger-soft p-3 text-sm text-danger">{errores[error] ?? 'No se pudo ingresar.'}</p>}
          <input type="hidden" name="next" value={next ?? ''} />
          <label className="block text-sm">Correo<input name="email" type="email" required autoComplete="email" className={inputCls} /></label>
          <label className="block text-sm">Contraseña<input name="password" type="password" required autoComplete="current-password" className={inputCls} /></label>
          <button className="w-full rounded-lg bg-primary px-4 py-2 text-sm font-medium text-primary-fg hover:opacity-90">Ingresar</button>
          <p className="text-center text-sm text-muted">¿Sos paciente y no tenés cuenta? <Link className="text-primary underline" href="/registro">Registrate</Link></p>
        </form>
      )}
    </main>
  )
}
