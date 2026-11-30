
import { useState } from 'react'
import { money, completionRole } from './agreementModel.js'
import './delivery.css'

export default function DeliveryCompletion({
  deal,
  context,
  actorUserId,
  busy = false,
  onConfirm,
  onReportProblem,
}) {
  const [showProblem, setShowProblem] = useState(false)
  const [reason, setReason] = useState('')

  const role = completionRole(context, actorUserId)

  const delivererConfirmed = !!deal?.delivererConfirmedAtUtc
  const requesterConfirmed = !!deal?.requesterConfirmedAtUtc

  const completed = delivererConfirmed && requesterConfirmed
  const problem = deal?.deliveryProblemReason

  const currentUserConfirmed =
  role === 'Deliverer'
    ? delivererConfirmed
    : role === 'DeliveryRequester'
      ? requesterConfirmed
      : false

  const available = [
    'InTransit',
    'AwaitingPayout',
    'Fulfilled',
  ].includes(deal?.dealExecutionStatusCode)

  if (!deal || !available) return null

  return (
    <section className="ag-panel delivery-completion">
      <h2>Завершення доставки</h2>

      <p className="delivery-description">
        Підтвердьте завершення доставки після
        отримання посилки.
      </p>

      <div className="delivery-summary">
        <p>Замовлення: <b>{deal.order.id}</b></p>

        <p>
          Маршрут: <b>
            {deal.order.from} → {deal.order.to}
          </b>
        </p>

        <p>Посилка: <b>{deal.order.parcel}</b></p>

        <p>
          Винагорода: <b>
            {money(deal.rewardKopecks)}
          </b>
        </p>
      </div>

      <h3>Підтвердження учасників</h3>

      <div className="delivery-confirmations">

        <div className={`delivery-confirmation ${
          delivererConfirmed ? 'confirmed' : ''
        }`}>
          <b>Кур’єр</b>
          <small>{context.deliverer.name}</small>

          <span>
            {delivererConfirmed
              ? '✓ Підтверджено'
              : 'Очікується підтвердження'}
          </span>
        </div>

        <div className={`delivery-confirmation ${
          requesterConfirmed ? 'confirmed' : ''
        }`}>
          <b>Замовник / Отримувач</b>
<small>{context.deliveryRequester.name}</small>
<small>{context.receiver.name}</small>

          <span>
            {requesterConfirmed
              ? '✓ Підтверджено'
              : 'Очікується підтвердження'}
          </span>
        </div>

      </div>

      {problem ? (
        <div className="delivery-problem">
          <b>Проблема з доставкою</b>
          <p>{problem}</p>
        </div>
      ) : completed ? (
        <div className="delivery-success">
          <b>✓ Доставку успішно завершено</b>
          <p>
            Обидві сторони підтвердили
            завершення доставки.
          </p>
        </div>
      ) : (
        <>
          {currentUserConfirmed ? (
            <div className="delivery-waiting">
              Ваше підтвердження зафіксовано.
              Очікується підтвердження іншої сторони.
            </div>
          ) : role && (
            <button
              type="button"
              className="delivery-primary-button"
              disabled={busy || !onConfirm}
              onClick={onConfirm}
            >
              Підтвердити завершення доставки
            </button>
          )}

          {role && (
            <button
              type="button"
              className="delivery-problem-button"
              disabled={busy || !onReportProblem}
              onClick={() => setShowProblem(!showProblem)}
            >
              Повідомити про проблему
            </button>
          )}

        {role && showProblem && (
            <div className="delivery-problem-form">
              <label htmlFor="delivery-problem-reason">
                Причина проблеми
              </label>

              <textarea
                id="delivery-problem-reason"
                value={reason}
                onChange={event => setReason(event.target.value)}
                placeholder="Опишіть проблему з доставкою..."
                maxLength={1000}
              />

              <button
                type="button"
                className="delivery-primary-button"
                disabled={busy || !reason.trim() || !onReportProblem}
                onClick={async () => {
                  const success = await onReportProblem(reason.trim())

                  if (success) {
                    setReason('')
                    setShowProblem(false)
                  }
                }}
              >
                Надіслати повідомлення
              </button>
            </div>
          )}
        </>
      )}
    </section>
  )
}
