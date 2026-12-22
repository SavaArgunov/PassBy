import { useState } from 'react'
import { statisticsApi } from './profileApi.js'
import { useResource, LoadState, Metric } from './PublicProfile.jsx'
import { formatNumber, formatPercent, hasCount } from './profileModel.js'
import { parseStatistics, noActivity, parseGeography, fitViewport, markerPosition,
  panViewport, visibleTiles, MAP_WIDTH, MAP_HEIGHT, TILE } from './statisticsModel.js'
import './profile.css'

function BarChart({ data }) {
  const max = Math.max(1, ...data.map(item => item.value))
  return <div className="pbp-chart">{data.map(item => <div key={item.label}>
    <div className="pbp-chart-label"><span>{item.label}</span><b>{formatNumber(item.value)}</b></div>
    <div className="pbp-bar-track"><span style={{ width: `${100 * item.value / max}%` }} /></div>
  </div>)}</div>
}

function StatisticsCards({ data }) {
  const { dealsAndDeliveries: deals, roles, uniqueUsers, interactions } = data
  return <>
    {noActivity(data) && <section className="pbp-card"><h2>Поки немає активності</h2><p className="pbp-muted">Статистика оновиться після перших взаємодій та угод.</p></section>}
    <section className="pbp-card">
      <h2>Угоди та доставки</h2>
      <div className="pbp-metrics">
        <Metric value={formatNumber(deals.fulfilledDealCount)} label="Виконано угод" />
        <Metric value={formatPercent(deals.dealSuccessRatePercent)} label="Успішність угод" />
        <Metric value={formatNumber(deals.agreedDealCount)} label="Погоджено угод" />
        <Metric value={formatNumber(deals.failedDealCount)} label="Невиконані угоди" />
        <Metric value={formatNumber(deals.handoverConfirmedCount)} label="Передавання кур’єру" />
        <Metric value={formatNumber(deals.deliveryConfirmedCount)} label="Вручення посилок" />
      </div>
      {deals.dealSuccessRatePercent == null && <p className="pbp-muted">Успішність ще не визначено: немає завершених угод зі статусом «Виконано» або «Невиконано».</p>}
    </section>
    <section className="pbp-card">
      <h2>Активність за ролями</h2>
      <BarChart data={[
        { label: 'Кур’єр', value: roles.delivererInteractionCount },
        { label: 'Відправник', value: roles.deliveryRequesterInteractionCount },
      ]} />
      <p className="pbp-muted">Кількість взаємодій у кожній ролі.</p>
    </section>
    <section className="pbp-card">
      <h2>Взаємодії</h2>
      <div className="pbp-metrics">
        <Metric value={formatNumber(interactions.totalInteractionCount)} label="Усього" />
        <Metric value={formatNumber(interactions.mutualInteractionCount)} label="Взаємні" />
        <Metric value={formatNumber(interactions.unilateralInteractionCount)} label="Односторонні" />
        <Metric value={formatNumber(interactions.rejectedInteractionCount)} label="Відхилені" />
      </div>
      <div className="pbp-metrics">
        <Metric value={formatNumber(uniqueUsers.uniqueCounterpartyCount)} label="Унікальні контрагенти" />
        <Metric value={formatNumber(uniqueUsers.uniqueMutualCounterpartyCount)} label="Взаємні контрагенти" />
      </div>
    </section>
  </>
}

