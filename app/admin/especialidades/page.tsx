import { Plus } from 'lucide-react'
import { Button, Card, PageHeader, Table } from '@/components/ui'
import { especialidades, medicos } from '@/data/mock'

export default function Page() {
  return (
    <>
      <PageHeader title="Especialidades" subtitle="Catálogo que usan los médicos y el directorio público" actions={<Button><Plus size={15} /> Nueva especialidad</Button>} />
      <Card>
        <Table head={['Especialidad', 'Médicos', 'Acciones']}
          rows={especialidades.map((e) => [e, String(medicos.filter((m) => m.esp.includes(e)).length), <div key={e} className="flex gap-2"><Button variant="secondary">Editar</Button><Button variant="danger">Eliminar</Button></div>])} />
      </Card>
    </>
  )
}
