import { useState } from 'react'
import Orders from '../../Orders.jsx'
import ActivityScreen from './ActivityScreen.jsx'
import { relatedScreen } from './activityModel.js'

export default function ActivityFlow({ source, initialTab = 'parcels', initialRole, granted, account, demo,
  onBack, renderDeal, renderChat, PageHeader, Button, Footer }) {
  const [tab, setTab] = useState(initialTab)
  const [role, setRole] = useState(granted.includes(initialRole) ? initialRole : granted[0] ?? 'sender')
  const [filter, setFilter] = useState('all')
  const [route, setRoute] = useState(null)
  const demoEnabled = import.meta.env.DEV && demo
  function navigate(action, item, selectedRole = role) {
    const target = relatedScreen(action, item, selectedRole, granted)
    if (!target) return false
    if (target.screen === 'deal' && !demoEnabled && !renderDeal) return false
    if (target.screen === 'chat' && !demoEnabled && !renderChat) return false
    setRoute(target)
    return true
  }

  const backToActivity = () => setRoute(null)
  if (route?.screen === 'deal' || route?.screen === 'chat') {
    const isChat = route.screen === 'chat'
    if (!demoEnabled) return (isChat ? renderChat : renderDeal)({ id: route.id, onBack: backToActivity })
    return <main className="screen ma-screen">
      <PageHeader title={isChat ? 'Чат' : 'Деталі угоди'} back={backToActivity} />
      <div className="ma-content">
        <section className="ma-card">
          <p>Демонстраційний перегляд</p>
          <h2>{isChat ? route.item.counterpartyName : `${route.item.from} → ${route.item.to}`}</h2>
          {isChat && <p>{route.item.lastMessage}</p>}
          <p>{isChat ? 'Взаємодія' : 'Угода'} · {route.id}</p>
        </section>
      </div>
    </main>
  }
  if (route) return <Orders account={account} initialScreen={route.screen} initialRole={route.role}
    initialParcelId={route.parcelId} initialOrderId={route.orderId} store={source.ordersStore}
    allowedRoles={granted} onReturnToActivity={backToActivity} onBack={backToActivity} />

  return <ActivityScreen {...{ source, tab, setTab, role, filter, setFilter, granted, navigate, onBack, PageHeader, Button, Footer }}
    selectRole={value => { if (value !== role) { setRole(value); setFilter('all') } }} hasDealScreen={demoEnabled || Boolean(renderDeal)} />
}
