import { useCallback, useState } from 'react'
import { activeChats, dateText, dimensionsText, filterOrders, filters, orderAvailability, orderStatus, rewardText, roles } from './activityModel.js'
import { HttpError } from '../../api/httpClient.js'
import { useActivityPages } from './useActivityPages.js'
import './activity.css'

export const tabs = [['parcels', 'Посилки'], ['orders', 'Замовлення'], ['chats', 'Чати']]

const paths = {
  box: 'M3 7l9-5 9 5v10l-9 5-9-5z M3 7l9 5 9-5 M12 12v10 M7.5 4.5l9 5',
  orders: 'M8 5H4v16h16V5h-4 M8 3h8v5H8z M8 12h8m-8 4h6',
  chat: 'M5 17l-2 4 5-2a9 9 0 1 0-3-2z M8 10h8m-8 4h5',
  pin: 'M20 10c0 6-8 12-8 12S4 16 4 10a8 8 0 0 1 16 0z M15 10a3 3 0 1 1-6 0 3 3 0 0 1 6 0z',
  car: 'M3 17h18v-6l-3-6H6l-3 6z M3 11h18 M5 17v3m14-3v3 M7 14h1m8 0h1',
  clock: 'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z M12 7v5l3 2',
  pencil: 'm4 16-1 5 5-1L21 7l-4-4z M15 5l4 4',
  scale: 'M12 3v17m-5 0h10M5 7h14 M5 7l-3 6h6z M19 7l-3 6h6z',
  ruler: 'm3 15 12-12 6 6L9 21z M7 11l2 2m1-5 2 2m1-5 2 2',
  info: 'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0z M12 11v6m0-10v1',
  lock: 'M6 10h12v11H6z M8 10V7a4 4 0 1 1 8 0v3',
  chevron: 'm9 6 6 6-6 6',
  filter: 'M4 6h16M7 12h10m-7 6h4',
}

function Icon({ name, size = 20 }) {
  return <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true">
    <path d={paths[name]} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
  </svg>
}

function Segmented({ label, options, selected, onChange, allowed }) {
  return <div className="segmented ma-segments" role="group" aria-label={label}>
    {options.map(([value, name]) => <button key={value} type="button"
      className={value === selected ? 'selected' : ''}
      aria-pressed={value === selected} disabled={allowed && !allowed.includes(value)}
      onClick={() => onChange(value)}>{name}</button>)}
  </div>
}

function Empty({ icon, title, children }) {
  return <section className="ma-card ma-empty">
    <span className="ma-empty-icon"><Icon name={icon} size={24} /></span>
    <h2>{title}</h2>
    <p>{children}</p>
  </section>
}

function ParcelCard({ item, canChange, server, navigate }) {
  return <article className="ma-card ma-parcel">
    <h2>{item.name}</h2>
    {item.description && <p>{item.description}</p>}
    <div className="ma-measures">
      <span><Icon name="scale" size={16} />{item.weight ? `${item.weight} кг` : 'Вагу не вказано'}</span>
      <span><Icon name="ruler" size={16} />{dimensionsText(item) ?? 'Габарити не вказано'}</span>
    </div>
    {canChange && <div className="ma-parcel-actions">
      <button type="button" onClick={() => navigate('edit-parcel', item)}><Icon name="pencil" size={16} />Редагувати</button>
      <button type="button" onClick={() => navigate('create-order', item, 'sender')}>+ Створити замовлення →</button>
    </div>}
    {server && <div className="ma-parcel-actions">
      <button type="button" onClick={() => navigate('parcel-details', item)}>Деталі посилки</button>
    </div>}
  </article>
}

const availabilityLabels = {
  available: 'Доступний', 'in-deal': 'Недоступний (активна угода)', fulfilled: 'Виконано',
  draft: 'Недоступний', cancelled: 'Недоступний', unavailable: 'Недоступний', unknown: 'Доступність невідома',
}
const visibilityLabels = { published: 'Публічний', private: 'Приватний', draft: 'Чернетка', cancelled: 'Скасований' }

