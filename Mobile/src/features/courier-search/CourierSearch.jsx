import { useEffect, useMemo, useState } from 'react'
import { formatNumber, formatRange, getEligibleContexts, initialFilters, initialManualFilters } from './searchModel.js'
import { SORT_OPTIONS, sortCouriers } from './searchSort.js'
import { createApiCourierSearchRepository } from './services/apiCourierSearchRepository.js'
import { apiClient } from '../../api/runtime.js'
import { readLocalOrderData } from './services/localOrderReader.js'
import { useCourierSearch } from './useCourierSearch.js'
import './courierSearch.css'

function Capacity({ capacity }) {
  const bound = value => value == null ? 'без ліміту' : formatNumber(value)
  return <span>{capacity.weight == null ? 'Вага без ліміту' : `до ${bound(capacity.weight)} кг`} · {['length', 'depth', 'height'].map(key => bound(capacity[key])).join(' × ')} см</span>
}

function formatCoords(coords) {
  return `(${coords.from.latitude}, ${coords.from.longitude}) → (${coords.to.latitude}, ${coords.to.longitude})`
}

function ResultCard({ offer, now }) {
  const date = offer.departureMs == null ? 'Час не вказано' : new Intl.DateTimeFormat('uk-UA', { dateStyle: 'medium', timeStyle: 'short' }).format(offer.departureMs)
  return <article className="cs-result-card">
    <div className="cs-result-top"><span className="cs-result-avatar" aria-hidden="true">{offer.name?.slice(0, 1) || 'К'}</span><div><h3>{offer.name || 'Кур’єр'}</h3><small>Пропозиція {offer.id}</small></div></div>
    <h3>{formatCoords(offer.coordinates)}</h3>
    <p className="cs-departure">{date}{offer.departureMs !== null && offer.departureMs < now && <span className="cs-past">Дата минула</span>}</p>
    <div className="cs-capacity"><small>Допустима вага та габарити</small><Capacity capacity={offer.capacity} /></div>
    <div className="cs-reward"><small>Очікувана винагорода без комісії</small><b>{formatRange(offer.reward)}</b></div>
  </article>
}

