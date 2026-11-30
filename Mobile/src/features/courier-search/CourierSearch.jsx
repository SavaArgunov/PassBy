import { useEffect, useMemo, useState } from 'react'
import { formatNumber, formatRange, getEligibleContexts, initialFilters, initialManualFilters } from './searchModel.js'
import { SORT_OPTIONS } from './searchSort.js'
import { formatServerReward } from './serverDecimal.js'
import { createDemoRepository, DEMO_ORDERS, DEMO_OWNER } from './services/courierSearchRepository.js'
import { createApiCourierSearchRepository } from './services/apiCourierSearchRepository.js'
import { apiClient } from '../../api/runtime.js'
import { readLocalOrderData } from './services/localOrderReader.js'
import { useCourierSearch } from './useCourierSearch.js'
import './courierSearch.css'

const validationLabels = { departurefrom:'Час відправлення від', departureto:'Час відправлення до', weight:'Вага', length:'Довжина', depth:'Глибина', height:'Висота', minreward:'Мінімальна винагорода', maxreward:'Максимальна винагорода', sortby:'Сортування', page:'Сторінка', pagesize:'Розмір сторінки' }
function ValidationFields({ errors }) {
  const labels = Object.keys(errors || {}).filter(key=>Object.hasOwn(validationLabels,key)).map(key=>validationLabels[key])
  return labels.length ? <p>Перевірте поля: {labels.join(', ')}.</p> : null
}

function Capacity({ capacity }) {
  const bound = value => value == null ? 'без ліміту' : formatNumber(value)
  return <span>{capacity.weight == null ? 'Вага без ліміту' : `до ${bound(capacity.weight)} кг`} · {['length', 'depth', 'height'].map(key => bound(capacity[key])).join(' × ')} см</span>
}

function ResultCard({ offer, now }) {
  const date = offer.departureMs == null ? 'Час не вказано' : new Intl.DateTimeFormat('uk-UA', { dateStyle: 'medium', timeStyle: 'short' }).format(offer.departureMs)
  return <article className="cs-result-card">
    <div className="cs-result-top"><span className="cs-result-avatar" aria-hidden="true">{offer.name?.slice(0, 1) || 'К'}</span><div><h3>{offer.name || 'Кур’єр'}</h3><small>Пропозиція {offer.id}</small></div></div>
    <h3>{offer.fromLabel || `${offer.coordinates.from.latitude}, ${offer.coordinates.from.longitude}`} → {offer.toLabel || `${offer.coordinates.to.latitude}, ${offer.coordinates.to.longitude}`}</h3>
    <p className="cs-departure">{date}{offer.departureMs !== null && offer.departureMs < now && <span className="cs-past">Дата минула</span>}</p>
    <div className="cs-capacity"><small>Допустима вага та габарити</small><Capacity capacity={offer.capacity} /></div>
    <div className="cs-reward"><small>Очікувана винагорода без комісії</small><b>{offer.rewardInUah ? formatServerReward(offer.reward) : formatRange(offer.reward)}</b></div>
  </article>
}

