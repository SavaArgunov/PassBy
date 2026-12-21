import { useEffect, useState } from 'react'
import { profileApi } from './profileApi.js'
import {
  ROLES, roleName, formatNumber, formatPercent, formatDate, fullName,
  ratingState, profileError, hasCount,
} from './profileModel.js'
import './profile.css'

export function useResource(load, key) {
  const [revision, setRevision] = useState(0)
  const [state, setState] = useState({ key, revision, loading: true, data: null, error: null })
  useEffect(() => {
    let current = true
    setState({ key, revision, loading: true, data: null, error: null })
    Promise.resolve().then(load).then(
      data => { if (current) setState({ key, revision, loading: false, data, error: null }) },
      error => { if (current) setState({ key, revision, loading: false, data: null, error }) },
    )
    return () => { current = false }
  }, [key, revision])
  return { ...(state.key === key && state.revision === revision ? state : { loading: true, data: null, error: null }), retry: () => setRevision(n => n + 1) }
}

export function RatingSummary({ rating, onOpen }) {
  const { kind, count, average } = ratingState(rating)
  const contents = <>
    <span className="pbp-star" aria-hidden="true">★</span>
    <span><strong>{kind === 'rated' ? `${formatNumber(average)} із 5` : kind === 'empty' ? 'Поки без оцінок' : 'Рейтинг недоступний'}</strong>
      {count != null && <small>{formatNumber(count)} · відгуків</small>}
    </span>
    {onOpen && <span className="pbp-chevron" aria-hidden="true">›</span>}
  </>
  return onOpen
    ? <button type="button" className="pbp-rating" onClick={onOpen} aria-label="Переглянути відгуки">{contents}</button>
    : <div className="pbp-rating">{contents}</div>
}

export function RoleSwitch({ role, onChange, roles = ROLES }) {
  return <div className="pbp-tabs" aria-label="Роль користувача">
    {roles.map(item => <button key={item} type="button" className={role === item ? 'pbp-selected' : ''} aria-pressed={role === item} onClick={() => onChange(item)}>{roleName(item)}</button>)}
  </div>
}

export function LoadState({ resource, nested = false }) {
  const className = nested ? "pbp-inline-state" : "pbp-card"
  if (resource.loading) return <section className={className} role="status">Завантаження…</section>
  if (resource.error) return <section className={className + " pbp-error"}><p role="alert">{profileError(resource.error)}</p><button className="button secondary" onClick={resource.retry}>Спробувати ще раз</button></section>
  return null
}

export function Metric({ value, label }) {
  return <div className="pbp-metric"><strong>{value}</strong><small>{label}</small></div>
}

export function ProfileIdentity({ profile, role }) {
  const name = fullName(profile)
  const registered = formatDate(profile.registeredAtUtc, { month: 'long', year: 'numeric' })
  return <div className="pbp-identity">
    <span className="pbp-avatar" aria-hidden="true">{name[0]?.toUpperCase() || 'Я'}</span>
    <h1>{name}</h1>
    <p>{roleName(role)}</p>
    {profile.isVerified === true && <span className="pbp-verified">✓ Особу підтверджено</span>}
    {registered && <small>На PassBy з {registered}</small>}
  </div>
}

function ProfileRole({ userId, role, onReviews, tabs }) {
  const resource = useResource(() => profileApi.publicProfile(userId, role), `${userId}:${role}`)
  if (resource.loading || resource.error) return <>{tabs}<LoadState resource={resource} /></>
  const profile = resource.data
  const stats = profile.statistics
  const hasData = stats && (hasCount(stats.fulfilledDealCount) || hasCount(stats.failedDealCount))
  return <>
    <section className="pbp-card">
      <ProfileIdentity profile={profile} role={role} />
      <RatingSummary rating={profile.rating} onOpen={() => onReviews(profile)} />
    </section>
    {tabs}
    <section className="pbp-card">
      <h2>{role === 'Deliverer' ? 'Досвід кур’єра' : 'Досвід відправника'}</h2>
      {hasData ? <>
        <div className="pbp-metrics">
          <Metric value={formatNumber(stats.fulfilledDealCount)} label="Виконано угод" />
          <Metric value={formatPercent(stats.dealSuccessRatePercent)} label="Успішність угод" />
          <Metric value={formatNumber(stats.failedDealCount)} label="Невиконані угоди" />
        </div>
        {stats.fulfilledDealCount === 0 && stats.failedDealCount === 0 && <p className="pbp-muted">Завершених угод поки немає.</p>}
      </> : <p className="pbp-muted">Статистичні дані поки недоступні.</p>}
    </section>
  </>
}

function ReviewItem({ review }) {
  const author = fullName(review.author, 'Анонімний користувач')
  const date = formatDate(review.createdAtUtc)
  return <article className="pbp-review">
    <div className="pbp-review-top"><div><strong>{author}</strong>{date && <small>{date}</small>}</div>
      <span className="pbp-review-score">{Number.isInteger(review.rating) && review.rating >= 1 && review.rating <= 5 ? `★ ${review.rating} із 5` : 'Без оцінки'}</span></div>
    {review.comment && <p>{review.comment}</p>}
  </article>
}

