import { useState, useEffect } from 'react'
import { apiClient } from './api/runtime.js'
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
  date: '',
  startLatitude: '',
  startLongitude: '',
  endLatitude: '',
  endLongitude: '',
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

function localDateTime(value) {
  if (!value) return ''
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return ''
  return new Date(date.getTime() - date.getTimezoneOffset() * 60000).toISOString().slice(0, 16)
}

function numberOrNull(value) {
  return value === '' || value == null ? null : Number(value)
}

function formatRouteCoords(item) {
  return `(${item.startLatitude ?? '—'}, ${item.startLongitude ?? '—'}) → (${item.endLatitude ?? '—'}, ${item.endLongitude ?? '—'})`
}

function mapApiOrder(item) {
  const id = String(item.delivererIntentId ?? item.DelivererIntentId)
  const startLatitude = item.startLatitude ?? item.StartLatitude
  const startLongitude = item.startLongitude ?? item.StartLongitude
  const endLatitude = item.endLatitude ?? item.EndLatitude
  const endLongitude = item.endLongitude ?? item.EndLongitude
  const statusCode = item.orderStatusCode ?? item.OrderStatusCode ?? 'Published'
  const visibility = statusCode === 'Private' ? 'private' : 'public'
  return {
    id,
    apiOrder: true,
    role: 'courier',
    status: visibility === 'draft' ? 'draft' : visibility === 'private' ? 'private' : 'published',
    visibility,
    date: localDateTime(item.departureTimeAtUtc ?? item.DepartureTimeAtUtc),
    startLatitude: String(startLatitude ?? ''),
    startLongitude: String(startLongitude ?? ''),
    endLatitude: String(endLatitude ?? ''),
    endLongitude: String(endLongitude ?? ''),
    weight: String(item.availableMaxWeight ?? item.AvailableMaxWeight ?? ''),
    length: String(item.availableMaxLength ?? item.AvailableMaxLength ?? ''),
    width: String(item.availableMaxDepth ?? item.AvailableMaxDepth ?? ''),
    height: String(item.availableMaxHeight ?? item.AvailableMaxHeight ?? ''),
    minPrice: String(item.minRewardReceived ?? item.MinRewardReceived ?? ''),
    maxPrice: String(item.maxRewardReceived ?? item.MaxRewardReceived ?? ''),
    isAvailable: item.isAvailableAsTarget ?? item.IsAvailableAsTarget ?? false,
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
  onBack
}) {
  const ownerEmail = account?.email || localStorage.getItem('passby_last_email') || 'default'
  const parcelKey = `passby-parcels:${ownerEmail}`
  const orderKey = `passby-orders:${ownerEmail}`

  const [screen, setScreen] = useState(initialScreen)
  const [role, setRole] = useState(initialRole)
  const [filter, setFilter] = useState('all')
  const [parcels, setParcels] = useState(() => load(parcelKey))
  const [orders, setOrders] = useState(() => load(orderKey))
  const [courierOrders, setCourierOrders] = useState([])
  const [courierOrdersBusy, setCourierOrdersBusy] = useState(false)
  const [courierOrdersError, setCourierOrdersError] = useState('')
  const [parcel, setParcel] = useState(emptyParcel)
  const [order, setOrder] = useState(emptyOrder)
  const [editingParcel, setEditingParcel] = useState(null)
  const [editingOrder, setEditingOrder] = useState(null)
  const [parcelReturn, setParcelReturn] = useState('parcels')
  const [selectedOrder, setSelectedOrder] = useState(null)

  useEffect(() => {
    setParcels(load(parcelKey))
    setOrders(load(orderKey))
  }, [parcelKey, orderKey])

  async function refreshCourierOrders() {
    if (!account?.email) { setCourierOrdersError('Увійдіть до акаунта, щоб завантажити замовлення кур’єра.'); return }
    setCourierOrdersBusy(true)
    setCourierOrdersError('')
    try {
      const result = await apiClient.request('/api/deliverer/orders')
      setCourierOrders(Array.isArray(result) ? result.map(item => mapApiOrder(item)) : [])
    } catch (error) {
      setCourierOrdersError(error?.message || 'Не вдалося завантажити замовлення з сервера.')
    } finally { setCourierOrdersBusy(false) }
  }

  async function changeCourierOrderStatus(item, action) {
    try {
      await apiClient.request(`/api/deliverer/orders/${item.id}/${action}`, { method: 'POST' })
      await refreshCourierOrders()
    } catch (error) { alert(error?.message || 'Не вдалося змінити статус замовлення.') }
  }

  useEffect(() => {
    if (role === 'courier') refreshCourierOrders()
  }, [account?.email, role])

  function updateParcels(next) {
    setParcels(next)
    localStorage.setItem(parcelKey, JSON.stringify(next))
  }

  function updateOrders(next) {
    setOrders(next)
    localStorage.setItem(orderKey, JSON.stringify(next))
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

    const item = {
      ...parcel,
      id: editingParcel || crypto.randomUUID()
    }

    updateParcels(
      editingParcel
        ? parcels.map(p => p.id === item.id ? item : p)
        : [...parcels, item]
    )

    if (parcelReturn === 'order-form') {
      changeOrder('parcelId', item.id)
    }

    setScreen(parcelReturn)
  }

  function createOrder(parcelId = '') {
    setEditingOrder(null)
    setOrder({ ...emptyOrder, parcelId })
    setScreen('order-form')
  }

  async function saveOrder(status) {
    const coordinates = ['startLatitude', 'startLongitude', 'endLatitude', 'endLongitude']

    if (status !== 'draft') {
      if (role === 'sender' && !order.parcelId) {
        alert('Оберіть або створіть посилку.')
        return
      }
      if (coordinates.some(key => order[key] === '' || !Number.isFinite(Number(order[key])))) {
        alert('Вкажіть усі 4 координати X / Y.')
        return
      }
    }

    if (role === 'courier') {
      if (!order.date || coordinates.some(key => order[key] === '')) {
        alert('Для замовлення кур’єра вкажіть дату й усі 4 координати X / Y.')
        return
      }
      if (Number(order.startLatitude) < -90 || Number(order.startLatitude) > 90 || Number(order.endLatitude) < -90 || Number(order.endLatitude) > 90 || Number(order.startLongitude) < -180 || Number(order.startLongitude) > 180 || Number(order.endLongitude) < -180 || Number(order.endLongitude) > 180) {
        alert('Координати мають бути в межах −90…90 та −180…180.')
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
      ownerEmail,
      role,
      status
    }

    if (role === 'courier') {
      try {
        const payload = {
          startLatitude: Number(order.startLatitude),
          startLongitude: Number(order.startLongitude),
          endLatitude: Number(order.endLatitude),
          endLongitude: Number(order.endLongitude),
          departureTimeAtUtc: new Date(order.date).toISOString(),
          availableMaxWeight: numberOrNull(order.weight),
          availableMaxLength: numberOrNull(order.length),
          availableMaxDepth: numberOrNull(order.width),
          availableMaxHeight: numberOrNull(order.height),
          minRewardReceived: numberOrNull(order.minPrice),
          maxRewardReceived: numberOrNull(order.maxPrice),
        }
        let response
        let id = editingOrder
        if (order.apiOrder && editingOrder) {
          response = await apiClient.request(`/api/deliverer/orders/${editingOrder}`, { method: 'PATCH', body: payload })
        } else {
          response = await apiClient.request('/api/deliverer/orders', { method: 'POST', body: { ...payload, saveAsDraft: status === 'draft' } })
          id = String(response.delivererIntentId ?? response.DelivererIntentId)
        }
        if (status === 'published' && order.visibility === 'private') {
          if (order.apiOrder && order.status === 'draft') await apiClient.request(`/api/deliverer/orders/${id}/publish`, { method: 'POST' })
          if (!order.apiOrder || order.status !== 'private') await apiClient.request(`/api/deliverer/orders/${id}/unpublish`, { method: 'POST' })
        } else if (status === 'published' && order.apiOrder && order.status !== 'published') {
          await apiClient.request(`/api/deliverer/orders/${id}/publish`, { method: 'POST' })
        }
        await refreshCourierOrders()
        setFilter('all')
        setScreen('orders')
      } catch (error) {
        alert(error?.message || 'Не вдалося зберегти замовлення на сервері.')
      }
      return
    }

    updateOrders(
      editingOrder
        ? orders.map(o => o.id === item.id ? item : o)
        : [...orders, item]
    )

    setFilter('all')
    setScreen('orders')
  }

  const roleOrders = role === 'courier' ? courierOrders : orders.filter(item => item.role === 'sender')
  const visibleOrders = roleOrders.filter(item =>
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

            {role === 'sender' && <div className="mo-actions">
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
            </div>}
          </article>
        ))}

        {role === 'sender' ? (
          <button
            className="mo-primary mo-bottom"
            onClick={() => createParcel()}
          >
            + Створити посилку
          </button>
        ) : (
          <button
            className="mo-primary mo-create-order"
            onClick={() => createOrder()}
          >
            + Створити замовлення
          </button>
        )}
      </>}

      {screen === 'parcel-form' && <>
        <Header
          title={editingParcel ? 'Редагування посилки' : 'Створення посилки'}
          onBack={() => setScreen(parcelReturn)}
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
            onClick={() => setScreen(parcelReturn)}
          >
            Скасувати
          </button>
        </form>
      </>}

      {screen === 'orders' && <>
        <Header title="Мої замовлення" onBack={onBack} />

        <button
          className={`mo-primary ${role === 'courier' ? 'mo-create-order' : ''}`}
          onClick={() => createOrder()}
        >
          {role === 'courier' ? '+ Створити замовлення' : '+ Створити'}
        </button>

        {role === 'courier' && courierOrdersError && <div className="mo-error" role="alert">{courierOrdersError}<button onClick={refreshCourierOrders}>Спробувати ще раз</button></div>}
        {role === 'courier' && courierOrdersBusy && <div className="mo-empty" role="status">Завантажуємо замовлення з сервера…</div>}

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
            Кур'єр ({courierOrders.length})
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

        {!visibleOrders.length && !(role === 'courier' && (courierOrdersBusy || courierOrdersError)) && (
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
                {item.status === 'draft' ? 'Не опубліковано' : item.isAvailable === false && item.apiOrder ? 'Недоступне для нової угоди' : '● Доступний'}
              </span>
            </div>

            <h3>♧ {formatRouteCoords(item)}</h3>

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
                      item.apiOrder
                        ? changeCourierOrderStatus(item, 'cancel')
                        : updateOrders(orders.filter(o => o.id !== item.id))
                    }
                  }}
                >
                  Видалити
                </button>

                <button
                  className="mo-primary"
                  onClick={() => {
                    if (item.apiOrder) { changeCourierOrderStatus(item, 'publish'); return }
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
                {item.apiOrder && <button className="mo-secondary" onClick={() => changeCourierOrderStatus(item, item.visibility === 'private' ? 'publish' : 'unpublish')}>{item.visibility === 'private' ? 'Опублікувати' : 'Приховати'}</button>}
              </>}
            </div>
          </article>
        ))}
      </>}

      {screen === 'order-form' && <>
        <Header
          title={editingOrder ? 'Редагування замовлення' : 'Створення замовлення'}
          onBack={() => setScreen('orders')}
        />

        <div className="mo-tabs">
          <button
            disabled={!!editingOrder}
            className={role === 'sender' ? 'active' : ''}
            onClick={() => setRole('sender')}
          >
            Я Замовник
          </button>

          <button
            disabled={!!editingOrder}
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
          <h3>Координати маршруту (4 точки X / Y) *</h3>
          <p>Вкажіть 4 координати X та Y початкової і кінцевої точок.</p>
          <div className="mo-two">
            <Field label="X1 (Звідки X)" type="number" step="any" min="-90" max="90" required value={order.startLatitude} onChange={e => changeOrder('startLatitude', e.target.value)} placeholder="50.4501" />
            <Field label="Y1 (Звідки Y)" type="number" step="any" min="-180" max="180" required value={order.startLongitude} onChange={e => changeOrder('startLongitude', e.target.value)} placeholder="30.5234" />
            <Field label="X2 (Куди X)" type="number" step="any" min="-90" max="90" required value={order.endLatitude} onChange={e => changeOrder('endLatitude', e.target.value)} placeholder="49.8397" />
            <Field label="Y2 (Куди Y)" type="number" step="any" min="-180" max="180" required value={order.endLongitude} onChange={e => changeOrder('endLongitude', e.target.value)} placeholder="24.0297" />
          </div>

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
            onClick={() => setScreen('orders')}
          >
            Скасувати
          </button>
        </div>
      </>}

      {screen === 'order-details' && selectedOrder && <>
        <Header
          title="Деталі замовлення"
          onBack={() => setScreen('orders')}
        />

        <section className="mo-card">
          <h3>{formatRouteCoords(selectedOrder)}</h3>
          <p>{selectedOrder.visibility === 'public' ? 'Публічне' : 'Приватне'} замовлення</p>
          <b>{priceText(selectedOrder)}</b>

          {selectedOrder.role === 'sender' && (
            <p>
              Посилка: {parcels.find(p => p.id === selectedOrder.parcelId)?.name}
            </p>
          )}

          {selectedOrder.role === 'courier' && (
            <p>Відправлення: {selectedOrder.date?.replace('T', ' ')}</p>
          )}
        </section>

        <button
          className="mo-primary"
          onClick={() => {
            setOrder(selectedOrder)
            setEditingOrder(selectedOrder.id)
            setScreen('order-form')
          }}
        >
          Редагувати замовлення
        </button>
      </>}

      <footer className="mo-footer">
        PassBy · З'єднуємо відправників і тих,
        кому зручно доставити дорогою
      </footer>
    </main>
  )
}
