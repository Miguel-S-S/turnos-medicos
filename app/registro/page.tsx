import Link from 'next/link'
import { redirect } from 'next/navigation'
import { headers } from 'next/headers'
import { HeartPulse } from 'lucide-react'
import { createClient } from '@/lib/supabase/server'
import { supabaseConfigurado } from '@/lib/supabase/config'
import { inputCls } from '@/components/ui'

async function registrar(formData: FormData) {
  'use server'
  const password = String(formData.get('password') ?? '')
  if (password.length < 8) redirect('/registro?error=clave')
  const h = await headers()
  const host = h.get('x-forwarded-host') ?? h.get('host')
  const proto = h.get('x-forwarded-proto') ?? 'https'
  const supabase = await createClient()
  const { data, error } = await supabase.auth.signUp({
    email: String(formData.get('email') ?? '').trim(),
    password,
    options: {
      data: { nombre: String(formData.get('nombre') ?? '').trim(), apellido: String(formData.get('apellido') ?? '').trim() },
      emailRedirectTo: `${proto}://${host}/auth/callback?next=/onboarding`,
    },
  })
  if (error) redirect('/registro?error=registro')
  redirect(data.session ? '/onboarding' : '/login?error=confirmar')
}

const errores: Record<string, string> = {
  clave: 'La contraseña debe tener al menos 8 caracteres.',
  registro: 'No se pudo crear la cuenta. Si ya tenés una, ingresá desde el login.',
}

export default async function Registro({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const { error } = await searchParams
  return (
    <main className="mx-auto flex min-h-screen max-w-sm flex-col justify-center gap-6 p-6">
      <Link href="/" className="flex items-center gap-2 text-lg font-semibold"><HeartPulse className="text-accent" /> CardioApp</Link>
      {!supabaseConfigurado ? (
        <p className="rounded-lg border border-line bg-surface p-4 text-sm text-muted">Modo maqueta: el registro se habilita al configurar Supabase.</p>
      ) : (
        <form action={registrar} className="space-y-4 rounded-xl border border-line bg-surface p-6">
          <h1 className="text-xl font-semibold">Crear cuenta de paciente</h1>
          {error && <p role="alert" className="rounded-lg bg-danger-soft p-3 text-sm text-danger">{errores[error] ?? 'Error.'}</p>}
          <div className="grid grid-cols-2 gap-3">
            <label className="block text-sm">Nombre<input name="nombre" required className={inputCls} /></label>
            <label className="block text-sm">Apellido<input name="apellido" required className={inputCls} /></label>
          </div>
          <label className="block text-sm">Correo<input name="email" type="email" required autoComplete="email" className={inputCls} /></label>
          <label className="block text-sm">Contraseña (mínimo 8)<input name="password" type="password" required minLength={8} autoComplete="new-password" className={inputCls} /></label>
          <button className="w-full rounded-lg bg-primary px-4 py-2 text-sm font-medium text-primary-fg hover:opacity-90">Crear cuenta</button>
          <p className="text-center text-sm text-muted">¿Ya tenés cuenta? <Link className="text-primary underline" href="/login">Ingresar</Link></p>
        </form>
      )}
    </main>
  )
}
