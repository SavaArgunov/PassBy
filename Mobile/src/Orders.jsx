
import { useState } from 'react'
import { orderAvailability, orderStatus } from './features/my-activity/activityModel.js'
import './orders.css'

const emptyParcel = {
  name: '',
  weight: '',
  length: '',
  width: '',
  height: '',
  description: ''
}

const emptyOrder = {
  parcelId: '',
  from: '',
  to: '',
  date: '',
  weight: '',
  length: '',
  width: '',
  height: '',
  minPrice: '',
  maxPrice: '',
  visibility: 'public'
}

function load(key) {
  try {
    return JSON.parse(localStorage.getItem(key)) || []
  } catch {
    return []
  }
}

function Header({ title, onBack }) {
  return (
    <header className="mo-header">
      <div className="mo-brand">
        <img src="/passby-icon.png" alt="" />
        <b>PassBy</b>
      </div>
      <div className="mo-heading">
        <button onClick={onBack}>← Назад</button>
        <strong>{title}</strong>
      </div>
    </header>
  )
}

function Field({ label, ...props }) {
  return (
    <label className="mo-field">
      <span>{label}</span>
      <input {...props} />
    </label>
  )
}

export default function Orders({
  account,
  initialScreen = 'orders',
  initialRole = 'sender',
  initialParcelId,
  initialOrderId,
  store,
  allowedRoles,
  onReturnToActivity,
  onBack
}) {
  const ownerKey = account?.userId ? `user-${account.userId}` : account?.email || 'demo'
  const parcelKey = `passby-parcels:${ownerKey}`
  const orderKey = `passby-orders:${ownerKey}`

  const [screen, setScreen] = useState(initialScreen)
  const [role, setRole] = useState(initialRole)
  const [filter, setFilter] = useState('all')
  const [parcels, setParcels] = useState(() => store ? store.read('parcels') : load(parcelKey))
  const [orders, setOrders] = useState(() => store ? store.read('orders') : load(orderKey))
  const [parcel, setParcel] = useState(() => initialScreen === 'parcel-form'
    ? parcels.find(item => item.id === initialParcelId) ?? emptyParcel : emptyParcel)
  const [order, setOrder] = useState(() => ({ ...emptyOrder, parcelId: initialParcelId ?? '' }))
  const [editingParcel, setEditingParcel] = useState(initialScreen === 'parcel-form' ? initialParcelId ?? null : null)
  const [editingOrder, setEditingOrder] = useState(null)
  const [parcelReturn, setParcelReturn] = useState('parcels')
  const [selectedOrder, setSelectedOrder] = useState(() =>
    orders.find(item => item.id === initialOrderId && item.role === initialRole) ?? null)
  const [saveError, setSaveError] = useState('')

  function returnToOrders() {
    if (onReturnToActivity) onReturnToActivity()
    else setScreen('orders')
  }

  function returnFromParcel() {
    if (parcelReturn === 'order-form') setScreen(parcelReturn)
    else if (onReturnToActivity) onReturnToActivity()
    else setScreen(parcelReturn)
  }

  function updateParcels(next) {
    if (store) store.write('parcels', next)
    else localStorage.setItem(parcelKey, JSON.stringify(next))
    setParcels(next)
  }

  function updateOrders(next) {
    if (store) store.write('orders', next)
    else localStorage.setItem(orderKey, JSON.stringify(next))
    setOrders(next)
  }

  function changeParcel(key, value) {
    setParcel(current => ({ ...current, [key]: value }))
  }

  function changeOrder(key, value) {
    setOrder(current => ({ ...current, [key]: value }))
  }

  function createParcel(returnTo = 'parcels') {
    setEditingParcel(null)
    setParcel({ ...emptyParcel })
    setParcelReturn(returnTo)
    setScreen('parcel-form')
  }

  function saveParcel(e) {
    e.preventDefault()
    if (allowedRoles && !allowedRoles.includes('sender')) return

    const item = {
      ...parcel,
      id: editingParcel || crypto.randomUUID()
    }

    try {
      const current = store ? store.read('parcels') : parcels
      if (editingParcel && !current.some(value => value.id === item.id)) {
        setSaveError('Цю посилку більше не знайдено.')
        return
      }
      updateParcels(editingParcel ? current.map(value => value.id === item.id ? item : value) : [...current, item])
    } catch {
      setSaveError('Не вдалося зберегти посилку. Спробуйте ще раз.')
      return
    }
    setSaveError('')

    if (parcelReturn === 'order-form') {
      changeOrder('parcelId', item.id)
    }

    returnFromParcel()
  }

  function createOrder(parcelId = '') {
    setEditingOrder(null)
    setOrder({ ...emptyOrder, parcelId })
    setScreen('order-form')
  }

  function saveOrder(status) {
    if (allowedRoles && !allowedRoles.includes(role)) return
    if (status !== 'draft') {
      if (!order.from.trim() || !order.to.trim()) {
        alert('Вкажіть маршрут.')
        return
      }

      if (role === 'sender' && !order.parcelId) {
        alert('Оберіть або створіть посилку.')
        return
      }

      if (role === 'courier' && !order.date) {
        alert('Вкажіть дату та час відправлення.')
        return
      }
    }

    if (
      order.minPrice !== '' &&
      order.maxPrice !== '' &&
      Number(order.minPrice) > Number(order.maxPrice)
    ) {
      alert('Мінімальна ціна не може перевищувати максимальну.')
      return
    }

    const item = {
      ...order,
      id: editingOrder || crypto.randomUUID(),
      role,
      status
    }

    try {
      const current = store ? store.read('orders') : orders
      const matches = value => value.id === item.id && value.role === role
      if (editingOrder && !current.some(matches)) {
        setSaveError('Це замовлення більше не знайдено.')
        return
      }
      updateOrders(editingOrder ? current.map(value => matches(value) ? item : value) : [...current, item])
    } catch {
      setSaveError('Не вдалося зберегти замовлення. Спробуйте ще раз.')
      return
    }
    setSaveError('')

    setFilter('all')
    returnToOrders()
  }

  const visibleOrders = orders.filter(item =>
    item.role === role &&
    (
      filter === 'all' ||
      (filter === 'draft' && item.status === 'draft') ||
      (filter === item.visibility && item.status !== 'draft')
    )
  )

  const priceText = item => {
    if (item.minPrice && item.maxPrice) {
      return `${item.minPrice} – ${item.maxPrice} грн`
    }
    if (item.minPrice) return `від ${item.minPrice} грн`
    if (item.maxPrice) return `до ${item.maxPrice} грн`
    return 'Не вказано'
  }

  return (
    <main className="screen mo-screen">
      {saveError && ['parcel-form', 'order-form'].includes(screen) && <p className="error" role="alert">{saveError}</p>}

      {screen === 'parcels' && <>
        <Header title="Мої посилки" onBack={onBack} />

        <div className="mo-hint">
          ⓘ Збережені картки ваших вантажів.
          Оберіть будь-яку посилку, щоб створити
          нове замовлення на доставку.
        </div>

        {!parcels.length && (
          <div className="mo-empty">
            У вас поки немає посилок.
          </div>
        )}

        {parcels.map(item => (
          <article className="mo-card" key={item.id}>
            <h3>{item.name}</h3>
            <p>{item.description}</p>

            <div className="mo-tags">
              <span>⚖ {item.weight} кг</span>
              <span>
                {item.length}×{item.width}×{item.height} см
              </span>
            </div>

            <div className="mo-actions">
              <button onClick={() => {
                setParcel(item)
                setEditingParcel(item.id)
                setParcelReturn('parcels')
                setScreen('parcel-form')
              }}>
                Редагувати
              </button>

              <button onClick={() => {
                setRole('sender')
                createOrder(item.id)
              }}>
                + Створити замовлення →
              </button>
            </div>
          </article>
        ))}

        <button
          className="mo-primary mo-bottom"
          onClick={() => createParcel()}
        >
          + Створити посилку
        </button>
      </>}

      {screen === 'parcel-form' && <>
        <Header
          title={editingParcel ? 'Редагування посилки' : 'Створення посилки'}
          onBack={returnFromParcel}
        />

        <div className="mo-hint">
          ⓘ Створіть картку посилки один раз,
          щоб використовувати її для нових замовлень.
        </div>

        <form className="mo-card" onSubmit={saveParcel}>
          <Field
            label="Назва посилки *"
            required
            maxLength={200}
            value={parcel.name}
            onChange={e => changeParcel('name', e.target.value)}
            placeholder="Ноутбук MacBook Pro 16"
          />

          <Field
            label="Вага посилки (кг) *"
            type="number"
            min="0.01"
            step="0.01"
            required
            value={parcel.weight}
            onChange={e => changeParcel('weight', e.target.value)}
          />

          <span className="mo-label">Габарити (см) *</span>

          <div className="mo-three">
            {[
              ['length', 'Довжина'],
              ['width', 'Глибина'],
              ['height', 'Висота']
            ].map(([key, label]) => (
              <Field
                key={key}
                label={label}
                type="number"
                min="1"
                required
                value={parcel[key]}
                onChange={e => changeParcel(key, e.target.value)}
              />
            ))}
          </div>

          <p>Вкажіть зовнішні розміри разом із пакуванням.</p>

          <label className="mo-field">
            <span>Опис посилки (необов'язково)</span>
            <textarea
              maxLength={2000}
              value={parcel.description}
              onChange={e => changeParcel('description', e.target.value)}
              placeholder="Деталі пакування, крихкість або особливі побажання"
            />
          </label>

          <button className="mo-primary" type="submit">
            {editingParcel ? 'Зберегти зміни' : 'Створити посилку'}
          </button>

          <button
            className="mo-secondary"
            type="button"
            onClick={returnFromParcel}
          >
            Скасувати
          </button>
        </form>
      </>}

      {screen === 'orders' && <>
        <Header title="Мої замовлення" onBack={onBack} />

        <button
          className="mo-primary"
          onClick={() => createOrder()}
        >
          + Створити
        </button>

        <div className="mo-tabs">
          <button
            className={role === 'sender' ? 'active' : ''}
            onClick={() => setRole('sender')}
          >
            Замовник ({orders.filter(o => o.role === 'sender').length})
          </button>

          <button
            className={role === 'courier' ? 'active' : ''}
            onClick={() => setRole('courier')}
          >
            Кур'єр ({orders.filter(o => o.role === 'courier').length})
          </button>
        </div>

        <div className="mo-filters">
          {[
            ['all', 'Усі'],
            ['public', 'Публічні'],
            ['private', 'Приватні'],
            ['draft', 'Чернетки']
          ].map(([key, label]) => (
            <button
              key={key}
              className={filter === key ? 'active' : ''}
              onClick={() => setFilter(key)}
            >
              {label}
            </button>
          ))}
        </div>

        {!visibleOrders.length && (
          <div className="mo-empty">
            У цій категорії поки немає замовлень.
          </div>
        )}

        {visibleOrders.map(item => (
          <article className="mo-card" key={item.id}>
            <div className="mo-card-top">
              <span className="mo-badge">
                {item.status === 'draft'
                  ? 'Чернетка'
                  : item.visibility === 'public'
                    ? 'Публічний'
                    : 'Приватний'}
              </span>

              <span className="mo-status">
                {item.status === 'draft'
                  ? 'Не опубліковано'
                  : '● Доступний'}
              </span>
            </div>

            <h3>♧ {item.from || 'Звідки'} → {item.to || 'Куди'}</h3>

            {item.role === 'sender' ? (
              <div className="mo-tags">
                <span>
                  {parcels.find(p => p.id === item.parcelId)?.name
                    || 'Посилку не обрано'}
                </span>
              </div>
            ) : (
              <>
                <p>{item.date?.replace('T', ' ')}</p>
                <div className="mo-tags">
                  <span>До {item.weight || '—'} кг</span>
                  <span>{item.length || '—'}×{item.width || '—'}×{item.height || '—'} см</span>
                </div>
              </>
            )}

            <b>
              {item.role === 'sender' ? 'Бюджет' : 'Винагорода'}:
              {' '}{priceText(item)}
            </b>

            <div className="mo-two">
              {item.status === 'draft' ? <>
                <button
                  className="mo-danger"
                  onClick={() => {
                    if (confirm('Видалити чернетку?')) {
                      updateOrders(orders.filter(o => o.id !== item.id))
                    }
                  }}
                >
                  Видалити
                </button>

                <button
                  className="mo-primary"
                  onClick={() => {
                    setOrder(item)
                    setEditingOrder(item.id)
                    setScreen('order-form')
                  }}
                >
                  Опублікувати
                </button>
              </> : <>
                <button
                  className="mo-primary"
                  onClick={() => {
                    setSelectedOrder(item)
                    setScreen('order-details')
                  }}
                >
                  Деталі
                </button>

                <button
                  className="mo-secondary"
                  onClick={() => {
                    setOrder(item)
                    setEditingOrder(item.id)
                    setScreen('order-form')
                  }}
                >
                  Редагувати
                </button>
              </>}
            </div>
          </article>
        ))}
      </>}

      {screen === 'order-form' && <>
        <Header
          title={editingOrder ? 'Редагування замовлення' : 'Створення замовлення'}
          onBack={returnToOrders}
        />

        <div className="mo-tabs">
          <button
            disabled={!!editingOrder || Boolean(initialParcelId) || (allowedRoles && !allowedRoles.includes('sender'))}
            className={role === 'sender' ? 'active' : ''}
            onClick={() => setRole('sender')}
          >
            Я Замовник
          </button>

          <button
            disabled={!!editingOrder || Boolean(initialParcelId) || (allowedRoles && !allowedRoles.includes('courier'))}
            className={role === 'courier' ? 'active' : ''}
            onClick={() => setRole('courier')}
          >
            Я Кур'єр
          </button>
        </div>

        {role === 'sender' && (
          <section className="mo-card">
            <div className="mo-card-top">
              <b>Оберіть посилку *</b>
              <button
                className="mo-link"
                onClick={() => createParcel('order-form')}
              >
                + Нова посилка
              </button>
            </div>

            <select
              value={order.parcelId}
              onChange={e => changeOrder('parcelId', e.target.value)}
            >
              <option value="">Оберіть посилку</option>
              {parcels.map(p => (
                <option key={p.id} value={p.id}>
                  {p.name} ({p.weight} кг)
                </option>
              ))}
            </select>
          </section>
        )}

        <section className="mo-card">
          <h3>
            {role === 'sender' ? 'Маршрут доставки' : 'Маршрут поїздки'} *
          </h3>

          <Field
            label="Звідки *"
            value={order.from}
            placeholder="м. Київ"
            onChange={e => changeOrder('from', e.target.value)}
          />

          <Field
            label="Куди *"
            value={order.to}
            placeholder="м. Львів"
            onChange={e => changeOrder('to', e.target.value)}
          />

          {role === 'courier' && (
            <Field
              label="Дата та час відправлення *"
              type="datetime-local"
              value={order.date}
              onChange={e => changeOrder('date', e.target.value)}
            />
          )}
        </section>

        {role === 'courier' && (
          <section className="mo-card">
            <h3>Вільне місце та ліміти</h3>

            <Field
              label="Максимальна вага (кг)"
              type="number"
              min="0"
              value={order.weight}
              onChange={e => changeOrder('weight', e.target.value)}
            />

            <div className="mo-three">
              {[
                ['length', 'Довжина'],
                ['width', 'Глибина'],
                ['height', 'Висота']
              ].map(([key, label]) => (
                <Field
                  key={key}
                  label={label}
                  type="number"
                  min="0"
                  value={order[key]}
                  onChange={e => changeOrder(key, e.target.value)}
                />
              ))}
            </div>
          </section>
        )}

        <section className="mo-card">
          <h3>
            {role === 'sender'
              ? 'Бюджет доставки (грн)'
              : 'Очікувана винагорода (грн)'}
          </h3>

          <p>Необов'язково</p>

          <div className="mo-two">
            <Field
              label="Мінімальна ціна"
              type="number"
              min="0"
              value={order.minPrice}
              onChange={e => changeOrder('minPrice', e.target.value)}
            />

            <Field
              label="Максимальна ціна"
              type="number"
              min="0"
              value={order.maxPrice}
              onChange={e => changeOrder('maxPrice', e.target.value)}
            />
          </div>
        </section>

        <section className="mo-card">
          <h3>Доступність замовлення *</h3>

          <div className="mo-two">
            {[
              ['public', '◎ Публічний', 'Видно всім користувачам'],
              ['private', '♙ Приватний', 'Лише за посиланням']
            ].map(([key, title, description]) => (
              <button
                key={key}
                className={`mo-choice ${order.visibility === key ? 'active' : ''}`}
                onClick={() => changeOrder('visibility', key)}
              >
                <b>{title}</b>
                <small>{description}</small>
              </button>
            ))}
          </div>
        </section>

        <button
          className="mo-primary"
          onClick={() => saveOrder('published')}
        >
          {editingOrder ? 'Зберегти замовлення' : 'Створити замовлення'}
        </button>

        <div className="mo-two">
          <button
            className="mo-secondary"
            onClick={() => saveOrder('draft')}
          >
            Зберегти як чернетку
          </button>

          <button
            className="mo-danger"
            onClick={returnToOrders}
          >
            Скасувати
          </button>
        </div>
      </>}

      {screen === 'order-details' && !selectedOrder && <><Header title="Деталі замовлення" onBack={returnToOrders} />
        <p role="status">Замовлення не знайдено.</p></>}
      {screen === 'order-details' && selectedOrder && <>
        <Header
          title="Деталі замовлення"
          onBack={returnToOrders}
        />

        <section className="mo-card">
          <h3>{selectedOrder.from} → {selectedOrder.to}</h3>
          <p>{selectedOrder.visibility === 'public' ? 'Публічне' : 'Приватне'} замовлення</p>
          <b>{priceText(selectedOrder)}</b>

          {selectedOrder.role === 'sender' && (
            <p>
              Посилка: {selectedOrder.shipment?.name ?? parcels.find(p => p.id === selectedOrder.parcelId)?.name}
            </p>
          )}

          {selectedOrder.role === 'courier' && (
            <p>Відправлення: {selectedOrder.date?.replace('T', ' ')}</p>
          )}
        </section>

        {(!onReturnToActivity || (orderStatus(selectedOrder) !== 'cancelled' && !['in-deal', 'fulfilled'].includes(orderAvailability(selectedOrder)))) && <button
          className="mo-primary"
          onClick={() => {
            setOrder(selectedOrder)
            setEditingOrder(selectedOrder.id)
            setScreen('order-form')
          }}
        >
          Редагувати замовлення
        </button>}
      </>}

      <footer className="mo-footer">
        PassBy · З'єднуємо відправників і тих,
        кому зручно доставити дорогою
      </footer>
    </main>
  )
}