function OrderCard({ item, Button, navigate, hasDealScreen }) {
  const status = orderStatus(item)
  const availability = orderAvailability(item)
  const sender = item.role === 'sender'
  const shipment = item.shipment
  const capacity = sender ? shipment : item
  const date = dateText(item.date ?? item.createdAt)
  const facts = capacity && [
    capacity.weight && `${sender ? '' : 'До '}${capacity.weight} кг`, dimensionsText(capacity),
  ].filter(Boolean).join(' · ')
  const canOpenDeal = hasDealScreen && item.activeDealId != null && availability === 'in-deal'
  return <article className="ma-card ma-order">
    <div className="ma-badges">
      <span className={`ma-pill ma-${status}`}>{visibilityLabels[status] ?? 'Статус невідомий'}</span>
      <span className={`ma-pill ma-${availability}`}>
        {availability === 'available' && <span className="ma-dot" />}
        {availability === 'in-deal' && <Icon name="lock" size={14} />}
        {availabilityLabels[availability]}
      </span>
    </div>
    <h2><Icon name={sender ? 'pin' : 'car'} />{item.from && item.to ? `${item.from} → ${item.to}` : 'Маршрут не вказано'}</h2>
    <span className="ma-date"><Icon name="clock" size={17} />{date && !item.date ? `Створено: ${date}` : date ?? 'Час не вказано'}</span>
    <div className="ma-cargo">
      <Icon name="box" size={16} />
      <div>{sender && <b>{shipment?.name ?? 'Посилку не вказано'}</b>}{(!sender || facts) && <span>{facts || 'Обмеження не вказано'}</span>}</div>
    </div>
    <p className="ma-reward">Винагорода: {rewardText(item)}</p>
    <div className="ma-order-action"><Button type="button" onClick={() => navigate(canOpenDeal ? 'deal' : 'order-details', item)}>
      {canOpenDeal ? 'Перейти до угоди →' : 'Деталі'}
    </Button></div>
  </article>
}

function ChatCard({ item, navigate }) {
  const initials = item.counterpartyName?.split(/\s+/).slice(0, 2).map(word => word[0]).join('').toUpperCase()
  return <button className="ma-card ma-chat" type="button" onClick={() => navigate('chat', item)}>
    <span className="ma-avatar" aria-hidden="true">{initials || '•'}</span>
    <span className="ma-chat-main"><b>{item.counterpartyName ?? `Чат №${item.interactionContextId}`}</b>
      {item.counterpartyRole && <small>{item.counterpartyRole}</small>}
      {item.lastMessage && <span className={item.unreadCount > 0 ? 'ma-unread-text' : ''}>{item.lastMessage}</span>}
      {item.previewUnavailable && <small>Останнє повідомлення недоступне</small>}
    </span>
    <span className="ma-chat-meta"><small>{dateText(item.lastMessageAt, true)}</small>
      {item.unreadCount > 0 && <span className="ma-unread" aria-label={`Непрочитаних: ${item.unreadCount}`}>{item.unreadCount}</span>}
    </span>
    <Icon name="chevron" size={17} />
  </button>
}

export function ActivityPageStatus({ state, Button, onSignIn }) {
  if (state.busy) return <p role="status" className="ma-note">Завантажуємо активність…</p>
  if (state.error) {
    const sessionExpired = state.error.status === 401
    return <div className="ma-card ma-error" role="alert">
      <p>{state.error instanceof HttpError ? state.error.message : 'Не вдалося завантажити активність.'}</p>
      <Button kind="secondary" type="button" onClick={sessionExpired ? onSignIn : state.retry}>
        {sessionExpired ? 'Увійти повторно' : 'Спробувати ще раз'}
      </Button>
    </div>
  }
  return state.hasMore && <Button kind="secondary" type="button" onClick={state.loadMore}>Показати ще</Button>
}

