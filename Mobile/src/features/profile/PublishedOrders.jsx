import { useState } from 'react'
import { publishedOrdersApi } from './profileApi.js'
import PublicProfile, { LoadState, useResource } from './PublicProfile.jsx'
import { coords, orderAuthor, rewardLabel } from './orderSearchModel.js'
import { formatNumber, formatDate, hasNumber } from './profileModel.js'
import './profile.css'

function OrderCard({ order, viewerId, onOpen }) {
  const author = orderAuthor(order, viewerId)
  const date = formatDate(order.departureTimeAtUtc, { day: 'numeric', month: 'long', year: 'numeric', hour: '2-digit', minute: '2-digit' })
  return <article className="pbp-card pbp-order">
    <div className="pbp-order-top">
      <h2>Замовлення №{order.delivererIntentId}</h2>
      <span>{rewardLabel(order.minRewardReceived, order.maxRewardReceived)}</span>
    </div>
    <div className="pbp-route">
      <div><small>Відправлення</small><strong>{coords(order.startLatitude, order.startLongitude)}</strong></div>
      <div><small>Призначення</small><strong>{coords(order.endLatitude, order.endLongitude)}</strong></div>
    </div>
    {date && <p className="pbp-muted">Час виїзду: {date}</p>}
    {hasNumber(order.availableMaxWeight) && <p className="pbp-muted">Максимальна вага: {formatNumber(order.availableMaxWeight)} кг</p>}
    {author ? <button className="button secondary" onClick={() => onOpen(author)}>Профіль кур’єра</button> :
      <p className="pbp-muted">Профіль автора недоступний.</p>}
  </article>
}

export default function PublishedOrders({ ui, onBack, viewerId }) {
  const { PageHeader, Footer } = ui
  const [sortBy, setSortBy] = useState('departureSoonest')
  const [page, setPage] = useState(1)
  const [target, setTarget] = useState(null)
  const resource = useResource(() => publishedOrdersApi.search(page, sortBy), `${page}:${sortBy}`)
  if (target) return <PublicProfile userId={target.userId} initialRole={target.role} ui={ui} onBack={() => setTarget(null)} />
  return <main className="screen pbp-screen">
    <PageHeader title="Пошук кур’єра" back={onBack} />
    <section className="pbp-card">
      <h2>Замовлення кур’єрів</h2>
      <label className="pbp-point-selector">Сортування
        <select value={sortBy} onChange={event => { setPage(1); setSortBy(event.target.value) }}>
          <option value="departureSoonest">Найближчий час виїзду</option>
          <option value="rewardAsc">Від меншої винагороди</option>
          <option value="rewardDesc">Від більшої винагороди</option>
        </select>
      </label>
    </section>
    {resource.loading || resource.error ? <LoadState resource={resource} /> : <>
      {resource.data.items.length === 0 ? <section className="pbp-card"><p className="pbp-muted">{page === 1 ? 'Публічних замовлень поки немає.' : 'На цій сторінці немає замовлень.'}</p></section> :
        resource.data.items.map(order => <OrderCard key={order.delivererIntentId} order={order} viewerId={viewerId} onOpen={setTarget} />)}
      {(page > 1 || resource.data.hasMore) && <div className="pbp-pagination">
        <button className="button secondary" disabled={page === 1} onClick={() => setPage(p => p - 1)}>Назад</button>
        <span>Сторінка {page}</span>
        <button className="button secondary" disabled={!resource.data.hasMore || page === 1000000} onClick={() => setPage(p => p + 1)}>Далі</button>
      </div>}
      <button className="button secondary" onClick={resource.retry}>Оновити замовлення</button>
    </>}
    <Footer />
  </main>
}
