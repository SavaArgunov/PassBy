import { useState } from 'react'
import Orders from '../../Orders.jsx'
import ActivityScreen from './ActivityScreen.jsx'
import ActivityDetails from './ActivityDetails.jsx'
import { relatedScreen } from './activityModel.js'

export default function ActivityFlow({ source, initialTab = 'parcels', initialRole, granted, account, demo,
  userId, onBack, onSignIn: signIn, onSignOut, PageHeader, Button, Footer }) {
  const [tab, setTab] = useState(initialTab)
  const [role, setRole] = useState(granted.includes(initialRole) ? initialRole : granted[0] ?? 'sender')
  const [filter, setFilter] = useState('all')
  const [routes, setRoutes] = useState([])
  const route = routes.at(-1)
  const demoEnabled = import.meta.env.DEV && demo
  const onSignIn = signIn && (() => signIn(tab))
  function openDetail(screen, id, item) {
    setRoutes(current => [...current, { screen, id, item }])
  }
  function navigate(action, item, selectedRole = role) {
    if (source.server) {
      const screen = action === 'parcel-details' ? 'shipment' : action
      const id = action === 'chat' ? item?.interactionContextId : action === 'deal' ? item?.activeDealId : item?.id
      if (!id || !['shipment','order-details','chat','deal'].includes(screen)) return false
      openDetail(screen, id, item)
      return true
    }
    const target = relatedScreen(action, item, selectedRole, granted)
    if (!target) return false
    if (['deal','chat'].includes(target.screen) && !demoEnabled) return false
    setRoutes([target])
    return true
  }

  const backToActivity = () => setRoutes(current => current.slice(0, -1))
  if (!source.server && (route?.screen === 'deal' || route?.screen === 'chat')) {
    const isChat = route.screen === 'chat'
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
  if (route && !source.server) return <Orders account={account} initialScreen={route.screen} initialRole={route.role}
    initialParcelId={route.parcelId} initialOrderId={route.orderId} store={source.ordersStore}
    allowedRoles={granted} onReturnToActivity={backToActivity} onBack={backToActivity} />

  return <>
    <ActivityScreen key={`${tab}:${role}:${filter}`} hidden={Boolean(route)}
      {...{ source, tab, setTab, role, filter, setFilter, granted, navigate, onBack, onSignIn, onSignOut, PageHeader, Button, Footer }}
      selectRole={value => { if (value !== role) { setRole(value); setFilter('all') } }} hasDealScreen={demoEnabled || source.server} />
    {route && <ActivityDetails key={`${routes.length}:${route.screen}:${route.id}`}
      route={route} source={source} userId={userId} onBack={backToActivity} onSignIn={onSignIn}
      navigate={openDetail} PageHeader={PageHeader} Button={Button} />}
  </>
}