export default function ActivityScreen({ source, tab, setTab, role, selectRole, filter, setFilter, granted, hidden,
  navigate, onBack, onSignIn, onSignOut, PageHeader, Button, Footer, hasDealScreen }) {
  const [showFilters, setShowFilters] = useState(false)
  const [notice, setNotice] = useState('')

  const sender = granted.includes('sender')
  const allowed = tab === 'parcels' ? sender : tab === 'orders' ? granted.includes(role) : granted.length > 0
  const load = useCallback(async (page, signal) => {
    if (!allowed) return { items:[], hasMore:false }
    if (source.server) return source.loadPage(tab, { page, role, filter, signal })
    if (tab === 'orders') {
      const [orders, parcels] = await Promise.all([source.listOrders(signal), source.listParcels(signal)])
      const items = filterOrders(orders, role, filter, granted).map(item =>
        ({ ...item, shipment:item.shipment ?? parcels.find(parcel => parcel.id === item.parcelId) }))
      return { items, hasMore:false }
    }
    const items = tab === 'parcels' ? await source.listParcels(signal) : activeChats(await source.listChats(signal))
    return { items, hasMore:false }
  // The keyed screen remounts for a new tab, role or filter.
  }, [source, tab, role, filter, granted, allowed])
  const state = useActivityPages(load)
  const canCreate = !source.server && allowed && tab !== 'chats'
  function open(action, item, targetRole) {
    if (!navigate(action, item, targetRole)) setNotice(action === 'chat'
      ? 'Перехід до чату ще не підключено.' : 'Ця дія зараз недоступна.')
  }

  return <main className="screen ma-screen" hidden={hidden}>
    <PageHeader title="Моя активність" back={onBack} backIcon="/figma-assets/profile-imgArrow.svg" />
    {tab === 'orders' && <button type="button" className={`ma-filter-button ${filter !== 'all' ? 'ma-filter-active' : ''}`}
      aria-label="Фільтри замовлень" aria-expanded={showFilters} onClick={() => setShowFilters(value => !value)}><Icon name="filter" /></button>}
    <div className="ma-content">
      <Segmented label="Розділи активності" options={tabs} selected={tab}
        onChange={value => { setNotice(''); setShowFilters(false); setTab(value) }} />
      {tab === 'orders' && <>
        <Segmented label="Роль у замовленнях" options={roles} selected={role} allowed={granted} onChange={selectRole} />
        {showFilters && <div className="ma-card ma-filter-panel">
          <label>Статус замовлення <select value={filter} onChange={event => { setFilter(event.target.value); setShowFilters(false) }}>
            {filters.map(([value, label]) => <option value={value} key={value}>{label}</option>)}
          </select></label>
          <button type="button" onClick={() => { setFilter('all'); setShowFilters(false) }}>Скинути фільтр</button>
        </div>}
      </>}
      {notice && <p role="status" className="ma-note">{notice}</p>}
      {!allowed ? <Empty icon={tab === 'parcels' ? 'box' : 'orders'} title="Роль недоступна">
        {tab === 'parcels' ? 'Для перегляду посилок потрібна роль замовника.' : 'Для цього розділу потрібна активна серверна роль.'}
      </Empty> : <>
        {tab === 'parcels' && state.items.length > 0 && <>
          <p className="ma-note"><Icon name="info" size={18} />{source.server
            ? 'Збережені картки ваших вантажів. Відкрийте картку, щоб переглянути дані посилки.'
            : 'Збережені картки ваших вантажів. Оберіть будь-яку посилку, щоб створити нове замовлення на доставку.'}</p>
          {state.items.map(item => <ParcelCard key={item.id} item={item} canChange={sender && !source.server} server={source.server} navigate={open} />)}
        </>}
        {tab === 'orders' && state.items.map(item => <OrderCard key={item.id} item={item} Button={Button} navigate={open} hasDealScreen={hasDealScreen} />)}
        {tab === 'chats' && state.items.map(item => <ChatCard key={item.interactionContextId} item={item} navigate={open} />)}
        {!state.items.length && !state.busy && !state.error && <ActivityEmpty {...{ tab, role, filter, Button }}
          server={source.server} reset={() => setFilter('all')} />}
        <ActivityPageStatus state={state} Button={Button} onSignIn={onSignIn} />
      </>}
    </div>
    <div className="ma-bottom">
      {canCreate && !state.busy && !state.error && <Button type="button" className="wide" onClick={() => open(tab === 'parcels' ? 'add-parcel' : 'create-order')}>
        {tab === 'parcels' ? '+ Додати посилку' : '+ Створити замовлення'}
      </Button>}
      {source.server && onSignOut && <button className="ma-sign-out" type="button" onClick={onSignOut}>Вийти із серверного акаунта</button>}
      <Footer text="PassBy • З’єднуємо відправників і тих, кому зручно доставити дорогою" />
    </div>
  </main>
}

function ActivityEmpty({ tab, role, filter, Button, server, reset }) {
  if (tab === 'parcels') return <Empty icon="box" title="Ще немає посилок">{server
    ? 'Ваші збережені посилки з’являться тут.'
    : 'Додайте посилку, щоб зберегти її дані й швидко створити замовлення на доставку.'}</Empty>
  if (tab === 'chats') return <Empty icon="chat" title="Немає активних чатів">
    Коли ви почнете листування щодо доставки, розмова з’явиться тут.
  </Empty>
  if (filter !== 'all') return <><Empty icon="orders" title="Немає замовлень за фільтром">Змініть статус або скиньте фільтр.</Empty>
    <Button type="button" kind="secondary" onClick={reset}>Скинути фільтр</Button></>
  return <Empty icon="orders" title="Ще немає замовлень">
    {role === 'courier' ? 'У ролі кур’єра тут з’являться ваші замовлення на поїздки.' : 'У ролі замовника тут з’являться ваші замовлення на доставку.'}
  </Empty>
}
