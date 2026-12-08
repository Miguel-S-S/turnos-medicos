import { createServerClient } from '@supabase/ssr'
import { cookies } from 'next/headers'
import { SUPABASE_KEY, SUPABASE_URL } from './config'

/** Cliente de Supabase con la sesión del usuario (cookies). Todo pasa por RLS. */
export async function createClient() {
  const cookieStore = await cookies()
  return createServerClient(SUPABASE_URL!, SUPABASE_KEY!, {
    cookies: {
      getAll: () => cookieStore.getAll(),
      setAll(list) {
        try {
          list.forEach(({ name, value, options }) => cookieStore.set(name, value, options))
        } catch {
          // En Server Components no se pueden escribir cookies: el proxy renueva la sesión.
        }
      },
    },
  })
}
