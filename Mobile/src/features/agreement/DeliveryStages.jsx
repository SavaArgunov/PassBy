
import { getDeliveryStages } from './agreementModel.js'
import './delivery.css'

export default function DeliveryStages({ deal }) {
  const stages = getDeliveryStages(deal)

  const isProblem =
    !!deal?.deliveryProblemReason ||
    deal?.dealExecutionStatusCode === 'Problem'

  const isCancelled =
    deal?.dealExecutionStatusCode === 'Failed'

  return (
    <section className="ag-panel delivery-stages">
      <h2>Виконання угоди</h2>

      <ol className="delivery-timeline">
        {stages.map((stage, index) => (
          <li
            key={stage.id}
            className={`delivery-stage ${stage.status}`}
          >
            <span className="delivery-stage-icon">
              {stage.status === 'completed'
                ? '✓'
                : stage.status === 'problem'
                  ? '!'
                  : index + 1}
            </span>

            <div className="delivery-stage-content">
              <h3>{stage.title}</h3>
              <p>{stage.description}</p>

              <span className="delivery-stage-status">
                {stage.status === 'completed'
                  ? 'Виконано'
                  : stage.status === 'problem'
                    ? 'Проблема'
                    : stage.status === 'current'
                      ? 'Поточний етап'
                      : 'Очікується'}
              </span>

              {stage.date && (
                <small className="delivery-stage-date">
                  {new Date(stage.date).toLocaleString('uk-UA')}
                </small>
              )}
            </div>
          </li>
        ))}
      </ol>

      {isProblem && (
        <div className="delivery-problem" role="alert">
          <h3>⚠ Проблема</h3>
          <p>
            {deal.deliveryProblemReason ||
              deal.problemReason ||
              'Причину не зазначено'}
          </p>
        </div>
      )}

      {isCancelled && (
        <div className="delivery-problem">
          <h3>Угоду скасовано</h3>
          <p>Подальше виконання доставки припинено.</p>
        </div>
      )}
    </section>
  )
}
