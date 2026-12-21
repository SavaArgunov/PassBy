import { useEffect, useRef, useState } from 'react'
import { dealsApi } from '../../api.js'
import CourierScanner from './CourierScanner.jsx'
import PublicProfile from '../profile/PublicProfile.jsx'
import { dealProfileTargets } from '../profile/profileModel.js'
import {
  statusLabel, roleLabel, dateText, priceText, coordinateText, checkDeal,
  readDeal, actionsFor, deliveryTimeline, participantText,
} from './backendDealModel.js'
import './agreement.css'
import './delivery.css'
import './qrConfirmation.css'

function Timeline({ details }) {
  return <section className="ag-panel delivery-stages">
    <h2>Виконання угоди</h2>
    <ol className="delivery-timeline">
      {deliveryTimeline(details).map((item, index) => (
        <li key={item.title} className={'delivery-stage ' + item.state}>
          <span className="delivery-stage-icon">{item.done ? '✓' : index + 1}</span>
          <div className="delivery-stage-content">
            <h3>{item.title}</h3>
            <span className="delivery-stage-status">
              {item.done ? 'Підтверджено' : item.state === 'current' ? 'Поточний етап' : 'Не підтверджено'}
            </span>
            {item.date && <small className="delivery-stage-date">{dateText(item.date)}</small>}
          </div>
        </li>
      ))}
    </ol>
  </section>
}

