import { medicos } from '@/data/mock'
import { supabaseConfigurado } from './supabase/config'
import { createClient } from './supabase/server'
import type { ProfesionalPublico } from './tipos'

/** Profesionales activos para la pantalla pública. Sin Supabase (maqueta) usa los datos de ejemplo. */
export async function listarProfesionalesPublicos(): Promise<ProfesionalPublico[]> {
  if (!supabaseConfigurado) return medicos.filter((m) => m.activo)
  const supabase = await createClient()
  const { data, error } = await supabase
    .from('profesionales')
    .select(`id, tratamiento, nombre, apellido, titulo, clinica, ciudad, whatsapp, telefono, foto_path, activo,
      profesional_especialidades ( especialidades ( nombre ) ),
      profesional_servicios ( nombre, orden, activo ),
      profesional_antecedentes ( tipo, titulo, detalle, orden )`)
    .eq('activo', true)
    .order('apellido')
  if (error || !data) return []
  const base = process.env.NEXT_PUBLIC_SUPABASE_URL
  return data.map((p) => {
    const ant = [...(p.profesional_antecedentes ?? [])].sort((a, b) => a.orden - b.orden)
    return {
      id: p.id,
      nombre: `${p.tratamiento} ${p.nombre} ${p.apellido}`,
      titulo: p.titulo,
      foto: p.foto_path ? `${base}/storage/v1/object/public/publico/${p.foto_path}` : '/profesional.jpg',
      esp: (p.profesional_especialidades ?? []).flatMap((e) => {
        const x = e.especialidades as unknown as { nombre: string } | { nombre: string }[] | null
        return Array.isArray(x) ? x.map((y) => y.nombre) : x ? [x.nombre] : []
      }),
      servicios: [...(p.profesional_servicios ?? [])].filter((s) => s.activo).sort((a, b) => a.orden - b.orden).map((s) => s.nombre),
      clinica: p.clinica ?? '',
      ciudad: p.ciudad ?? '',
      tel: p.whatsapp ?? p.telefono ?? '',
      trayectoria: ant.filter((a) => a.tipo === 'trayectoria').map((a) => [a.titulo, a.detalle ?? '']),
      formacion: ant.filter((a) => a.tipo === 'formacion').map((a) => a.titulo),
      activo: p.activo,
    }
  })
}
