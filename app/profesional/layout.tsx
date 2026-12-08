import { Shell } from '@/components/shell'
import { requireRol } from '@/lib/auth'

export default async function Layout({ children }: { children: React.ReactNode }) {
  const s = await requireRol('profesional')
  const nombre = s?.perfil ? `${s.perfil.nombre} ${s.perfil.apellido}`.trim() : undefined
  return <Shell role="profesional" userName={nombre}>{children}</Shell>
}
