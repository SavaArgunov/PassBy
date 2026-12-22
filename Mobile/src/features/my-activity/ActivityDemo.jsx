import { useMemo, useState } from 'react'
import ActivityFlow from './ActivityFlow.jsx'
import { createDemoActivitySource } from './demoActivitySource.js'

export default function ActivityDemo(ui) {
  const params = new URLSearchParams(window.location.search)
  const [scenario, setScenario] = useState(() => ['empty', 'error'].includes(params.get('scenario')) ? params.get('scenario') : 'filled')
  const [settings, setSettings] = useState(false)
  const source = useMemo(() => createDemoActivitySource(scenario), [scenario])
  const tab = ['orders', 'chats'].includes(params.get('tab')) ? params.get('tab') : 'parcels'
  const role = params.get('role') === 'courier' ? 'courier' : 'sender'
  return <div className="ma-demo">
    <ActivityFlow key={scenario} source={source} initialTab={tab} initialRole={role} granted={['sender', 'courier']}
      demo onBack={() => setSettings(true)} {...ui} />
    <button className="ma-demo-menu" type="button" aria-expanded={settings} onClick={() => setSettings(value => !value)}>Демо</button>
    {settings && <aside className="ma-card ma-demo-options" aria-label="Демонстраційні налаштування">
      <label>Сценарій <select value={scenario} onChange={event => { setScenario(event.target.value); setSettings(false) }}>
        <option value="filled">З даними</option><option value="empty">Порожні списки</option><option value="error">Помилка завантаження</option>
      </select></label>
      <button type="button" onClick={() => setSettings(false)}>Закрити</button>
    </aside>}
  </div>
}
