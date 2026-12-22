import { useState } from 'react'
import PaymentStatusPanel from './PaymentStatusPanel.jsx'
import { paymentDemoCases, paymentDemoFixture } from './paymentDemoFixtures.js'
import './agreement.css'

export default function PaymentDemo({ ui, onBack }) {
  const [scenario, setScenario] = useState('authorized')
  const [role, setRole] = useState('DeliveryRequester')
  const { PageHeader, Footer } = ui
  const fixture = paymentDemoFixture(scenario, role)
  return <div className="ag-feature"><main className="screen ag-screen ag-details">
    <PageHeader title="Демо · оплата" back={onBack} />
    <section className="ag-panel ag-payment-demo-controls">
      <h2>Тестові сценарії</h2>
      <p className="ag-payment-note">Синтетичні дані. Реальні кошти не резервуються, не списуються та не виплачуються.</p>
      <label>Роль
        <select value={role} onChange={event => setRole(event.target.value)}>
          <option value="DeliveryRequester">Замовник</option>
          <option value="Deliverer">Кур’єр</option>
          <option value="Receiver">Отримувач · без фінансового блоку</option>
        </select>
      </label>
      <label>Платіжний стан
        <select value={scenario} onChange={event => setScenario(event.target.value)}>
          {paymentDemoCases.map(item => <option value={item.id} key={item.id}>{item.label}</option>)}
        </select>
      </label>
    </section>
    <PaymentStatusPanel raw={fixture.raw} demoProviderResult={fixture.providerResult} />
    {role === 'Receiver' && <p className="ag-payment-note">Фінансовий блок доступний лише замовнику та кур’єру.</p>}
    <Footer />
  </main></div>
}