export function ReviewsPanel({ userId, role }) {
  const [page, setPage] = useState(1)
  const [sortBy, setSortBy] = useState('dateDesc')
  const resource = useResource(async () => {
    const data = await profileApi.reviews(userId, role, page, sortBy)
    if (!Array.isArray(data?.items) || typeof data.hasMore !== 'boolean' || data.page !== page) throw new Error('Неочікуваний формат відгуків.')
    return data
  }, `${userId}:${role}:${page}:${sortBy}`)
  return <section className="pbp-card">
    <div className="pbp-review-heading"><h2>Відгуки</h2>
      <label className="pbp-sort"><span className="pbp-sr-only">Сортування</span>
        <select value={sortBy} onChange={event => { setPage(1); setSortBy(event.target.value) }}>
          <option value="dateDesc">Спочатку нові</option><option value="dateAsc">Спочатку старі</option>
        </select>
      </label></div>
    {resource.loading || resource.error ? <LoadState resource={resource} nested /> : <>
      <RatingSummary rating={resource.data.rating} />
      {resource.data.items.length === 0 ? <p className="pbp-muted">{page === 1 ? 'Відгуків поки немає.' : 'На цій сторінці немає відгуків.'}</p> :
        resource.data.items.map(review => <ReviewItem key={review.reviewId} review={review} />)}
      {(page > 1 || resource.data.hasMore) && <div className="pbp-pagination">
        <button className="button secondary" disabled={page === 1} onClick={() => setPage(p => p - 1)}>Назад</button>
        <span>Сторінка {page}</span>
        <button className="button secondary" disabled={!resource.data.hasMore || page === 1000000} onClick={() => setPage(p => p + 1)}>Далі</button>
      </div>}
    </>}
  </section>
}

export default function PublicProfile({ userId, initialRole = 'Deliverer', ui, onBack }) {
  const { PageHeader, Footer } = ui
  const [role, setRole] = useState(ROLES.includes(initialRole) ? initialRole : 'Deliverer')
  const [reviewProfile, setReviewProfile] = useState(null)
  const chooseRole = value => { setReviewProfile(null); setRole(value) }
  return <main className="screen pbp-screen">
    <PageHeader title={reviewProfile ? 'Відгуки' : 'Публічний профіль'} back={reviewProfile ? () => setReviewProfile(null) : onBack} />
    {reviewProfile ? <>
      <section className="pbp-card"><ProfileIdentity profile={reviewProfile} role={role} /></section>
      <ReviewsPanel key={`${userId}:${role}`} userId={userId} role={role} />
    </> : <>
      <ProfileRole key={`${userId}:${role}`} userId={userId} role={role} onReviews={setReviewProfile} tabs={<RoleSwitch role={role} onChange={chooseRole} />} />
    </>}
    <Footer />
  </main>
}

export function OwnRating({ userId, role, onOpen }) {
  const resource = useResource(() => profileApi.reviews(userId, role), `${userId}:${role}`)
  if (resource.loading || resource.error) return <LoadState resource={resource} nested />
  return <RatingSummary rating={resource.data?.rating} onOpen={onOpen} />
}

export function OwnReviews({ userId, initialRole, roles, ui, onBack }) {
  const { PageHeader, Footer } = ui
  const allowed = ROLES.filter(role => roles.includes(role))
  const [role, setRole] = useState(allowed.includes(initialRole) ? initialRole : allowed[0])
  return <main className="screen pbp-screen">
    <PageHeader title="Мої відгуки" back={onBack} />
    {allowed.length > 0 ? <>
      <RoleSwitch role={role} onChange={setRole} roles={allowed} />
      <ReviewsPanel key={`${userId}:${role}`} userId={userId} role={role} />
    </> : <section className="pbp-card"><p>Для перегляду потрібна активна роль.</p></section>}
    <Footer />
  </main>
}

// Real account mode. A public-profile 404 must not block reading one's own
// reviews: the server permits own active-role reviews even without verification.
function OwnIdentity({ account, role }) {
  const resource = useResource(() => profileApi.publicProfile(account.userId, role), `${account.userId}:${role}:own`)
  if (resource.data) return <ProfileIdentity profile={resource.data} role={role} />
  return <div className="pbp-identity">
    <span className="pbp-avatar" aria-hidden="true">Я</span>
    <h1>Мій профіль</h1>
    <p>{account.email}</p>
    {resource.loading && <small role="status">Завантаження публічних даних…</small>}
    {resource.error?.status === 404 && <small>Публічні дані для цієї ролі недоступні.</small>}
    {resource.error && resource.error.status !== 404 &&
      <small role="alert">{profileError(resource.error)}</small>}
  </div>
}

export function OwnProfileCard({ account, roles, role, onRoleChange, onReviews }) {
  const active = roles.includes(role) ? role : roles[0]
  return <section className="pbp-card">
    {active ? <>
      <OwnIdentity key={`${account.userId}:${active}`} account={account} role={active} />
      <RoleSwitch role={active} onChange={onRoleChange} roles={roles} />
      <OwnRating key={`${account.userId}:${active}`} userId={account.userId} role={active} onOpen={() => onReviews(active)} />
    </> : <div className="pbp-identity">
      <span className="pbp-avatar" aria-hidden="true">Я</span>
      <h1>Мій профіль</h1><p>{account.email}</p>
      <small>Додайте активну роль для перегляду рейтингу.</small>
    </div>}
    <div className="pbp-account-info"><small>Email</small><b>{account.email}</b><small>ID користувача</small><b>{account.userId}</b></div>
  </section>
}
