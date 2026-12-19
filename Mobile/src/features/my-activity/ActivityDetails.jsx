import { useCallback } from 'react'
import { ActivityPageStatus } from './ActivityScreen.jsx'
import { dateText, dimensionsText, orderAvailability, orderStatus, rewardText } from './activityModel.js'
import { useActivityPages } from './useActivityPages.js'

const statusLabels = {
  draft:'Чернетка', private:'Приватний', published:'Публічний', cancelled:'Скасований',
  Draft:'Чернетка', AwaitingPaymentMethodSelection:'Очікується вибір способу оплати',
  AwaitingPaymentAuthorization:'Очікується авторизація оплати', AwaitingHandover:'Очікується передавання',
  InTransit:'У дорозі', AwaitingPayout:'Очікується виплата', Fulfilled:'Виконано', Failed:'Припинено',
}

function ShipmentDetails({ item }) {
  return <section className="ma-card ma-detail">
    <h2>{item.name}</h2>
    {item.description && <p>{item.description}</p>}
    {item.weight != null && <p>Вага · {item.weight} кг</p>}
    {dimensionsText(item) && <p>Габарити · {dimensionsText(item)}</p>}
  </section>
}

function OrderDetails({ item, source, Button, navigate, onSignIn }) {
  const load = useCallback(async (_page, signal) => ({
    items:[item.role === 'courier' ? await source.getCourierOrder(item.id, signal) : item], hasMore:false,
  }), [item, source])
  const state = useActivityPages(load)
  const order = state.items[0]
  const capacity = order?.role === 'courier' ? [order.weight != null && `до ${order.weight} кг`, dimensionsText(order)].filter(Boolean).join(' · ') : null
  return <>
    {order && <>
      <section className="ma-card ma-detail">
        <h2>{order.from && order.to ? `${order.from} → ${order.to}` : 'Маршрут не вказано'}</h2>
        <p>Статус · {statusLabels[orderStatus(order)] ?? 'Невідомий'}</p>
        <p>Винагорода: {rewardText(order)}</p>
        {order.date ? <p>Відправлення · {dateText(order.date)}</p>
          : order.createdAt && <p>Створено · {dateText(order.createdAt)}</p>}
        {capacity && <p>Місткість · {capacity}</p>}
        {orderAvailability(order) === 'in-deal' && order.activeDealId && <Button type="button"
          onClick={() => navigate('deal', order.activeDealId)}>Перейти до угоди →</Button>}
      </section>
      {order.shipment && <ShipmentDetails item={order.shipment} />}
      <DetailsList kind="interactions" id={order.id} role={order.role} {...{ source, Button, navigate, onSignIn }} />
    </>}
    <ActivityPageStatus state={state} Button={Button} onSignIn={onSignIn} />
  </>
}

function DealDetails({ id, source, Button, onSignIn }) {
  const load = useCallback(async (_page, signal) => ({
    items:[await source.getDeal(id, signal)], hasMore:false,
  }), [source,id])
  const state = useActivityPages(load)
  const item = state.items[0]
  return <>
    {item && <section className="ma-card ma-detail">
      <h2>Угода №{item.id}</h2>
      <p>Статус · {statusLabels[item.status] ?? 'Невідомий'}</p>
      {item.createdAtUtc && <p>Створено · {dateText(item.createdAtUtc)}</p>}
      {item.terms?.finalPriceWithoutCommission != null && <p>Вартість без комісії · {item.terms.finalPriceWithoutCommission} {item.terms.currency}</p>}
    </section>}
    <ActivityPageStatus state={state} Button={Button} onSignIn={onSignIn} />
  </>
}

function DetailsList({ kind, id, role, source, Button, navigate, onSignIn, userId }) {
  const load = useCallback((page, signal) => {
    if (kind === 'interactions') return source.orderInteractions(id, role, page, signal)
    if (kind === 'deals') return source.interactionDeals(id, page, signal)
    return source.messages(id, page, signal)
  }, [kind,id,role,source])
  const state = useActivityPages(load)
  const isMessages = kind === 'messages'
  const isDeals = kind === 'deals'
  const title = isMessages ? 'Повідомлення' : isDeals ? 'Угоди' : 'Взаємодії'
  return <section className="ma-card ma-detail" aria-label={title}>
    <h2>{title}</h2>
    {isMessages && <p>Перегляд повідомлень. Найновіші вгорі.</p>}
    {state.items.map(item => isMessages
      ? <article key={item.id} className="ma-detail-row"><small>{item.authorId === userId ? 'Ви' : `Учасник №${item.authorId}`} · {dateText(item.sentAt)}</small><p>{item.text}</p></article>
      : <Button key={item.id} kind="secondary" type="button" onClick={() => navigate(isDeals ? 'deal' : 'chat',item.id)}>
        {isDeals ? `Угода №${item.id}${statusLabels[item.status] ? ` · ${statusLabels[item.status]}` : ''}` : `Чат №${item.id}`}
      </Button>)}
    {!state.items.length && !state.busy && !state.error && <p>{isMessages ? 'Повідомлень ще немає.' : isDeals ? 'Угод ще немає.' : 'Взаємодій ще немає.'}</p>}
    <ActivityPageStatus state={state} Button={Button} onSignIn={onSignIn} />
  </section>
}

export default function ActivityDetails({ route, source, userId, onBack, onSignIn, navigate, PageHeader, Button }) {
  const props = { source, Button, navigate, onSignIn, userId }
  const titles = { shipment:'Деталі посилки', 'order-details':'Деталі замовлення', chat:'Чат', deal:'Деталі угоди' }
  return <main className="screen ma-screen">
    <PageHeader title={titles[route.screen]} back={onBack} />
    <div className="ma-content">
      {route.screen === 'shipment' && <ShipmentDetails item={route.item} />}
      {route.screen === 'order-details' && <OrderDetails item={route.item} {...props} />}
      {route.screen === 'deal' && <DealDetails id={route.id} {...props} />}
      {route.screen === 'chat' && <>
        <p className="ma-note">Чат №{route.id}</p>
        <DetailsList kind="messages" id={route.id} {...props} />
        <DetailsList kind="deals" id={route.id} {...props} />
      </>}
    </div>
  </main>
}
