import { useState } from 'react'
import { demoCredentials } from './demoCredentials.js'
import Management from './Management.jsx'

export default function Demo({ PageHeader }) {
  const [scenario,setScenario] = useState('success')
  const [demo,setDemo] = useState(() => demoCredentials('success'))
  return <>
    <Management key={scenario} demo={demo} PageHeader={PageHeader} onBack={() => window.location.assign('/')} />
    <aside style={{ textAlign:'center', padding:12, fontSize:13 }}>
      <label>Демо · код 482163 · <select value={scenario} onChange={event => {
        setScenario(event.target.value)
        setDemo(demoCredentials(event.target.value))
      }}>
        <option value="success">Успіх</option>
        <option value="wrong">Неправильний пароль</option>
        <option value="denied">Немає верифікації</option>
        <option value="conflict">Конфлікт</option>
        <option value="offline">Без мережі</option>
        <option value="server">Помилка сервера</option>
      </select></label>
    </aside>
  </>
}
