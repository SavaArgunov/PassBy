import { useEffect, useMemo, useRef, useState } from 'react'
import ReviewDialog from './ReviewDialog.jsx'
import ReviewEntry from './ReviewEntry.jsx'
import { createMockReviewService, people, reviewDeals } from './mockReviewService.js'
import './reviews.css'

const storageKey = 'passby:reviews-demo:v1'
const blank = { rating: 0, comment: '' }
const preview = { rating: 4, comment: 'Кур’єр був на зв’язку й доставив посилку в узгоджений час.' }

function readReviews() {
  const data = JSON.parse(sessionStorage.getItem(storageKey) ?? '[]')
  if (!Array.isArray(data)) throw new Error('Invalid demo storage')
  return data
}

export default function ReviewsDemo({ PageHeader, Button }) {
  const [actor, setActor] = useState('requester')
  const [view, setView] = useState('deal')
  const [selected, setSelected] = useState('1048')
  const [version, refresh] = useState(0)
  const [access, setAccess] = useState({})
  const [opened, setOpened] = useState(null)
  const [drafts, setDrafts] = useState({})
  const [simulateFailure, setSimulateFailure] = useState(false)
  const showPreview = useRef(true)
  const mock = useMemo(() => createMockReviewService({
    read: readReviews,
    write: reviews => sessionStorage.setItem(storageKey, JSON.stringify(reviews)),
  }), [])
  const service = useMemo(() => mock.forActor(people[actor].id), [mock, actor])

  useEffect(() => {
    let current = true
    for (const deal of reviewDeals) {
      service.getEligibility(deal.id).then(value => {
        if (!current) return
        setAccess(previous => ({ ...previous, [deal.id]: { value } }))
        if (deal.id === '1048' && showPreview.current) {
          showPreview.current = false
          if (value.canCreateReview) {
            setDrafts(previous => ({ ...previous, 'requester:1048': preview }))
            setOpened(value)
          }
        }
      }).catch(() => {
        if (current) setAccess(previous => ({ ...previous, [deal.id]: { error: true } }))
      })
    }
    return () => { current = false }
  }, [service, version])

  function reload() {
    setAccess({})
    refresh(value => value + 1)
  }

  function changeActor(value) {
    if (value === actor) return
    showPreview.current = false
    setAccess({})
    setActor(value)
  }

  const deal = reviewDeals.find(item => item.id === selected)
  const draftKey = opened && `${actor}:${opened.negotiationId}`

  function renderEntry(item) {
    return <ReviewEntry access={access[item.id] ?? { loading: true }} Button={Button}
      onOpen={value => { showPreview.current = false; setOpened(value) }} onRetry={reload} />
  }

  function openDeal(id) {
    showPreview.current = false
    setSelected(id)
    setView('deal')
  }

  return <main className="rv-screen">
    <PageHeader right={<span className="rv-avatar" aria-label={people[actor].name}>{people[actor].name[0]}</span>} />
    {view === 'deal' ? <section className="rv-summary">
      <p className="rv-eyebrow">Угода · {deal.reference}</p>
      <h1>{deal.isFinalized ? 'Посилку вручено' : 'Посилка в дорозі'}</h1>
      <p>{deal.isFinalized ? 'Отримувач підтвердив вручення QR-кодом.' : 'Угода ще не завершена.'}</p>
      <div className="rv-entry">{renderEntry(deal)}</div>
      <Button type="button" kind="secondary" onClick={() => { showPreview.current = false; setView('history') }}>Історія активності</Button>
    </section> : <section className="rv-history">
      <h1>Історія активності</h1>
      {reviewDeals.map(item => <article className="rv-summary" key={item.id}>
        <p className="rv-eyebrow">Угода · {item.reference}</p>
        <h2>{item.isFinalized ? 'Завершено' : 'У дорозі'}</h2>
        <div className="rv-entry">{renderEntry(item)}</div>
        <Button type="button" kind="secondary" onClick={() => openDeal(item.id)}>Деталі угоди {item.reference}</Button>
      </article>)}
    </section>}
    <aside className="rv-demo-controls" aria-label="Демонстраційні налаштування">
      <b>Демонстрація відгуків</b>
      <label>Ви в угоді<select value={actor} onChange={event => changeActor(event.target.value)}>
        <option value="requester">Замовник</option><option value="courier">Кур’єр</option>
      </select></label>
      <label>Угода<select value={selected} onChange={event => openDeal(event.target.value)}>
        <option value="1048">PB-1048 · Завершено</option>
        <option value="1051">PB-1051 · У дорозі</option>
        <option value="1055">PB-1055 · Відгук залишено</option>
      </select></label>
      <label className="rv-failure"><input type="checkbox" checked={simulateFailure} onChange={event => {
        setSimulateFailure(event.target.checked)
        mock.failNextSubmission(event.target.checked)
      }} /> Імітувати помилку наступної публікації</label>
    </aside>
    {opened && <ReviewDialog eligibility={opened} service={service} Button={Button}
      draft={drafts[draftKey] ?? blank}
      onDraft={value => setDrafts(previous => ({ ...previous, [draftKey]: value }))}
      onClose={() => setOpened(null)}
      onError={error => { if (error?.code === 'NETWORK') setSimulateFailure(false) }}
      onCreated={({ eligibility }) => {
        setAccess(previous => ({ ...previous, [eligibility.negotiationId]: { value: eligibility } }))
        setDrafts(previous => ({ ...previous, [draftKey]: blank }))
      }}
      onEligibilityChanged={reload} />}
  </main>
}
