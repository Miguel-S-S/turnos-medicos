import Link from 'next/link'
import { redirect } from 'next/navigation'
import { HeartPulse, LogOut } from 'lucide-react'
import { BottomNav } from '@/components/bottom-nav'
import { ThemeToggle } from '@/components/theme-toggle'
import { requireRol } from '@/lib/auth'

export default async function Layout({ children }: { children: React.ReactNode }) {
  const s = await requireRol('paciente')
  if (s) {
    // Sin ficha o sin profesional elegido: completar el alta primero.
    const { data: pac } = await s.supabase.from('pacientes').select('id, pacientes_profesionales(profesional_id)').eq('user_id', s.user.id).maybeSingle()
    if (!pac || !pac.pacientes_profesionales?.length) redirect('/onboarding')
  }
  return (
    <div className="mx-auto flex min-h-screen max-w-md flex-col border-x border-line bg-app sm:my-0">
      <header className="flex items-center justify-between bg-primary px-4 py-3 text-primary-fg">
        <Link href="/" className="flex items-center gap-2 font-semibold"><HeartPulse size={20} /> CardioApp</Link>
        <div className="flex items-center gap-2">
          <ThemeToggle />
          {s && <form action="/auth/signout" method="post"><button aria-label="Cerrar sesión" title="Cerrar sesión" className="rounded-lg p-2 hover:bg-white/10"><LogOut size={16} /></button></form>}
        </div>
      </header>
      <main className="flex-1 space-y-4 p-4">{children}</main>
      <BottomNav />
    </div>
  )
}
