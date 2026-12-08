import { redirect } from 'next/navigation'
import { supabaseConfigurado } from './supabase/config'
import { createClient } from './supabase/server'

export type Rol = 'admin' | 'profesional' | 'paciente'
export type Perfil = { rol: Rol; nombre: string; apellido: string; activo: boolean }

export const rutaPorRol = (rol?: Rol | null) =>
  rol === 'admin' ? '/admin' : rol === 'profesional' ? '/profesional' : rol === 'paciente' ? '/paciente' : '/login'

/** Usuario autenticado y su perfil (null si no hay sesión). Usa getUser(): valida el token con Supabase. */
export async function getSesion() {
  const supabase = await createClient()
  const { data: { user } } = await supabase.auth.getUser()
  if (!user) return null
  const { data: perfil } = await supabase.from('perfiles').select('rol, nombre, apellido, activo').eq('id', user.id).maybeSingle()
  return { supabase, user, perfil: perfil as Perfil | null }
}

/** Exige sesión con el rol indicado. Sin Supabase configurado (maqueta) deja pasar. */
export async function requireRol(rol: Rol) {
  if (!supabaseConfigurado) return null
  const s = await getSesion()
  if (!s) redirect('/login')
  if (!s.perfil?.activo) redirect('/login?error=cuenta_inactiva')
  if (s.perfil.rol !== rol) redirect(rutaPorRol(s.perfil.rol))
  return s
}
