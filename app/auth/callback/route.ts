import { NextResponse } from 'next/server'
import { createClient } from '@/lib/supabase/server'

// Destino del enlace de confirmación de email (PKCE).
export async function GET(request: Request) {
  const { searchParams, origin } = new URL(request.url)
  const code = searchParams.get('code')
  const next = searchParams.get('next') ?? '/ir'
  const destino = next.startsWith('/') && !next.startsWith('//') ? next : '/ir'
  if (code) {
    const supabase = await createClient()
    const { error } = await supabase.auth.exchangeCodeForSession(code)
    if (!error) return NextResponse.redirect(`${origin}${destino}`)
  }
  return NextResponse.redirect(`${origin}/login?error=enlace_invalido`)
}
