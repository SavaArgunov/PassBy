import { useEffect, useState } from 'react'
import { courierOrdersApi } from './api.js'
import './orders.css'

const statusLabels = {
  Draft: 'Чернетка',
  Published: 'Публічне',
  Private: 'Приватне',
  Cancelled: 'Скасовано',
  Fulfilled: 'Виконано',
}

const routeFields = [
  ['startLatitude', 'Широта відправлення', -90, 90],
  ['startLongitude', 'Довгота відправлення', -180, 180],
  ['endLatitude', 'Широта призначення', -90, 90],
  ['endLongitude', 'Довгота призначення', -180, 180],
]

const capacityFields = [
  ['availableMaxWeight', 'Максимальна вага (кг)'],
  ['availableMaxLength', 'Довжина (см)'],
  ['availableMaxDepth', 'Глибина (см)'],
  ['availableMaxHeight', 'Висота (см)'],
]

const rewardFields = [
  ['minRewardReceived', 'Мінімальна винагорода (грн)'],
  ['maxRewardReceived', 'Максимальна винагорода (грн)'],
]

const allFields = [
  ...routeFields,
  ...capacityFields,
  ...rewardFields,
]

function localDateTime(value) {
  if (!value) return ''

  const date = new Date(value)

  if (!Number.isFinite(date.getTime())) return ''

  return new Date(
    date.getTime() - date.getTimezoneOffset() * 60000
  ).toISOString().slice(0, 16)
}

function formFromOrder(order = {}) {
  const values = {}

  for (const [key] of allFields) {
    values[key] = String(order[key] ?? '')
  }

  return {
    ...values,
    departureTime: localDateTime(order.departureTimeAtUtc),
  }
}

function canEdit(order) {
  return ['Draft', 'Published', 'Private'].includes(
    order.orderStatusCode
  ) &&
    !order.fulfilledDealCount &&
    !order.activeDealCount
}

