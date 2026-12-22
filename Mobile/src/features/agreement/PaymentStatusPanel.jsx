import { paymentStatusView } from './paymentStatusModel.js'
import './paymentStatus.css'

function StatusLine({ title, status }) {
  return <div className="ag-payment-status-line">
    <span>{title}</span>
    <strong className={'ag-payment-status ' + status.tone}>
      {status.tone === 'success' ? '✓ ' : ''}{status.label}
    </strong>
  </div>
}

export default function PaymentStatusPanel({ raw, demoProviderResult, paymentDetail }) {
  const view = paymentStatusView(raw, { demoProviderResult, paymentDetail })
  if (!view) return null
  return <section className="ag-panel ag-payment-panel">
    <h2>Оплата</h2>
    {view.requester && <div className="ag-payment-block">
      <h3>Оплата замовника</h3>
      <div className="ag-payment-amount">
        <small>Загальна сума угоди</small><strong>{view.requester.total}</strong>
      </div>
      <dl className="ag-payment-breakdown">
        <div><dt>Винагорода кур’єру</dt><dd>{view.requester.reward}</dd></div>
        <div><dt>Комісія PassBy</dt><dd>{view.requester.commission}</dd></div>
      </dl>
      <div className="ag-payment-status-list">
        <StatusLine title="Авторизація оплати" status={view.requester.authorization} />
        <StatusLine title="Остаточне списання" status={view.requester.settlement} />
      </div>
    </div>}
    {view.courier && <div className="ag-payment-block">
      <h3>Винагорода кур’єра</h3>
      <div className="ag-payment-amount">
        <small>Сума винагороди</small><strong>{view.courier.reward}</strong>
      </div>
      <div className="ag-payment-status-list">
        <StatusLine title="Виплата винагороди" status={view.courier.payout} />
      </div>
    </div>}
    {view.message && <p className="ag-payment-note" role="status">{view.message}</p>}
    {view.detailNotice && <p className="ag-payment-note" role="status">{view.detailNotice}</p>}
  </section>
}