export default function CourierSearch({ account, demo = false, canDemo, onDemo, onBack, onCreateOrder, onCourierMode, onSignIn, ui }) {
  const { PageHeader, Footer, Button, Field } = ui
  const ownerId = demo ? DEMO_OWNER : account?.email
  const [data, setData] = useState(null)
  const [storageError, setStorageError] = useState('')
  const [reload, setReload] = useState(0)
  const [selectedId, setSelectedId] = useState('')
  const [mode, setMode] = useState('order')
  const [orderFilters, setOrderFilters] = useState(() => initialFilters())
  const [manualFilters, setManualFilters] = useState(initialManualFilters)
  const manual = mode === 'manual'
  const filters = manual ? manualFilters : orderFilters
  const [scenario, setScenario] = useState('all')
  useEffect(() => {
    function read() {
      try { setData(demo ? DEMO_ORDERS : readLocalOrderData(account?.email)); setStorageError('') }
      catch (reason) { setData(null); setStorageError(reason.message) }
    }
    read()
    const onStorage = event => { if (!event.key || event.key === `passby-orders:${account?.email}` || event.key === `passby-parcels:${account?.email}`) read() }
    window.addEventListener('storage', onStorage)
    return () => window.removeEventListener('storage', onStorage)
  }, [account?.email, demo, reload])
  const { contexts, excluded } = useMemo(() => getEligibleContexts(data || { orders: [], parcels: [] }, ownerId, {server:!demo}), [data, ownerId, demo])
  const context = contexts.find(item => item.id === selectedId) || contexts[0] || null
  useEffect(() => { setOrderFilters(initialFilters(context)) }, [context])
  const repository = useMemo(() => demo ? createDemoRepository() : createApiCourierSearchRepository(apiClient), [demo, account?.email])
  const { result, search, loadMore, invalidate } = useCourierSearch(repository, manual ? null : context, filters, scenario, { mode, ownerId, demo })
  const now = Date.now()
  function change(key, value) { (manual ? setManualFilters : setOrderFilters)(current => ({ ...current, [key]: value })) }
  function reset() { if (manual) setManualFilters(initialManualFilters()); else setOrderFilters(initialFilters(context)); invalidate() }
  const busy = result.status === 'loading' || result.loadingMore
  return <main className="screen form-screen search-screen courier-search-screen">
    <PageHeader title="Пошук" back={onBack} backIcon="/figma-assets/search-icon.svg" />
    <div className="segmented cs-role-switch" aria-label="Напрям пошуку"><button className="selected" aria-pressed="true">Замовник</button><button aria-pressed="false" onClick={onCourierMode}>Кур’єр</button></div>
    <div className="segmented cs-mode-switch" aria-label="Режим пошуку"><button className={!manual ? 'selected' : ''} aria-pressed={!manual} onClick={() => setMode('order')}>За замовленням</button><button className={manual ? 'selected' : ''} aria-pressed={manual} onClick={() => setMode('manual')}>Ручний пошук</button></div>
    {demo ? <aside className="cs-demo"><b>Демонстраційний режим</b><p>Тестові замовлення й пропозиції. Дані вашого акаунта не змінюються.</p><label>Сценарій<select value={scenario} onChange={event => setScenario(event.target.value)}><option value="all">Усі демонстраційні пропозиції</option><option value="empty">Порожня вибірка</option><option value="error">Технічна помилка</option></select></label><button onClick={() => onDemo(false)}>До власних замовлень</button></aside>
      : <p className="cs-source-note">Пропозиції кур’єрів із сервера. Власні замовлення й посилки зберігаються на цьому пристрої.</p>}
    {!demo && <section className="hint-card cs-intro" role="note"><b>Пошук за маршрутом поки недоступний</b><p>Сервер не враховує міста відправлення й призначення. Результати підібрані лише за вагою, габаритами, часом і винагородою. Маршрут замовлення показано для довідки.</p></section>}
    {!manual && storageError ? <section className="cs-state cs-error" role="alert"><h2>Не вдалося завантажити замовлення</h2><p>{storageError}</p><Button onClick={() => setReload(value => value + 1)}>Спробувати ще раз</Button></section>
      : !manual && !data ? <p role="status">Завантаження замовлень…</p>
        : !manual && !context ? <section className="cs-state"><h2>Немає замовлень для пошуку</h2><p>{!ownerId ? 'Увійдіть, щоб обрати власне замовлення.' : 'Створіть замовлення замовника та вкажіть посилку з вагою й усіма габаритами. Чернетки та відомі недоступні замовлення не використовуються.'}</p>{!!excluded && <p>Недоступних або неповних замовлень: {excluded}.</p>}<Button onClick={ownerId ? onCreateOrder : onBack}>{ownerId ? 'Створити замовлення' : 'До входу'}</Button><button className="cs-demo-link" onClick={() => setMode('manual')}>Перейти до ручного пошуку</button></section>
          : <>
            {manual ? <section className="hint-card search-intro cs-intro"><b>Ручний пошук</b><p>Задайте потрібні параметри без вибору замовлення. Незаповнені поля не обмежують пошук.</p></section> : <>
            <label className="field search-order-select cs-order-select"><span>Моє замовлення</span><select value={context.id} onChange={event => setSelectedId(event.target.value)}>{contexts.map(item => <option key={item.id} value={item.id}>{item.id} · {item.order.from} → {item.order.to}</option>)}</select></label>
            <section className="hint-card search-intro cs-intro"><b>Пошук за замовленням</b><p>{demo ? 'Використаємо маршрут і параметри посилки з вашого існуючого замовлення.' : 'Використаємо вагу, габарити посилки й бюджет вашого замовлення. Маршрут не враховується.'}</p></section>
            <section className="search-order-card cs-order-card">
              <span className="eyebrow">МОЄ ЗАМОВЛЕННЯ</span><h2>{context.route.from.charAt(0).toUpperCase() + context.route.from.slice(1)} → {context.route.to.charAt(0).toUpperCase() + context.route.to.slice(1)}</h2>
              <div className="cs-order-row"><small>Посилка</small><b>{context.parcel.name}</b></div>
              <div className="package-size"><small>Вага та габарити</small><b>{formatNumber(context.packageSize.weight)} кг · {['length', 'depth', 'height'].map(key => formatNumber(context.packageSize[key])).join(' × ')} см</b></div>
              <div className="search-place"><small>Звідки</small><b>{context.order.from}</b></div><div className="search-place"><small>Куди</small><b>{context.order.to}</b></div>
              <div className="cs-order-row"><small>Бюджет без комісії</small><b>{demo ? formatRange(context.budget) : formatServerReward(context.budget)}</b></div>
            </section>
            </>}
            <form className="cs-search-form" onSubmit={event => { event.preventDefault(); search() }} noValidate>
              <details className="cs-filters" key={mode} open={manual}><summary>Фільтри пошуку<span>Маршрут, час, посилка, бюджет</span></summary>
                <div className="cs-filter-content">
                  {!manual && <p className="cs-help">Умови посилки та бюджет замовлення враховуються завжди. Додаткові поля лише звужують пошук.</p>}
                  <fieldset><legend>Маршрут та посилка</legend><Field label="Звідки" readOnly={!manual || !demo} required={false} value={manual ? filters.routeFrom : context.order.from} onChange={manual ? event => change('routeFrom', event.target.value) : undefined} placeholder={manual ? (demo ? 'Будь-яке місто' : 'Поки недоступно') : undefined} /><Field label="Куди" readOnly={!manual || !demo} required={false} value={manual ? filters.routeTo : context.order.to} onChange={manual ? event => change('routeTo', event.target.value) : undefined} placeholder={manual ? (demo ? 'Будь-яке місто' : 'Поки недоступно') : undefined} /><div className="cs-size-grid">{[['weight','Вага, кг'],['length','Довжина, см'],['depth','Глибина, см'],['height','Висота, см']].map(([key,label]) => <Field key={key} label={label} readOnly={!manual} required={false} inputMode="decimal" value={manual ? filters[key] : formatNumber(context.packageSize[key])} onChange={manual ? event => change(key, event.target.value) : undefined} placeholder={manual ? 'Не вказано' : undefined} />)}</div></fieldset>
                  <fieldset><legend>Відправлення кур’єра</legend><label className="field"><span>Коли</span><select value={filters.timeMode} onChange={event => change('timeMode', event.target.value)}><option value="any">Будь-який час</option><option value="day">Обрана дата</option><option value="interval">Часовий інтервал</option></select></label>
                    {filters.timeMode === 'day' && <Field label="Дата відправлення" type="date" required={false} value={filters.day} onChange={event => change('day', event.target.value)} />}
                    {filters.timeMode === 'interval' && <><Field label="Від" type="datetime-local" required={false} value={filters.fromTime} onChange={event => change('fromTime', event.target.value)} /><Field label="До" type="datetime-local" required={false} value={filters.toTime} onChange={event => change('toTime', event.target.value)} /></>}
                  </fieldset>
                  <fieldset><legend>Бажана винагорода, грн</legend><div className="cs-two"><Field label="Від (мін.)" required={false} inputMode="decimal" value={filters.minPrice} onChange={event => change('minPrice', event.target.value)} placeholder="Без межі" /><Field label="До (макс.)" required={false} inputMode="decimal" value={filters.maxPrice} onChange={event => change('maxPrice', event.target.value)} placeholder="Без межі" /></div><p className="cs-help">{manual ? 'Без комісії PassBy.' : 'Без комісії PassBy. Потрібен перетин із бюджетом замовлення.'}</p></fieldset>
                </div>
              </details>
              <label className="field cs-sort"><span>Сортування</span><select value={filters.sort} onChange={event => change('sort', event.target.value)}>{SORT_OPTIONS.map(([value,label]) => <option key={value} value={value}>{label}</option>)}</select></label>
              <Button className="wide" type="submit" disabled={busy}>{busy ? 'Пошук кур’єрів…' : 'Знайти кур’єра'}</Button><Button className="wide cs-reset" kind="secondary" type="button" onClick={reset}>Скинути параметри</Button>
            </form>
            <section className="cs-results" aria-labelledby="cs-results-title" aria-busy={busy}>
              {result.status === 'idle' && <p className="cs-help" role="status">Пошук ще не виконувався. Оберіть параметри та натисніть «Знайти кур’єра».</p>}
              {busy && <p className="cs-loading" role="status">{result.loadingMore ? 'Завантаження наступної сторінки…' : 'Завантаження пропозицій…'}</p>}
              {result.status === 'error' && <div className="cs-state cs-error" role="alert"><h2 id="cs-results-title">Не вдалося виконати пошук</h2><p>{result.message}</p><ValidationFields errors={result.fieldErrors} /><Button kind="secondary" onClick={result.code === 'UNAUTHORIZED' ? onSignIn : search}>{result.code === 'UNAUTHORIZED' ? 'Увійти' : 'Спробувати ще раз'}</Button></div>}
              {result.status === 'empty' && <div className="cs-state" role="status"><h2 id="cs-results-title">Кур'єрів не знайдено</h2><p>{manual ? 'За поточними умовами немає відповідних пропозицій. Змініть параметри або скиньте фільтри.' : 'За поточними умовами немає відповідних пропозицій. Змініть дату або додатковий бюджет, скиньте фільтри чи оберіть інше замовлення.'}</p><Button kind="secondary" onClick={reset}>Скинути параметри</Button></div>}
              {result.status === 'success' && <><div className="cs-results-heading"><h2 id="cs-results-title">{demo ? `Знайдено пропозицій: ${result.total}` : `Завантажено пропозицій: ${result.items.length}`}</h2><small>{repository.label}{!demo && ` · сторінка ${result.page}`}</small></div>{result.items.map(offer => <ResultCard key={offer.id} offer={offer} now={now} />)}{result.moreError && <div className="cs-state cs-error" role="alert"><p>{result.message}</p><ValidationFields errors={result.fieldErrors} /><Button kind="secondary" onClick={result.code === 'UNAUTHORIZED' ? onSignIn : loadMore}>{result.code === 'UNAUTHORIZED' ? 'Увійти' : 'Повторити завантаження'}</Button></div>}{result.hasMore && !result.moreError && <Button kind="secondary" className="wide" disabled={busy} onClick={loadMore}>{result.loadingMore ? 'Завантаження…' : demo ? `Показати ще · ${result.total - result.items.length}` : 'Показати ще'}</Button>}</>}
            </section>
          </>}
    <div className="cs-bottom"><Button className="wide" kind="secondary" onClick={onBack}>Скасувати</Button>{canDemo && !demo && <button className="cs-demo-link" onClick={() => onDemo(true)}>Відкрити демопошук</button>}<Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div>
  </main>
}