export default function CourierOrders({ onBack }) {
  const [orders, setOrders] = useState([])
  const [busy, setBusy] = useState(true)
  const [error, setError] = useState('')
  const [creating, setCreating] = useState(false)
  const [editingOrder, setEditingOrder] = useState(null)
  const [filter, setFilter] = useState('all')
  const [form, setForm] = useState(() => formFromOrder())

  async function loadOrders() {
    setBusy(true)
    setError('')

    try {
      const data = await courierOrdersApi.list()

      if (!Array.isArray(data)) {
        throw new Error(
          'Неочікуваний формат списку замовлень.'
        )
      }

      setOrders(data)
    } catch (reason) {
      setError(reason.message)
    } finally {
      setBusy(false)
    }
  }

  useEffect(() => {
    loadOrders()
  }, [])

  function changeField(key, value) {
    setForm(current => ({
      ...current,
      [key]: value,
    }))
  }

  function openCreate() {
    setEditingOrder(null)
    setForm(formFromOrder())
    setError('')
    setCreating(true)
  }

  function closeForm() {
    setCreating(false)
    setEditingOrder(null)
    setError('')
  }

  async function openEdit(id) {
    if (busy) return

    setBusy(true)
    setError('')

    try {
      const order = await courierOrdersApi.get(id)

      if (!canEdit(order)) {
        throw new Error(
          'Редагування цього замовлення недоступне.'
        )
      }

      setEditingOrder(order)
      setForm(formFromOrder(order))
      setCreating(true)
    } catch (reason) {
      setError(reason.message)
    } finally {
      setBusy(false)
    }
  }

  async function saveOrder(event) {
    event.preventDefault()

    if (busy) return

    setBusy(true)
    setError('')

    try {
      const payload = {}

      for (const [key, label, min, max] of routeFields) {
        const value = Number(form[key])

        if (
          form[key].trim() === '' ||
          !Number.isFinite(value) ||
          value < min ||
          value > max
        ) {
          throw new Error(`Перевірте поле: ${label}`)
        }

        payload[key] = value
      }

      for (const [key, label] of [
        ...capacityFields,
        ...rewardFields,
      ]) {
        const value = form[key].trim() === ''
          ? null
          : Number(form[key])

        if (
          value !== null &&
          (!Number.isFinite(value) || value < 0)
        ) {
          throw new Error(`Перевірте поле: ${label}`)
        }

        payload[key] = value
      }

      if (
        payload.minRewardReceived !== null &&
        payload.maxRewardReceived !== null &&
        payload.minRewardReceived >
          payload.maxRewardReceived
      ) {
        throw new Error(
          'Мінімальна винагорода не може перевищувати максимальну.'
        )
      }

      const date = new Date(form.departureTime)

      if (!Number.isFinite(date.getTime())) {
        throw new Error('Вкажіть дату відправлення.')
      }

      payload.departureTimeAtUtc = date.toISOString()

      if (editingOrder) {
        const initialForm = formFromOrder(editingOrder)
        const patch = {}

        for (const [key] of allFields) {
          if (form[key] !== initialForm[key]) {
            patch[key] = payload[key]
          }
        }

        if (
          form.departureTime !== initialForm.departureTime
        ) {
          patch.departureTimeAtUtc =
            payload.departureTimeAtUtc
        }

        if (Object.keys(patch).length === 0) {
          throw new Error('Ви не внесли змін.')
        }

        await courierOrdersApi.update(
          editingOrder.delivererIntentId,
          patch
        )
      } else {
        await courierOrdersApi.create({
          ...payload,
          saveAsDraft: true,
        })
      }

      closeForm()
      setFilter('all')

      await loadOrders()
    } catch (reason) {
      setError(reason.message)
    } finally {
      setBusy(false)
    }
  }

  async function changeStatus(id, action) {
    if (busy) return

    if (
      action === 'cancel' &&
      !window.confirm('Скасувати замовлення?')
    ) {
      return
    }

    if (
      action === 'publish' &&
      !window.confirm('Опублікувати замовлення?')
    ) {
      return
    }

    setBusy(true)
    setError('')

    try {
      await courierOrdersApi[action](id)

      await loadOrders()
    } catch (reason) {
      setError(reason.message)
    } finally {
      setBusy(false)
    }
  }

  const visibleOrders = orders.filter(
    order =>
      filter === 'all' ||
      order.orderStatusCode === filter
  )

  return (
    <main className="screen mo-screen">

      <header className="mo-header">
        <div className="mo-brand">
          <img src="/passby-icon.png" alt="" />
          <b>PassBy</b>
        </div>

        <div className="mo-heading">
          <button
            disabled={busy}
            onClick={creating ? closeForm : onBack}
          >
            ← Назад
          </button>

          <strong>
            {creating
              ? editingOrder
                ? 'Редагування замовлення'
                : 'Створення замовлення'
              : 'Мої замовлення'}
          </strong>
        </div>
      </header>

      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}

      {busy && (
        <p role="status">Завантаження...</p>
      )}

      {!creating && (
        <>
          <button
            className="mo-primary"
            disabled={busy}
            onClick={openCreate}
          >
            + Створити
          </button>

          <div className="mo-tabs">
            <button className="active" type="button">
              Кур’єр ({orders.length})
            </button>
          </div>

          <div className="mo-filters">
            {[
              ['all', 'Усі'],
              ['Draft', 'Чернетки'],
              ['Published', 'Публічні'],
              ['Private', 'Приватні'],
              ['Cancelled', 'Скасовані'],
              ['Fulfilled', 'Виконані'],
            ].map(([key, title]) => (
              <button
                key={key}
                className={filter === key ? 'active' : ''}
                onClick={() => setFilter(key)}
              >
                {title}
              </button>
            ))}
          </div>
        </>
      )}

      {creating ? (
        <form onSubmit={saveOrder}>

          <section className="mo-card">
            <h3>Маршрут поїздки</h3>

            {routeFields.map(
              ([key, label, min, max]) => (
                <label className="mo-field" key={key}>
                  <span>{label} *</span>

                  <input
                    required
                    disabled={busy}
                    type="number"
                    step="any"
                    min={min}
                    max={max}
                    value={form[key]}
                    onChange={event => changeField(
                      key,
                      event.target.value
                    )}
                  />
                </label>
              )
            )}

            <label className="mo-field">
              <span>Дата та час відправлення *</span>

              <input
                required
                disabled={busy}
                type="datetime-local"
                value={form.departureTime}
                onChange={event => changeField(
                  'departureTime',
                  event.target.value
                )}
              />
            </label>
          </section>

          <section className="mo-card">
            <h3>Вільне місце та ліміти</h3>

            {capacityFields.map(([key, label]) => (
              <label className="mo-field" key={key}>
                <span>{label}</span>

                <input
                  disabled={busy}
                  type="number"
                  min="0"
                  step="0.001"
                  value={form[key]}
                  onChange={event => changeField(
                    key,
                    event.target.value
                  )}
                />
              </label>
            ))}
          </section>

          <section className="mo-card">
            <h3>Очікувана винагорода</h3>

            {rewardFields.map(([key, label]) => (
              <label className="mo-field" key={key}>
                <span>{label}</span>

                <input
                  disabled={busy}
                  type="number"
                  min="0"
                  step="0.01"
                  value={form[key]}
                  onChange={event => changeField(
                    key,
                    event.target.value
                  )}
                />
              </label>
            ))}
          </section>

          <button
            className="mo-primary"
            type="submit"
            disabled={busy}
          >
            {editingOrder
              ? 'Зберегти зміни'
              : 'Зберегти як чернетку'}
          </button>

          <button
            className="mo-secondary"
            type="button"
            disabled={busy}
            onClick={closeForm}
          >
            Скасувати
          </button>

        </form>
      ) : (
        <>
          {!busy && !error && !visibleOrders.length && (
            <div className="mo-empty">
              У цій категорії немає замовлень.
            </div>
          )}

          {visibleOrders.map(order => (
            <article
              className="mo-card"
              key={order.delivererIntentId}
            >
              <div className="mo-card-top">
                <span className="mo-badge">
                  {statusLabels[order.orderStatusCode]
                    || order.orderStatusCode}
                </span>

                <span className="mo-status">
                  №{order.delivererIntentId}
                </span>
              </div>

              <h3>Маршрут поїздки</h3>

              <p>
                {order.startLatitude}, {order.startLongitude}
                {' → '}
                {order.endLatitude}, {order.endLongitude}
              </p>

              <p>
                Відправлення: {' '}
                {new Date(
                  order.departureTimeAtUtc
                ).toLocaleString('uk-UA')}
              </p>

              <div className="mo-tags">
                <span>
                  До {order.availableMaxWeight ?? '—'} кг
                </span>

                <span>
                  {order.availableMaxLength ?? '—'}
                  {' × '}
                  {order.availableMaxDepth ?? '—'}
                  {' × '}
                  {order.availableMaxHeight ?? '—'} см
                </span>
              </div>

              <p>
                Винагорода: {' '}
                {order.minRewardReceived ?? '—'}
                {' – '}
                {order.maxRewardReceived ?? '—'} грн
              </p>

              <p>
                Активні угоди: {order.activeDealCount}
              </p>

              {canEdit(order) && (
                <button
                  className="mo-secondary"
                  disabled={busy}
                  onClick={() => openEdit(
                    order.delivererIntentId
                  )}
                >
                  Редагувати
                </button>
              )}

              {['Draft', 'Private'].includes(
                order.orderStatusCode
              ) && (
                <button
                  className="mo-primary"
                  disabled={busy || !canEdit(order)}
                  onClick={() => changeStatus(
                    order.delivererIntentId,
                    'publish'
                  )}
                >
                  Опублікувати
                </button>
              )}

              {order.orderStatusCode === 'Published' && (
                <button
                  className="mo-secondary"
                  disabled={busy || !canEdit(order)}
                  onClick={() => changeStatus(
                    order.delivererIntentId,
                    'unpublish'
                  )}
                >
                  Зробити приватним
                </button>
              )}

              {['Draft', 'Private', 'Published'].includes(
                order.orderStatusCode
              ) && (
                <button
                  className="mo-danger"
                  disabled={busy || !canEdit(order)}
                  onClick={() => changeStatus(
                    order.delivererIntentId,
                    'cancel'
                  )}
                >
                  Скасувати замовлення
                </button>
              )}

            </article>
          ))}

          <button
            className="mo-secondary"
            disabled={busy}
            onClick={loadOrders}
          >
            Оновити замовлення
          </button>
        </>
      )}

    </main>
  )
}