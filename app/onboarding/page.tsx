import Link from 'next/link'
import { redirect } from 'next/navigation'
import { HeartPulse } from 'lucide-react'
import { getSesion } from '@/lib/auth'
import { supabaseConfigurado } from '@/lib/supabase/config'
import { createClient } from '@/lib/supabase/server'
import { listarProfesionalesPublicos } from '@/lib/profesionales'
import { inputCls } from '@/components/ui'

async function crearFicha(formData: FormData) {
  'use server'
  const supabase = await createClient()
  const { error } = await supabase.rpc('registrar_mi_paciente', {
    p_nombre: String(formData.get('nombre') ?? '').trim(),
    p_apellido: String(formData.get('apellido') ?? '').trim(),
    p_dni: String(formData.get('dni') ?? '').replace(/\D/g, ''),
    p_fecha_nacimiento: String(formData.get('fecha_nacimiento') ?? '') || null,
    p_telefono: String(formData.get('telefono') ?? '').trim() || null,
  })
  if (error) redirect(`/onboarding?error=${error.code === '23505' ? 'dni' : 'ficha'}`)
  redirect('/onboarding')
}

async function elegir(formData: FormData) {
  'use server'
  if (formData.get('consentimiento') !== 'on') redirect('/onboarding?error=consentimiento')
  const supabase = await createClient()
  const { error } = await supabase.rpc('elegir_profesional', { p_profesional: String(formData.get('profesional') ?? '') })
  if (error) redirect('/onboarding?error=profesional')
  redirect('/paciente')
}

const errores: Record<string, string> = {
  dni: 'Ya existe un paciente con ese DNI. Pedile a tu profesional que te invite con tu correo.',
  ficha: 'No se pudieron guardar tus datos. Revisá el DNI (6 a 9 números) y la fecha.',
  consentimiento: 'Tenés que aceptar para que tu profesional pueda ver tu historia.',
  profesional: 'No se pudo elegir al profesional.',
}

export default async function Onboarding({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  if (!supabaseConfigurado) redirect('/')
  const s = await getSesion()
  if (!s) redirect('/login?next=/onboarding')
  if (s.perfil?.rol !== 'paciente') redirect('/ir')
  const { error } = await searchParams

  // Paciente invitado por su profesional: se vincula la ficha creada con su correo (ya confirmado).
  let { data: pac } = await s.supabase.from('pacientes').select('id, pacientes_profesionales(profesional_id)').eq('user_id', s.user.id).maybeSingle()
  if (!pac) {
    await s.supabase.rpc('vincular_mi_paciente')
    ;({ data: pac } = await s.supabase.from('pacientes').select('id, pacientes_profesionales(profesional_id)').eq('user_id', s.user.id).maybeSingle())
  }
  if (pac?.pacientes_profesionales?.length) redirect('/paciente')

  const profesionales = pac ? await listarProfesionalesPublicos() : []
  return (
    <main className="mx-auto flex min-h-screen max-w-md flex-col justify-center gap-6 p-6">
      <Link href="/" className="flex items-center gap-2 text-lg font-semibold"><HeartPulse className="text-accent" /> CardioApp</Link>
      {error && <p role="alert" className="rounded-lg bg-danger-soft p-3 text-sm text-danger">{errores[error] ?? 'Error.'}</p>}
      {!pac ? (
        <form action={crearFicha} className="space-y-4 rounded-xl border border-line bg-surface p-6">
          <h1 className="text-xl font-semibold">Completá tus datos</h1>
          <div className="grid grid-cols-2 gap-3">
            <label className="block text-sm">Nombre<input name="nombre" required defaultValue={s.perfil?.nombre} className={inputCls} /></label>
            <label className="block text-sm">Apellido<input name="apellido" required defaultValue={s.perfil?.apellido} className={inputCls} /></label>
          </div>
          <label className="block text-sm">DNI (solo números)<input name="dni" required inputMode="numeric" pattern="[0-9.]{6,11}" className={inputCls} /></label>
          <label className="block text-sm">Fecha de nacimiento<input name="fecha_nacimiento" type="date" required className={inputCls} /></label>
          <label className="block text-sm">Teléfono (opcional)<input name="telefono" type="tel" className={inputCls} /></label>
          <button className="w-full rounded-lg bg-primary px-4 py-2 text-sm font-medium text-primary-fg hover:opacity-90">Continuar</button>
        </form>
      ) : (
        <form action={elegir} className="space-y-4 rounded-xl border border-line bg-surface p-6">
          <h1 className="text-xl font-semibold">Elegí a tu profesional</h1>
          {profesionales.length === 0 && <p className="text-sm text-muted">Todavía no hay profesionales disponibles.</p>}
          <div className="space-y-2">
            {profesionales.map((p, i) => (
              <label key={p.id} className="flex cursor-pointer items-center gap-3 rounded-lg border border-line bg-surface-2 p-3 text-sm">
                <input type="radio" name="profesional" value={String(p.id)} required defaultChecked={i === 0} />
                <span><span className="font-medium">{p.nombre}</span><br /><span className="text-muted">{p.esp.join(', ')}</span></span>
              </label>
            ))}
          </div>
          <label className="flex items-start gap-2 text-sm"><input type="checkbox" name="consentimiento" className="mt-1" />
            <span>Autorizo a este profesional a ver mi historia clínica y los datos que cargue en la app. Puedo retirar la autorización cuando quiera.</span></label>
          <button disabled={profesionales.length === 0} className="w-full rounded-lg bg-primary px-4 py-2 text-sm font-medium text-primary-fg hover:opacity-90 disabled:opacity-50">Confirmar</button>
        </form>
      )}
    </main>
  )
}