export default function CourierSearch({ account, onBack, onCreateOrder, onSignIn, ui }) {
  const { PageHeader, Footer, Button, Field } = ui
  const ownerId = account?.email || localStorage.getItem('passby_last_email') || 'default'
  const [data, setData] = useState(null)
  const [storageError, setStorageError] = useState('')
  const [reload, setReload] = useState(0)
  const [selectedId, setSelectedId] = useState('')
  const [mode, setMode] = useState('order')
  const [orderFilters, setOrderFilters] = useState(() => initialFilters())
  const [manualFilters, setManualFilters] = useState(initialManualFilters)
  const manual = mode === 'manual'
  const filters = manual ? manualFilters : orderFilters
  const [visibleCount, setVisibleCount] = useState(6)

  useEffect(() => {
    function read() {
      try { setData(readLocalOrderData(ownerId)); setStorageError('') }
      catch (reason) { setData(null); setStorageError(reason.message) }
    }
    read()
    const onStorage = event => { if (!event.key || event.key === `passby-orders:${ownerId}` || event.key === `passby-parcels:${ownerId}`) read() }
    window.addEventListener('storage', onStorage)
    return () => window.removeEventListener('storage', onStorage)
  }, [ownerId, reload])

  const { contexts, excluded } = useMemo(() => getEligibleContexts(data || { orders: [], parcels: [] }, ownerId), [data, ownerId])
  const context = contexts.find(item => item.id === selectedId) || contexts[0] || null
  useEffect(() => { setOrderFilters(initialFilters(context)) }, [context])
  const repository = useMemo(() => createApiCourierSearchRepository(apiClient), [ownerId])
  const { result, search, invalidate } = useCourierSearch(repository, manual ? null : context, filters, 'all', { mode, ownerId })
  const now = Date.now()
  const sorted = sortCouriers(result.items, filters.sort, now)
  useEffect(() => { setVisibleCount(6) }, [result.items, filters.sort])
  function change(key, value) { (manual ? setManualFilters : setOrderFilters)(current => ({ ...current, [key]: value })) }
  function reset() { if (manual) setManualFilters(initialManualFilters()); else setOrderFilters(initialFilters(context)); invalidate() }
  const busy = result.status === 'loading'

  return <main className="screen form-screen search-screen courier-search-screen">
    <PageHeader title="Пошук" back={onBack} backIcon="/figma-assets/search-icon.svg" />
    <div className="segmented cs-mode-switch" aria-label="Режим пошуку"><button className={!manual ? 'selected' : ''} aria-pressed={!manual} onClick={() => setMode('order')}>За замовленням</button><button className={manual ? 'selected' : ''} aria-pressed={manual} onClick={() => setMode('manual')}>Ручний пошук</button></div>
    <p className="cs-source-note">Пропозиції кур’єрів із сервера. Власні замовлення й посилки зберігаються на цьому пристрої.</p>
    {!manual && storageError ? <section className="cs-state cs-error" role="alert"><h2>Не вдалося завантажити замовлення</h2><p>{storageError}</p><Button onClick={() => setReload(value => value + 1)}>Спробувати ще раз</Button></section>
      : !manual && !data ? <p role="status">Завантаження замовлень…</p>
        : !manual && !context ? <section className="cs-state"><h2>Немає замовлень для пошуку</h2><p>Створіть замовлення замовника із вказаною посилкою та 4 координатами X / Y.</p>{!!excluded && <p>Недоступних або неповних замовлень: {excluded}.</p>}<Button onClick={onCreateOrder}>Створити замовлення</Button><button className="cs-demo-link" onClick={() => setMode('manual')}>Перейти до ручного пошуку</button></section>
          : <>
            {manual ? <section className="hint-card search-intro cs-intro"><b>Ручний пошук за 4 координатами X / Y</b><p>Задайте координати та допуск площі пошуку (±Δ). Незаповнені поля не обмежують пошук.</p></section> : <>
            <label className="field search-order-select cs-order-select"><span>Моє замовлення</span><select value={context.id} onChange={event => setSelectedId(event.target.value)}>{contexts.map(item => <option key={item.id} value={item.id}>{item.parcel.name} · {formatCoords(item.coordinates)}</option>)}</select></label>
            <section className="hint-card search-intro cs-intro"><b>Пошук за замовленням</b><p>Використаємо 4 координати X / Y і параметри посилки з вашого існуючого замовлення.</p></section>
            <section className="search-order-card cs-order-card">
              <span className="eyebrow">МОЄ ЗАМОВЛЕННЯ</span><h2>{formatCoords(context.coordinates)}</h2>
              <div className="cs-order-row"><small>Посилка</small><b>{context.parcel.name}</b></div>
              <div className="package-size"><small>Вага та габарити</small><b>{formatNumber(context.packageSize.weight)} кг · {['length', 'depth', 'height'].map(key => formatNumber(context.packageSize[key])).join(' × ')} см</b></div>
              <div className="cs-order-row"><small>Бюджет без комісії</small><b>{formatRange(context.budget)}</b></div>
            </section>
            </>}
            <form className="cs-search-form" onSubmit={event => { event.preventDefault(); search() }} noValidate>
              <details className="cs-filters" key={mode} open={true}><summary>Фільтри пошуку<span>Площа X / Y, час, посилка, бюджет</span></summary>
                <div className="cs-filter-content">
                  <fieldset><legend>Координати X / Y та площа пошуку</legend>
                    <div className="cs-size-grid">
                      <Field label="X1 (Звідки X)" readOnly={!manual} required={false} inputMode="decimal" value={manual ? filters.startLatitude : context.coordinates.from.latitude} onChange={manual ? event => change('startLatitude', event.target.value) : undefined} placeholder={manual ? 'Будь-яка' : undefined} />
                      <Field label="Y1 (Звідки Y)" readOnly={!manual} required={false} inputMode="decimal" value={manual ? filters.startLongitude : context.coordinates.from.longitude} onChange={manual ? event => change('startLongitude', event.target.value) : undefined} placeholder={manual ? 'Будь-яка' : undefined} />
                      <Field label="X2 (Куди X)" readOnly={!manual} required={false} inputMode="decimal" value={manual ? filters.endLatitude : context.coordinates.to.latitude} onChange={manual ? event => change('endLatitude', event.target.value) : undefined} placeholder={manual ? 'Будь-яка' : undefined} />
                      <Field label="Y2 (Куди Y)" readOnly={!manual} required={false} inputMode="decimal" value={manual ? filters.endLongitude : context.coordinates.to.longitude} onChange={manual ? event => change('endLongitude', event.target.value) : undefined} placeholder={manual ? 'Будь-яка' : undefined} />
                    </div>
                    <Field label="Допуск площі пошуку (±Δ по X та Y)" required={false} inputMode="decimal" value={filters.areaDelta} onChange={event => change('areaDelta', event.target.value)} placeholder="0.1" />
                    <div className="cs-size-grid">{[['weight','Вага, кг'],['length','Довжина, см'],['depth','Глибина, см'],['height','Висота, см']].map(([key,label]) => <Field key={key} label={label} readOnly={!manual} required={false} inputMode="decimal" value={manual ? filters[key] : formatNumber(context.packageSize[key])} onChange={manual ? event => change(key, event.target.value) : undefined} placeholder={manual ? 'Не вказано' : undefined} />)}</div>
                  </fieldset>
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
              {busy && <p className="cs-loading" role="status">Завантаження пропозицій…{result.progress && ` Отримано: ${result.progress.loaded}; сторінок: ${result.progress.pages}.`}</p>}
              {result.status === 'error' && <div className="cs-state cs-error" role="alert"><h2 id="cs-results-title">Не вдалося виконати пошук</h2><p>{result.message}</p><Button kind="secondary" onClick={result.code === 'UNAUTHORIZED' ? onSignIn : search}>{result.code === 'UNAUTHORIZED' ? 'Увійти' : 'Спробувати ще раз'}</Button></div>}
              {result.status === 'empty' && <div className="cs-state" role="status"><h2 id="cs-results-title">Кур'єрів не знайдено</h2><p>За поточними умовами немає відповідних пропозицій у площі ±{filters.areaDelta || 0}. Збільшіть допуск площі Δ або скиньте фільтри.</p><Button kind="secondary" onClick={reset}>Скинути параметри</Button></div>}
              {result.status === 'success' && <><div className="cs-results-heading"><h2 id="cs-results-title">Знайдено пропозицій: {sorted.length}</h2><small>{repository.label}</small></div>{sorted.slice(0, visibleCount).map(offer => <ResultCard key={offer.id} offer={offer} now={now} />)}{visibleCount < sorted.length && <Button kind="secondary" className="wide" onClick={() => setVisibleCount(value => value + 6)}>Показати ще · {sorted.length - visibleCount}</Button>}</>}
            </section>
          </>}
    <div className="cs-bottom"><Button className="wide" kind="secondary" onClick={onBack}>Скасувати</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div>
  </main>
}