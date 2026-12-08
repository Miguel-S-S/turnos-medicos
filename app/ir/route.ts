import { NextResponse } from 'next/server'
import { getSesion, rutaPorRol } from '@/lib/auth'
import { supabaseConfigurado } from '@/lib/supabase/config'

// Lleva a cada usuario a su pantalla según el rol.
export async function GET(request: Request) {
  if (!supabaseConfigurado) return NextResponse.redirect(new URL('/', request.url))
  const s = await getSesion()
  return NextResponse.redirect(new URL(s ? rutaPorRol(s.perfil?.rol) : '/login', request.url))
}