export default function BackendDeals({ ui, onBack, viewerId }) {
  const { PageHeader, Button, Footer } = ui
  const [deals, setDeals] = useState([])
  const [selectedId, setSelectedId] = useState(null)
  const [profileTarget, setProfileTarget] = useState(null)
  const [details, setDetails] = useState(null)
  const [scanMode, setScanMode] = useState(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('')
  const [codeNotice, setCodeNotice] = useState('')
  const lock = useRef(false)

  async function run(action) {
    if (lock.current) return false
    lock.current = true
    setBusy(true)
    setError('')
    setNotice('')
    try {
      await action()
      return true
    } catch (reason) {
      setError(reason?.message || 'Не вдалося виконати запит.')
      return false
    } finally {
      lock.current = false
      setBusy(false)
    }
  }

  function loadDeals() {
    return run(async () => {
      const data = await dealsApi.list()
      if (!Array.isArray(data)) throw new Error('Неочікуваний формат списку угод.')
      setDeals(data.map(deal => checkDeal(deal)))
    })
  }
  useEffect(() => { loadDeals() }, [])

  function openDetails(id) {
    if (lock.current) return
    setSelectedId(id)
    setDetails(null)
    setScanMode(null)
    setCodeNotice('')
    return run(async () => {
      setDetails(await readDeal(dealsApi, id))
    })
  }

  function backToList() {
    if (lock.current) return
    setSelectedId(null)
    setDetails(null)
    setScanMode(null)
    setCodeNotice('')
    loadDeals()
  }

  async function checkCodeAvailability() {
    if (!details || lock.current) return
    const actions = actionsFor(details)
    if (!actions.canCheckPickupCode && !actions.canCheckDeliveryCode) return
    setCodeNotice('')
    await run(async () => {
      try {
        await dealsApi.codes(selectedId)
        // Sprint 3–4 deliberately defines no successful QR response DTO.
        // Do not assume its shape or display a secret before agreement.
        setCodeNotice('API змінився. Потрібно узгодити формат видачі QR-коду.')
      } catch (reason) {
        if (reason.code === 'code_issuance_unavailable') {
          setCodeNotice('Сервер поки не підтримує видачу QR-кодів учасникам доставки.')
        } else {
          throw reason
        }
      }
    })
  }

  async function submitCode(code) {
    if (lock.current || !details || !scanMode) return false
    const actions = actionsFor(details)
    if (scanMode === 'pickup' ? !actions.canScanPickup : !actions.canScanDelivery) return false
    lock.current = true
    setBusy(true)
    setError('')
    setNotice('')
    const mode = scanMode
    let acknowledged = false
    let readbackError = null
    try {
      try {
        const response = mode === 'pickup'
          ? await dealsApi.confirmHandover(selectedId, String(code))
          : await dealsApi.confirmDelivery(selectedId, String(code))
        acknowledged = mode === 'pickup'
          ? response?.stage === 'Handover'
          : response?.isCompleted === true && response?.dealId === selectedId
      } catch (reason) {
        // Only a definitive invalid-code response should reopen the scanner.
        // Other failures can leave the mutation outcome uncertain.
        const invalid = mode === 'pickup' ? 'invalid_pickup_code' : 'invalid_delivery_code'
        if (reason.status === 400 && reason.code === invalid) throw reason
        readbackError = 'Не вдалося підтвердити результат запиту. Перевіряємо актуальний стан.'
      }

      setScanMode(null)
      setDetails(null)
      setCodeNotice('')
      try {
        const fresh = await readDeal(dealsApi, selectedId)
        setDetails(fresh)
        if (fresh.consistent && (mode === 'pickup' ? !!fresh.handover : fresh.completion.isCompleted)) {
          setNotice(mode === 'pickup'
            ? 'Передавання підтверджено сервером.'
            : 'Вручення підтверджено сервером.')
        } else if (readbackError || acknowledged) {
          setError('Стан не підтверджено повторним читанням. Оновіть деталі перед наступною дією.')
        } else {
          setError('Сервер не підтвердив дію. Оновіть деталі.')
        }
      } catch {
        setError(acknowledged
          ? 'Сервер прийняв підтвердження, але не вдалося перечитати угоду. Оновіть деталі.'
          : 'Результат невідомий. Оновіть деталі перед повторною спробою.')
      }
      return true
    } finally {
      lock.current = false
      setBusy(false)
    }
  }

  if (profileTarget) {
    return <PublicProfile userId={profileTarget.userId} initialRole={profileTarget.role}
      ui={ui} onBack={() => setProfileTarget(null)} />
  }

  if (scanMode && details) {
    const actions = actionsFor(details)
    if (scanMode === 'pickup' ? actions.canScanPickup : actions.canScanDelivery) {
      return <div className="ag-feature">
        <CourierScanner mode={scanMode} ui={ui} busy={busy}
          onBack={() => openDetails(selectedId)}
          onScan={submitCode}
          manualRetry
          completionNote="Після підтвердження вручення фінансове завершення угоди очікує виплати."
        />
      </div>
    }
  }

  return <div className="ag-feature"><main className="screen ag-screen ag-details">
    <PageHeader title={selectedId == null ? 'Мої угоди' : 'Деталі угоди'}
      back={selectedId == null ? () => { if (!lock.current) onBack() } : backToList} />
    {error && <p className="error" role="alert">{error}</p>}
    {notice && <p className="success-note" role="status">{notice}</p>}
    {busy && <p role="status">Завантаження...</p>}

    {selectedId == null ? <>
      {!busy && !error && !deals.length && <section className="ag-panel"><h2>У вас поки немає угод</h2></section>}
      {deals.map(deal => <section key={deal.dealId} className="ag-panel ag-state-panel">
        <span className="ag-badge">{statusLabel(deal)}</span>
        <h2>Угода №{deal.dealId}</h2>
        <p>{deal.myRoles.map(roleLabel).join(' · ') || 'Учасник'}</p>
        <p>{deal.isAgreed ? 'Умови погоджено' : 'Очікується погодження'}</p>
        {deal.agreedAtUtc && <p>{dateText(deal.agreedAtUtc)}</p>}
        <div className="ag-details-actions">
          <Button disabled={busy} onClick={() => openDetails(deal.dealId)}>Деталі угоди</Button>
        </div>
      </section>)}
      <Button kind="secondary" disabled={busy} onClick={loadDeals}>Оновити угоди</Button>
    </> : details ? (() => {
      const { raw, changes, completion } = details
      const { terms, payment, participants } = raw
      const actions = actionsFor(details)
      const profileTargets = dealProfileTargets(participants, viewerId)
      const pendingGuest = participants.receiverParticipantId != null && participants.receiverUserId == null
      return <>
        <section className="ag-panel ag-state-panel">
          <span className="ag-badge">{statusLabel(raw)}</span>
          <h2>Угода №{raw.dealId}</h2>
          <p>{raw.myRoles.map(roleLabel).join(' · ') || 'Учасник'}</p>
          <p>{coordinateText(terms.receivingLatitude, terms.receivingLongitude)} → {coordinateText(terms.destinationLatitude, terms.destinationLongitude)}</p>
          <p>Замовлення кур’єра №{raw.delivererIntentId} · замовника №{raw.deliveryRequesterIntentId}</p>
        </section>

        {!details.consistent && <p className="error" role="alert">Стан змінився або відповіді не узгоджені. Оновіть деталі.</p>}
        {actions.blocked && details.consistent && <p className="error" role="alert">Виконання угоди заблоковано або стан не визначено сервером.</p>}
        <Timeline details={details} />

        <section className="ag-panel">
          <h2>Оплата</h2>
          <p>Винагорода: {priceText(terms.finalPriceWithoutCommission, terms.currency)}</p>
          {raw.myRoles.includes('DeliveryRequester') && <>
            <p>Комісія: {priceText(payment.commissionAmount, terms.currency)}</p>
            <p>Разом: {priceText(payment.finalPriceWithCommission, terms.currency)}</p>
          </>}
          <p>Авторизація: {payment.isAuthorizationSucceeded ? '✓' : 'Очікується'}</p>
          <p>Виплата кур’єру: {payment.isCourierPayoutSucceeded ? '✓' : 'Очікується'}</p>
        </section>

        <section className="ag-panel">
          <h2>Учасники угоди</h2>
          {[
            ['Кур’єр', participantText(participants.delivererUserId, null), 'Deliverer'],
            ['Замовник', participantText(participants.deliveryRequesterUserId, null), 'DeliveryRequester'],
            ['Відправник', participantText(participants.senderUserId, participants.senderParticipantId)],
            ['Отримувач', participantText(participants.receiverUserId, participants.receiverParticipantId)],
          ].map(([label, text, role]) => {
            const target = profileTargets.find(item => item.role === role)
            return <div key={label} className="ag-participant">
              <span className="ag-avatar">{label.charAt(0)}</span>
              <div><b>{label}</b><small>{text}</small>
                {target && <button type="button" className="pbp-participant-link"
                  disabled={busy} onClick={() => setProfileTarget(target)}>Переглянути профіль</button>}
              </div>
            </div>
          })}
        </section>

        {(actions.canScanPickup || actions.canScanDelivery || actions.canCheckPickupCode || actions.canCheckDeliveryCode) && (
          <section className="ag-panel">
            <h2>{raw.status === 'AwaitingHandover' ? 'Передавання посилки' : 'Вручення посилки'}</h2>
            <p>Видача QR-кодів сервером поки недоступна.</p>
            <div className="ag-details-actions">
              {actions.canScanPickup && <Button disabled={busy} onClick={() => setScanMode('pickup')}>Сканувати код відправника</Button>}
              {actions.canScanDelivery && <Button disabled={busy} onClick={() => setScanMode('delivery')}>Сканувати код отримувача</Button>}
              {(actions.canCheckPickupCode || actions.canCheckDeliveryCode) &&
                <Button kind="secondary" disabled={busy} onClick={checkCodeAvailability}>Перевірити доступність QR-коду</Button>}
            </div>
            {codeNotice && <p role="status">{codeNotice}</p>}
            {(actions.canScanPickup || actions.canScanDelivery) && <small>Для перевірки потрібен код, наданий уповноваженим учасником або командою для тестового сценарію.</small>}
          </section>
        )}

        {pendingGuest && raw.isActive && !completion.isCompleted && <section className="ag-panel">
          <h2>Отримувач без акаунта</h2>
          <p>Підтверджений доступ гостя до коду очікує реалізації backend.</p>
        </section>}

        <section className="ag-panel">
          <h2>Завершення доставки</h2>
          <p>{completion.isCompleted ? '✓ Вручення підтверджено' : 'Вручення ще не підтверджено'}</p>
          {completion.completedAtUtc && <p>Час: {dateText(completion.completedAtUtc)}</p>}
          {completion.confirmedByUserId != null && <p>Підтвердив кур’єр №{completion.confirmedByUserId}</p>}
          {completion.isCompleted && raw.status !== 'Fulfilled' && <p>Фінансове завершення ще не підтверджено.</p>}
          {raw.status === 'Fulfilled' && raw.isFinalized && <p>✓ Угоду виконано</p>}
        </section>

        <section className="ag-panel">
          <h2>Історія доставки</h2>
          {!changes.length && <p>Підтверджених етапів поки немає.</p>}
          {changes.map(event => <div className="ag-participant" key={event.sequence}>
            <div><b>{event.stage === 'Handover' ? 'Передача кур’єру' : event.stage === 'Delivery' ? 'Вручення отримувачу' : event.stage}</b>
              <small>{dateText(event.changedAtUtc)} · користувач №{event.changedByUserId}</small>
            </div>
          </div>)}
        </section>
      </>
    })() : null}

    {selectedId != null && <div className="ag-details-actions">
      <Button kind="secondary" disabled={busy} onClick={() => openDetails(selectedId)}>Оновити деталі</Button>
      <Button kind="secondary" disabled={busy} onClick={backToList}>Мої угоди</Button>
    </div>}
    <Footer />
  </main></div>
}