function ActivityMap({ points }) {
  const [viewport, setViewport] = useState(() => fitViewport(points))
  const [selected, setSelected] = useState(points[0])
  const [basemap, setBasemap] = useState(false)
  const [tilesFailed, setTilesFailed] = useState(false)
  const updateZoom = change => setViewport(old => ({ ...old, zoom: Math.min(16, Math.max(1, old.zoom + change)) }))
  const pan = (dx, dy) => setViewport(old => panViewport(old, dx, dy))
  const focusPoint = point => {
    setSelected(point)
    setViewport(old => ({ ...fitViewport([point]), zoom: Math.max(old.zoom, 9) }))
  }
  return <>
    <div className="pbp-map" role="group" aria-label="Інтерактивна карта географічної активності">
      {basemap && visibleTiles(viewport).map(tile => <img key={`${tile.z}/${tile.x}/${tile.y}`}
        src={`https://tile.openstreetmap.org/${tile.z}/${tile.x}/${tile.y}.png`}
        alt="" draggable={false} referrerPolicy="strict-origin-when-cross-origin"
        className="pbp-map-tile" onError={() => setTilesFailed(true)}
        style={{ left: `${tile.left / MAP_WIDTH * 100}%`, top: `${tile.top / MAP_HEIGHT * 100}%`, width: `${TILE / MAP_WIDTH * 100}%`, height: `${TILE / MAP_HEIGHT * 100}%` }} />)}
      {points.map(point => {
        const { x, y } = markerPosition(point, viewport)
        if (x < 10 || x > MAP_WIDTH - 10 || y < 10 || y > MAP_HEIGHT - 10) return null
        return <button key={point.key} type="button" className={`pbp-map-point ${selected?.key === point.key ? 'pbp-point-selected' : ''}`}
          style={{ left: `${x / MAP_WIDTH * 100}%`, top: `${y / MAP_HEIGHT * 100}%` }}
          aria-label={`Точка активності: ${point.latitude}, ${point.longitude}; ${formatNumber(point.activityPointCount)} подій`}
          aria-pressed={selected?.key === point.key} onClick={() => setSelected(point)}>
          {hasCount(point.activityPointCount) ? point.activityPointCount : '•'}
        </button>
      })}
      <div className="pbp-map-controls">
        <button onClick={() => updateZoom(1)} disabled={viewport.zoom >= 16} aria-label="Збільшити масштаб">+</button>
        <button onClick={() => updateZoom(-1)} disabled={viewport.zoom <= 1} aria-label="Зменшити масштаб">−</button>
      </div>
      {basemap ? <a className="pbp-attribution" href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">© OpenStreetMap contributors</a> : <span className="pbp-attribution">Географічна сітка · без підкладки</span>}
    </div>
    <div className="pbp-map-nav">
      <button onClick={() => pan(-90, 0)} aria-label="На захід">←</button>
      <button onClick={() => pan(0, -90)} aria-label="На північ">↑</button>
      <button onClick={() => pan(0, 90)} aria-label="На південь">↓</button>
      <button onClick={() => pan(90, 0)} aria-label="На схід">→</button>
      <button onClick={() => setViewport(fitViewport(points))}>Усі точки</button>
    </div>
    <label className="pbp-map-option"><input type="checkbox" checked={basemap} onChange={event => { setBasemap(event.target.checked); setTilesFailed(false) }} />
      <span>Підкладка OpenStreetMap<small>Потребує інтернету; сервер карт отримує запити до видимої ділянки.</small></span></label>
    {basemap && tilesFailed && <p className="pbp-muted" role="status">Підкладка частково або повністю недоступна. Точки активності залишаються на сітці.</p>}
    {selected && <div className="pbp-point-details">
      <h3>Точка активності</h3>
      <p>{selected.latitude.toFixed(2)}°, {selected.longitude.toFixed(2)}°</p>
      <div className="pbp-metrics">
        <Metric value={formatNumber(selected.activityPointCount)} label="Підтверджені події" />
        <Metric value={formatNumber(selected.distinctDealCount)} label="Різні угоди в цій точці" />
      </div>
      <small>Ранг активності: {formatNumber(selected.activityRank)}</small>
    </div>}
    <label className="pbp-point-selector">Перейти до точки
      <select value={selected?.key ?? ''} onChange={event => { const p = points.find(item => String(item.key) === event.target.value); if (p) focusPoint(p) }}>
        {points.map(point => <option key={point.key} value={point.key}>{point.latitude.toFixed(2)}°, {point.longitude.toFixed(2)}°</option>)}
      </select>
    </label>
    <p className="pbp-muted">Точки — округлені координати підтверджених передавань і вручень. Це не GPS-трек.</p>
  </>
}

export default function Statistics({ ui, onBack }) {
  const { PageHeader, Footer } = ui
  const stats = useResource(async () => parseStatistics(await statisticsApi.mine()), 'statistics')
  const geo = useResource(async () => parseGeography(await statisticsApi.geography()), 'geography')
  return <main className="screen pbp-screen">
    <PageHeader title="Статистика" back={onBack} />
    {stats.loading || stats.error ? <LoadState resource={stats} /> : <StatisticsCards data={stats.data} />}
    <section className="pbp-card">
      <h2>Географія активності</h2>
      {geo.loading || geo.error ? <LoadState resource={geo} nested /> : <>
        {geo.data.points.length === 0
          ? <p className="pbp-muted">{geo.data.omitted > 0 ? 'Координати отриманих точок недоступні.' : 'Географічних даних ще немає.'}</p>
          : <><p className="pbp-muted">Точок активності: {formatNumber(geo.data.points.length)}</p><ActivityMap points={geo.data.points} /></>}
        {geo.data.omitted > 0 && <p className="pbp-muted">Точки без коректних координат: {formatNumber(geo.data.omitted)}</p>}
      </>}
    </section>
    <Footer />
  </main>
}
