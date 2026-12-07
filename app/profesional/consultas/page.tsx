import { ConsultaChat } from '@/components/consulta-chat'
import { Avatar, Badge, Button, Card, PageHeader } from '@/components/ui'
import { hilos } from '@/data/mock'

export default function Page() {
  return (
    <>
      <PageHeader title="Consultas" subtitle="Consultas a distancia de tus pacientes" />
      <div className="grid gap-5 lg:grid-cols-[300px_1fr_320px]">
        <Card title="Bandeja">
          <ul className="-m-2 divide-y divide-line">
            {hilos.map((h, i) => (
              <li key={h.id} className={`flex gap-3 rounded-lg p-3 ${i === 0 ? 'bg-primary-soft' : ''}`}>
                <Avatar name={h.paciente} />
                <div className="min-w-0 flex-1">
                  <div className="flex justify-between text-sm"><p className="truncate font-medium">{h.paciente}</p><span className="text-xs text-muted">{h.hora}</span></div>
                  <p className="truncate text-xs text-muted">{h.asunto}</p>
                  <div className="mt-1 flex items-center justify-between"><Badge tone={h.tono}>{h.estado}</Badge>{h.nuevo > 0 && <span className="rounded-full bg-accent px-1.5 text-[10px] font-semibold text-white">{h.nuevo}</span>}</div>
                </div>
              </li>
            ))}
          </ul>
        </Card>

        <ConsultaChat />

        <Card title="Historia clínica" action={<Badge tone="danger">Alerta</Badge>}>
          <dl className="space-y-3 text-sm">
            <div><dt className="text-xs text-muted">Paciente</dt><dd>José Luis Saucedo · 46 años · DNI 30.898.197</dd></div>
            <div><dt className="text-xs text-muted">Antecedentes</dt><dd className="mt-1 flex flex-wrap gap-1"><Badge>Hipertensión</Badge><Badge>Sedentarismo</Badge><Badge>Colesterol alto</Badge></dd></div>
            <div><dt className="text-xs text-muted">Medicación actual</dt><dd>Enalapril 10 mg · Atorvastatina 20 mg</dd></div>
            <div><dt className="text-xs text-muted">Última consulta</dt><dd>7 dic · Control de presión</dd></div>
            <div><dt className="text-xs text-muted">Últimos registros</dt><dd>Presión 145/92 · Pulso 88 · Peso 82,1 kg</dd></div>
            <div><dt className="text-xs text-muted">Estudios</dt><dd>ECG de reposo (5 dic) · Laboratorio (20 nov)</dd></div>
          </dl>
          <Button variant="secondary" className="mt-4 w-full justify-center">Abrir historia completa</Button>
        </Card>
      </div>
    </>
  )
}
