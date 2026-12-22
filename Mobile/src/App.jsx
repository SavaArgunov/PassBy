import './figma.css'
import { useEffect, useRef, useState } from 'react'
import Orders from './Orders.jsx'
import CourierSearch from './features/courier-search/CourierSearch.jsx'
import { apiClient } from './api/runtime.js'
import PaymentFreezeModal from './components/PaymentFreezeModal.jsx'

const API_BASE_URL = import.meta.env.DEV ? '' : (import.meta.env.VITE_API_URL || '').replace(/\/$/, '')
const ACCESS_TOKEN_KEY = 'passby_access_token'
const LAST_EMAIL_KEY = 'passby_last_email'

async function apiRequest(path, { method = 'GET', body, token, extraHeaders = {} } = {}) {
  const headers = { Accept: 'application/json', ...extraHeaders }
  if (body !== undefined) headers['Content-Type'] = 'application/json'
  if (token) headers.Authorization = `Bearer ${token}`
  const response = await fetch(`${API_BASE_URL}${path}`, {
    method,
    headers,
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  })
  const payload = response.status === 204 ? null : await response.json().catch(() => null)
  return { response, payload }
}

function apiRoleToUiRole(role) {
  if (role === 'DeliveryRequester' || role === 'sender') return 'sender'
  if (role === 'Deliverer' || role === 'courier') return 'courier'
  return null
}

const progressEmpty = { documentValidated: false, identityVerified: false, paymentAdded: false, role: null, roles: [] }
function saved(key, fallback) {
  try { return JSON.parse(localStorage.getItem(key)) ?? fallback } catch { return fallback }
}

function normalizeProgress(value) {
  const next = { ...progressEmpty, ...value }
  next.roles = Array.isArray(next.roles) ? [...new Set(next.roles)] : next.role ? [next.role] : []
  if (!next.identityVerified) next.paymentAdded = false
  if (next.role && !next.roles.includes(next.role)) next.roles.push(next.role)
  return next
}

function Brand() {
  return <div className="brand"><img className="brand-mark" src="/passby-icon.png" alt="" /><b>PassBy</b></div>
}

function PageHeader({ title, back, right, backLabel = 'Назад', backIcon = '/figma-assets/login-icon.svg' }) {
  return <header className={`topbar ${title ? 'topbar-with-title' : ''}`}>
    <div className="brand-row"><Brand />{!title && right}</div>
    {title && <div className="topbar-title"><button className="plain-button back-button" onClick={back}><img src={backIcon} alt="" /><span>{backLabel}</span></button><b>{title}</b></div>}
  </header>
}

function Footer({ text = 'PassBy · Доставка починається тут' }) {
  return <footer className="footer">{text}<span className="gesture" /></footer>
}

function Button({ children, kind = 'primary', className = '', ...props }) {
  return <button className={`button ${kind} ${className}`.trim()} {...props}>{children}</button>
}

function Field({ label, ...props }) {
  return <label className="field"><span>{label}</span><input required {...props} /></label>
}

function Intro({ onRegister, onLogin }) {
  return <main className="screen intro-screen">
    <PageHeader right={<Button kind="outline compact" onClick={onLogin}>Увійти</Button>} />
    <section className="intro-hero">
      <span className="eyebrow">ПОПУТНА ДОСТАВКА ПОСИЛОК</span>
      <h1>Посилка їде туди.<br /><em>Кур’єр — дорогою.</em></h1>
      <p>PassBy поєднує людей, які хочуть надіслати посилку, з тими, хто вже прямує у потрібному напрямку та може доставити її дорогою.</p>
    </section>
    <Button className="wide" onClick={onRegister}>Створити акаунт <span>→</span></Button>
    <Button kind="secondary wide" onClick={onLogin}>У мене вже є акаунт</Button>
    <div className="benefits"><span>✓ Зручно для відправника</span><span>✓ Винагорода для кур’єра</span></div>
    <RouteArt />
    <section className="how-section"><span className="eyebrow">ЯК ЦЕ ПРАЦЮЄ</span><h2>З’єднуємо тих, кому по дорозі</h2>
      {[['01','Відправник','Вказує, звідки та куди потрібно доставити посилку.'],['02','PassBy','Поєднує відправника з людиною на відповідному маршруті.'],['03','Кур’єр','Бере посилку з собою та отримує винагороду.']].map(([n, title, body]) => <article className="how-card" key={n}><span>{n}</span><div><b>{title}</b><p>{body}</p></div></article>)}
    </section>
    <Footer />
  </main>
}

function RouteArt() {
  return <div className="route-art" aria-label="Посилка рухається до кур’єра">
    <div className="route-dash" /><div className="route-stop package"><img src="/figma-assets/intro-icon.svg" alt="" /></div><div className="route-stop bike"><span className="bike-icon"><img className="wheel" src="/figma-assets/intro-imgWheels.svg" alt="" /><img className="bike-frame" src="/figma-assets/intro-imgFrame.svg" alt="" /><img className="bike-fork" src="/figma-assets/intro-imgHandlebarAndFork.svg" alt="" /><img className="bike-seat" src="/figma-assets/intro-imgSeat.svg" alt="" /></span></div>
    <div className="route-caption"><b>Одна дорога — дві користі</b><small>Посилка знаходить попутний маршрут</small></div>
  </div>
}

function Auth({ mode, setMode, onBack, onRegister, onLogin, initialEmail = '', registrationNotice = false }) {
  const [email, setEmail] = useState('')
  const [phone, setPhone] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const registering = mode === 'register'
  async function submit(e) {
    e.preventDefault()
    setError('')
    const normalizedEmail = email.trim().toLowerCase()
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalizedEmail)) return setError('Введіть коректну адресу електронної пошти.')
    if (password.length < (registering ? 12 : 8)) return setError(registering ? 'Для реєстрації пароль має містити щонайменше 12 символів.' : 'Пароль має містити щонайменше 8 символів.')
    if (registering && !phone.trim()) return setError('Введіть номер телефону.')
    try {
      if (registering) {
        await onRegister({ email: normalizedEmail, phone: phone.trim(), password }, setError)
      } else {
        await onLogin(normalizedEmail, password, setError)
      }
    } catch {
      setError('Не вдалося виконати дію. Спробуйте ще раз.')
    }
  }
  useEffect(() => { if (initialEmail) setEmail(initialEmail) }, [initialEmail])
  return <main className="screen auth-screen"><PageHeader title={registering ? 'Реєстрація' : 'Вхід'} back={onBack} backLabel="На головну" backIcon={registering ? '/figma-assets/register-icon.svg' : '/figma-assets/login-icon.svg'} />
    <section className="auth-hero"><span className="eyebrow">{registering ? 'НОВИЙ АКАУНТ' : 'ВХІД ДО PASSBY'}</span><h1>{registering ? 'Створити акаунт' : 'З поверненням!'}</h1><p>{registering ? 'Зареєструйтеся, щоб надіслати посилку або доставити її дорогою.' : 'Увійдіть за електронною поштою та паролем.'}</p></section>
    {!registering && registrationNotice && <p className="success-note" role="status">Акаунт створено на сервері. Увійдіть, щоб продовжити.</p>}
    <form id="auth-form" className="form-card" onSubmit={submit} noValidate>
      <div className="segmented"><button type="button" className={!registering ? 'selected' : ''} onClick={() => { setMode('login'); setError('') }}>Вхід</button><button type="button" className={registering ? 'selected' : ''} onClick={() => { setMode('register'); setError('') }}>Реєстрація</button></div>
      <Field label="Електронна пошта" type="email" autoComplete="email" value={email} onChange={e => setEmail(e.target.value)} placeholder="name@example.com" />
      <Field label="Пароль" type="password" autoComplete={registering ? 'new-password' : 'current-password'} value={password} onChange={e => setPassword(e.target.value)} placeholder={registering ? 'Щонайменше 12 символів' : 'Щонайменше 8 символів'} />
      {registering && <Field label="Номер телефону" type="tel" autoComplete="tel" value={phone} onChange={e => setPhone(e.target.value)} placeholder="+380 67 123 45 67" />}
      {error && <p className="error" role="alert">{error}</p>}
    </form>
    <p className="switch-copy">{registering ? 'Вже маєте акаунт?' : 'Ще не маєте акаунта?'} <button type="button" onClick={() => { setMode(registering ? 'login' : 'register'); setError('') }}>{registering ? 'Увійти' : 'Зареєструватися'}</button></p>
    <div className="auth-bottom"><Button className="wide" type="submit" form="auth-form">{registering ? 'Зареєструватися' : 'Увійти'} →</Button><Footer /></div>
  </main>
}

function Confirmation({ phone, onConfirm, onBack }) {
  const [code, setCode] = useState('842')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const inputRefs = useRef([])
  function changeDigit(index, value) {
    const digit = value.replace(/\D/g, '').slice(-1)
    setCode(current => { const next = current.padEnd(4, ' ').split(''); next[index] = digit || ' '; return next.join('').trimEnd() })
    setError('')
    if (digit && index < 3) inputRefs.current[index + 1]?.focus()
  }
  return <main className="screen auth-screen confirmation-screen"><PageHeader title="Підтвердження" back={onBack} backIcon="/figma-assets/confirmation-icon.svg" />
    <section className="auth-hero"><h1>Підтвердження номера</h1><p>Демо-код для {phone}: 8420. SMS-підтвердження на сервері немає.</p></section>
    <form id="confirmation-form" className="form-card otp-form" onSubmit={async e => { e.preventDefault(); if (code !== '8420') { setError('Демо-код: 8420.'); return } setBusy(true); setError(''); try { await onConfirm(setError) } finally { setBusy(false) } }}>
      <div className="otp">{[0, 1, 2, 3].map(index => <input key={index} ref={node => { inputRefs.current[index] = node }} aria-label={`Цифра ${index + 1}`} inputMode="numeric" maxLength={1} value={(code[index] || '').trim()} onChange={e => changeDigit(index, e.target.value)} onKeyDown={e => { if (e.key === 'Backspace' && !code[index] && index > 0) inputRefs.current[index - 1]?.focus() }} />)}</div><p className="muted center">Надіслати код повторно через 00:59</p>{error && <p className="error" role="alert">{error}</p>}
    </form><div className="auth-bottom"><Button className="wide" disabled={busy} type="submit" form="confirmation-form">{busy ? 'Створюємо акаунт…' : 'Підтвердити'}</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div>
  </main>
}

function nextSetupAction(progress) {
  if (!progress.identityVerified) return 'verification'
  if (!progress.paymentAdded) return 'setup-payment'
  if (!progress.role) return 'role'
  return null
}

function isSetupComplete(progress) {
  return Boolean(progress.identityVerified && progress.paymentAdded && progress.role)
}

function Progress({ progress, open, activeAction }) {
  const steps = [
    ['Верифікація', progress.identityVerified ? 'Документ перевірено' : progress.documentValidated ? 'Підтвердьте особу' : 'Документ не перевірено', 'verification'],
    ['Спосіб оплати', progress.paymentAdded ? 'Картку додано' : 'Ще не додано', 'setup-payment'],
    ['Вибір ролі', progress.role ? `Активна роль: ${roleName(progress.role)}` : 'Роль не обрана', 'role'],
  ]
  const count = [progress.identityVerified, progress.paymentAdded, !!progress.role].filter(Boolean).length
  return <section className="progress-card"><div className="progress-heading"><div><span className="eyebrow">НАЛАШТУВАННЯ ПРОФІЛЮ</span><h2>Підготовка акаунта</h2></div><b>{count}/3</b></div>
    <div className="setup-progress" role="progressbar" aria-label="Підготовка акаунта" aria-valuemin="0" aria-valuemax="3" aria-valuenow={count}><span style={{ width: `${count / 3 * 100}%` }} /></div>
    {steps.map(([title, detail, action], i) => {
      const done = i === 0 ? progress.identityVerified : i === 1 ? progress.paymentAdded : !!progress.role
      const available = action === activeAction
      return <button className="progress-row" key={title} disabled={!available} onClick={() => open(action)}>
        <span className={`step-number ${done ? 'done' : ''}`}>{done ? <img src={`/figma-assets/home-active-imgCheck${i || ''}.svg`} alt="" /> : i + 1}</span>
        <span><b>{title}</b><small>{detail}</small>{i === 0 && <em>Документ і підтвердження особи</em>}{i === 1 && !progress.identityVerified && <em>Доступно після верифікації</em>}{i === 2 && <em>{progress.paymentAdded ? 'Визначає доступні можливості' : 'Доступно після додавання картки'}</em>}</span>
        {available && <img className="chevron-icon" src={`/figma-assets/home-setup-imgChevron${i || ''}.svg`} alt="" />}
      </button>
    })}
  </section>
}

function roleName(role) { return role === 'courier' ? 'Кур’єр' : role === 'sender' ? 'Замовник' : '' }

function Home({ account, progress, open, onProfile, onOrder, toast, searchResults, onSearch, onClearSearch, isRegistered }) {
  const [visibleCount, setVisibleCount] = useState(3)
  const [serverOrders, setServerOrders] = useState([])
  const [serverOrdersLoading, setServerOrdersLoading] = useState(false)
  const [serverOrdersError, setServerOrdersError] = useState('')
  const setupComplete = isSetupComplete(progress)
  const activeAction = nextSetupAction(progress)
  const registeredHome = setupComplete
  const senderApiHome = registeredHome && progress.role === 'sender' && !searchResults
  const firstName = account.fullName?.trim().split(/\s+/)[0] || 'Ярослав'
  const listedOrders = searchResults?.items || (senderApiHome ? serverOrders : [])
  const listKey = searchResults?.key || 'api'
  useEffect(() => { setVisibleCount(searchResults ? 10 : 3) }, [listKey])
  useEffect(() => {
    if (!senderApiHome) return
    let active = true
    setServerOrdersLoading(true)
    setServerOrdersError('')
    apiClient.request('/api/deliverer/orders/search?page=1&pageSize=20')
      .then(result => {
        if (!active) return
        const items = Array.isArray(result?.items) ? result.items : []
        setServerOrders(items.map(item => {
          const startLat = item.startLatitude ?? item.StartLatitude
          const startLon = item.startLongitude ?? item.StartLongitude
          const endLat = item.endLatitude ?? item.EndLatitude
          const endLon = item.endLongitude ?? item.EndLongitude
          const coordinates = value => Number.isFinite(Number(value)) ? Number(value).toFixed(4) : '—'
          const departure = item.departureTimeAtUtc || item.DepartureTimeAtUtc
          const time = departure ? new Intl.DateTimeFormat('uk-UA', { dateStyle: 'short', timeStyle: 'short' }).format(new Date(departure)) : 'Час не вказано'
          const min = item.minRewardReceived ?? item.MinRewardReceived
          const max = item.maxRewardReceived ?? item.MaxRewardReceived
          const reward = min != null && max != null ? `${min}–${max} ₴` : min != null ? `від ${min} ₴` : max != null ? `до ${max} ₴` : 'Без винагороди'
          const limits = [item.availableMaxWeight ?? item.AvailableMaxWeight, item.availableMaxLength ?? item.AvailableMaxLength, item.availableMaxDepth ?? item.AvailableMaxDepth, item.availableMaxHeight ?? item.AvailableMaxHeight]
          return {
            id: String(item.delivererIntentId ?? item.DelivererIntentId),
            apiOffer: true,
            route: `${coordinates(startLat)}, ${coordinates(startLon)} → ${coordinates(endLat)}, ${coordinates(endLon)}`,
            item: `Поїздка · ${time}`,
            size: `Ліміт ${limits[0] ?? '—'} кг · ${limits.slice(1).map(value => value ?? '—').join('×')} см`,
            priceLabel: reward,
          }
        }))
      })
      .catch(error => { if (active) setServerOrdersError(error?.message || 'Не вдалося завантажити поїздки кур’єрів.') })
      .finally(() => { if (active) setServerOrdersLoading(false) })
    return () => { active = false }
  }, [account?.email, senderApiHome])
  return <main className="screen home-screen" data-screen={isRegistered ? 'registered-home' : 'home'}><PageHeader right={setupComplete ? <div className="active-role"><span className={`active-role-badge ${progress.role}`}>{progress.role === 'courier' ? 'Кур’єр' : 'Відправник'}</span><button className="avatar" aria-label="Профіль" onClick={onProfile}>Я</button></div> : <button className="locked-profile" aria-label="Профіль недоступний до завершення підготовки акаунта" onClick={() => toast('Завершіть верифікацію, додайте картку та оберіть роль, щоб відкрити профіль.')}><img src="/figma-assets/home-setup-icon.svg" alt="" /></button>} />
    {!setupComplete && <Progress progress={progress} open={open} activeAction={activeAction} />}
    {registeredHome ? <section className="welcome-card home-ready-card"><span className="eyebrow">ПЛАТФОРМА СПІЛЬНОЇ ДОСТАВКИ</span><h1>Вітаємо, {firstName}!</h1><p>Переглядайте посилки, які можна доставити дорогою.</p><img className="welcome-art" src="/figma-assets/home-ready-icon.svg" alt="" /></section> : <section className="welcome-card role-welcome"><span className="eyebrow">ПЛАТФОРМА СПІЛЬНОЇ ДОСТАВКИ</span><h1>{progress.role ? `Вітаємо, ${firstName}!` : 'Оберіть свою роль'}</h1><p>{progress.role ? 'Надсилайте посилки або доставляйте їх дорогою.' : 'Надсилайте посилки або доставляйте їх дорогою. Оберіть, як користуватися PassBy.'}</p><img className="welcome-art people-art" src="/role-exchange.png" alt="Замовник і кур’єр обмінюються посилкою" /></section>}
    {!progress.role && <section className="hint-card"><b>Почніть із вибору ролі</b><p>Відправник — надсилайте посилки.<br />Кур’єр — доставляйте їх дорогою.<br />Оберіть роль, щоб почати.</p><Button disabled={activeAction !== 'role'} onClick={() => open('role')}>Обрати роль</Button></section>}
    <section className="popular-section"><div className="section-heading"><div><h2>{senderApiHome ? 'Поїздки кур’єрів' : 'Замовлення інших'}</h2>{searchResults && <p>Результати пошуку · {searchResults.route}</p>}</div><div className="section-heading-actions">{searchResults && <button className="clear-search-button" onClick={onClearSearch}>Скинути</button>}<button className="search-icon-button" aria-label="Пошук замовлень" onClick={() => onSearch()}><img src="/figma-assets/home-ready-imgSearch.svg" alt="" /></button></div></div>
      {senderApiHome && serverOrdersLoading && <p className="muted" role="status">Завантажуємо поїздки кур’єрів…</p>}
      {senderApiHome && serverOrdersError && <p className="error" role="alert">{serverOrdersError}</p>}
      {!serverOrdersLoading && !serverOrdersError && !listedOrders.length && <p className="muted">Поки немає доступних поїздок кур’єрів.</p>}
      {listedOrders.slice(0, visibleCount).map((order, i) => <article className="order-card" key={order.id} onClick={() => onOrder(order)}><span className="location-icon"><img src={`/figma-assets/home-ready-imgPin${i % 3 || ''}.svg`} alt="" /></span><div><b>{order.route}</b><small>{order.item} · {order.size}</small><button className="pill-button" onClick={e => { e.stopPropagation(); onOrder(order) }}>{registeredHome ? 'Доставити' : 'Переглянути деталі'}</button></div><strong>{order.priceLabel || `${order.price} ₴`}</strong></article>)}
      {visibleCount < listedOrders.length && <button className="show-more-button" onClick={() => setVisibleCount(count => Math.min(count + 10, listedOrders.length))}>Показати ще <span>+10</span></button>}
    </section>
    {registeredHome && progress.role === 'courier' ? <div className="home-actions courier-home-actions"><Button className="wide" onClick={() => open('my-orders')}>+ Замовлення</Button></div> : registeredHome ? <div className="home-actions"><Button kind="outline" onClick={() => open('my-parcels')}><img className="home-action-icon" src="/figma-assets/home-ready-img1.svg" alt="" />+ Посилка</Button><Button onClick={() => open('my-orders')}>+ Замовлення</Button></div> : <Button className="wide" onClick={() => progress.role ? toast('Створення відправлення доступне після підключення сервера.') : toast('Для виконання дії підтвердіть роль.')}>＋ Створити відправлення</Button>}
    <Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" />
  </main>
}

function Verification({ account, progress, onBack, onUpdate }) {
  const [number, setNumber] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const doc = progress.verificationDocument?.idCard || progress.verificationDocument?.IdCard
  const reference = progress.verificationDocumentReference || ''
  async function submitDocument(e) {
    e.preventDefault()
    const normalized = number.trim().toUpperCase()
    if (!/^TEST-ID-[1-9]\d{2,8}$/.test(normalized)) { setError('Для MockBank введіть номер у форматі TEST-ID-123.'); return }
    const token = localStorage.getItem(ACCESS_TOKEN_KEY)
    if (!token) { setError('Увійдіть до акаунта, щоб перевірити документ.'); return }
    setBusy(true); setError('')
    try {
      const validated = await apiRequest('/api/verification/documents/validate', { method: 'POST', token, body: { providerCode: 'MockBank', documentReference: normalized } })
      if (!validated.response.ok) { setError(validated.payload?.message || `Не вдалося перевірити документ (${validated.response.status}).`); return }
      const documentId = validated.payload?.documentId || validated.payload?.DocumentId
      const details = await apiRequest(`/api/verification/documents/${documentId}`, { token })
      if (!details.response.ok) { setError(details.payload?.message || 'Документ збережено, але не вдалося завантажити його дані.'); return }
      setNumber(normalized)
      onUpdate({ documentValidated: true, verificationDocumentId: documentId, verificationDocumentReference: normalized, verificationDocument: details.payload })
    } catch { setError('Не вдалося з’єднатися із сервером перевірки.') }
    finally { setBusy(false) }
  }
  async function confirmIdentity() {
    const token = localStorage.getItem(ACCESS_TOKEN_KEY)
    if (!token || !progress.verificationDocumentId || !reference.startsWith('TEST-ID-')) { setError('Спочатку перевірте документ.'); return }
    setBusy(true); setError('')
    try {
      const result = await apiRequest('/api/verification/attempts', {
        method: 'POST', token,
        extraHeaders: { 'Idempotency-Key': crypto.randomUUID() },
        body: { documentId: progress.verificationDocumentId, proof: `DEMO-PROOF-${reference.slice('TEST-ID-'.length)}` },
      })
      if (!result.response.ok) { setError(result.payload?.message || `Не вдалося підтвердити особу (${result.response.status}).`); return }
      const attempt = result.payload
      const code = attempt?.verificationCode || attempt?.VerificationCode
      if (code !== 'Succeeded') { setError(code === 'DocumentExpired' ? 'Термін дії документа завершився.' : 'Дані підтвердження не збігаються.'); return }
      const fullName = [doc?.givenName || doc?.GivenName, doc?.familyName || doc?.FamilyName].filter(Boolean).join(' ')
      onUpdate({ identityVerified: true, verifiedFullName: fullName || account.fullName })
    } catch { setError('Не вдалося з’єднатися із сервером перевірки.') }
    finally { setBusy(false) }
  }
  return <main className="screen form-screen"><PageHeader title="Верифікація" back={onBack} backIcon={progress.documentValidated ? '/figma-assets/verification-end-icon.svg' : '/figma-assets/verification-start-icon.svg'} />
    <section className="auth-hero"><span className="eyebrow">КРОК 1 · ВЕРИФІКАЦІЯ</span><h1>{progress.identityVerified ? 'Особу підтверджено' : progress.documentValidated ? 'Це ваші дані?' : 'Перевірка документа'}</h1><p>{progress.documentValidated ? 'Перевірте дані документа й підтвердіть особу.' : 'Демо-перевірка через MockBank. Введіть номер документа, який перевірить сервер PassBy.'}</p></section>
    {progress.documentValidated ? <section className="form-card verification-result"><div className="success-note">Документ перевірено сервером</div><small>Власник документа</small><b>{[doc?.givenName || doc?.GivenName, doc?.familyName || doc?.FamilyName].filter(Boolean).join(' ') || 'Дані завантажено'}</b><small>Тип документа</small><b>{progress.verificationDocument?.documentType || progress.verificationDocument?.DocumentType || 'IDCard'}</b></section> : <form id="verification-form" className="form-card" onSubmit={submitDocument} noValidate><Field label="Номер документа" value={number} onChange={e => { setNumber(e.target.value); setError('') }} placeholder="TEST-ID-123" autoComplete="off" autoCapitalize="characters" />{error && <p className="error" role="alert">{error}</p>}</form>}
    {error && progress.documentValidated && <p className="error" role="alert">{error}</p>}
    {progress.documentValidated && !progress.identityVerified ? <div className="auth-bottom"><Button className="wide" disabled={busy} onClick={confirmIdentity}>{busy ? 'Перевіряємо…' : 'Так, це я'}</Button><Button kind="secondary wide" disabled={busy} onClick={() => { setNumber(''); setError(''); onUpdate({ documentValidated: false, verificationDocumentId: null, verificationDocumentReference: '', verificationDocument: null }) }}>Ні, перевірити інший</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div> : !progress.documentValidated ? <div className="auth-bottom"><Button className="wide" disabled={busy} type="submit" form="verification-form">{busy ? 'Перевіряємо документ…' : 'Перевірити документ'}</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div> : <Footer />}
  </main>
}

function SetupPayment({ onBack, onSave }) {
  const [card, setCard] = useState('4242424242424242')
  return <main className="screen form-screen"><PageHeader title="Спосіб оплати" back={onBack} backIcon="/figma-assets/payment-icon.svg" /><section className="auth-hero"><h1>Платіжна картка</h1><p>Додайте картку для оплати доставок у PassBy.</p></section><form id="payment-form" className="form-card payment-form" onSubmit={e => { e.preventDefault(); onSave() }}><Field label="Номер картки" inputMode="numeric" value={card.replace(/(\d{4})(?=\d)/g, '$1 ')} onChange={e => setCard(e.target.value.replace(/\D/g, '').slice(0, 16))} placeholder="4242 4242 4242 4242" /><div className="split-fields"><Field label="Термін дії (MM/YY)" defaultValue="08/28" /><Field label="CVC/CVV" inputMode="numeric" defaultValue="123" /></div><Field label="Ім’я на картці" defaultValue="Jane Doe" /></form><div className="auth-bottom"><Button className="wide" type="submit" form="payment-form">Зберегти картку</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div></main>
}

function Deals({ onBack }) {
  const [deals, setDeals] = useState([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [reload, setReload] = useState(0)
  const [codes, setCodes] = useState({})
  const [reasons, setReasons] = useState({})
  const [termDrafts, setTermDrafts] = useState({})
  const [editingTerms, setEditingTerms] = useState({})
  const [actionError, setActionError] = useState('')
  useEffect(() => {
    let active = true
    setLoading(true); setError('')
    apiClient.request('/api/deals').then(async list => {
      const enriched = await Promise.all((Array.isArray(list) ? list : []).map(async deal => {
        const id = deal.dealId ?? deal.DealId
        const roles = deal.myRoles || deal.MyRoles || []
        const requests = await Promise.all([
          apiClient.request(`/api/deals/${id}/confirmation`).catch(() => null),
          apiClient.request(`/api/deals/${id}/stage`).catch(() => null),
          apiClient.request(`/api/deals/${id}/completion`).catch(() => null),
          apiClient.request(`/api/deals/${id}/stage/history`).catch(() => null),
          roles.some(role => ['Sender', 'Receiver', 'DeliveryRequester'].includes(role)) ? apiClient.request(`/api/deals/${id}/confirmation-codes`).catch(() => null) : Promise.resolve(null),
        ])
        return { ...deal, confirmation: requests[0], stage: requests[1], completion: requests[2], history: requests[3], codes: requests[4] }
      }))
      if (active) setDeals(enriched)
    }).catch(reason => { if (active) setError(reason?.message || 'Не вдалося завантажити угоди.') })
      .finally(() => { if (active) setLoading(false) })
    return () => { active = false }
  }, [reload])
  async function action(id, path, body, method = 'POST') {
    setActionError('')
    try {
      await apiClient.request(`/api/deals/${id}${path}`, { method, ...(body === undefined ? {} : { body }) })
      setReload(value => value + 1)
    } catch (reason) { setActionError(reason?.message || 'Не вдалося оновити угоду.') }
  }
  return <main className="screen form-screen"><PageHeader title="Мої угоди" back={onBack} backIcon="/figma-assets/profile-imgArrow.svg" />
    <section className="auth-hero"><h1>Угоди та доставки</h1><p>Інформація завантажується з PassBy API.</p></section>
    {error && <p className="error" role="alert">{error}</p>}{actionError && <p className="error" role="alert">{actionError}</p>}
    {loading && <p className="muted" role="status">Завантажуємо угоди…</p>}
    {!loading && !error && !deals.length && <div className="mo-empty">У вас поки немає угод.</div>}
    {deals.map(deal => {
      const id = deal.dealId ?? deal.DealId
      const roles = deal.myRoles || deal.MyRoles || []
      const isDeliverer = roles.includes('Deliverer')
      const isDraft = (deal.status || deal.Status) === 'Draft'
      const isAgreed = deal.isAgreed ?? deal.IsAgreed
      const stage = deal.stage?.currentStage ?? deal.stage?.CurrentStage
      const stageChanges = deal.history?.changes || deal.history?.Changes || []
      const terms = deal.terms || deal.Terms || {}
      const termValues = termDrafts[id] || {
        receivingLatitude: terms.receivingLatitude ?? terms.ReceivingLatitude,
        receivingLongitude: terms.receivingLongitude ?? terms.ReceivingLongitude,
        destinationLatitude: terms.destinationLatitude ?? terms.DestinationLatitude,
        destinationLongitude: terms.destinationLongitude ?? terms.DestinationLongitude,
        finalPriceWithoutCommission: terms.finalPriceWithoutCommission ?? terms.FinalPriceWithoutCommission,
      }
      const price = terms.finalPriceWithoutCommission ?? terms.FinalPriceWithoutCommission
      const input = codes[id] || {}
      return <section className="form-card deal-card" key={id}>
        <div className="deal-heading"><b>Угода №{id}</b><span>{deal.status || deal.Status}</span></div>
        <p className="muted">Винагорода: {price ?? '—'} ₴ · Редакція {deal.termsRevision ?? deal.TermsRevision}</p>
        <p className="muted">Точка передачі: {terms.receivingLatitude ?? terms.ReceivingLatitude}, {terms.receivingLongitude ?? terms.ReceivingLongitude}</p>
        <p className="muted">Точка доставки: {terms.destinationLatitude ?? terms.DestinationLatitude}, {terms.destinationLongitude ?? terms.DestinationLongitude}</p>
        <p className="muted">Погодження: {isAgreed ? 'обома сторонами' : deal.confirmation?.confirmationStatus || deal.confirmation?.ConfirmationStatus || 'очікується'}</p>
        <p className="muted">Етап доставки: {stage || 'Посилку ще не передано'}</p>
        {(deal.codes?.pickupCode || deal.codes?.PickupCode) && <p className="deal-code">Код передачі: <b>{deal.codes.pickupCode || deal.codes.PickupCode}</b></p>}
        {(deal.codes?.deliveryCode || deal.codes?.DeliveryCode) && <p className="deal-code">Код отримання: <b>{deal.codes.deliveryCode || deal.codes.DeliveryCode}</b></p>}
        {stageChanges.length > 0 && <div className="deal-history"><b>Історія</b>{stageChanges.map(change => <small key={change.changeId || change.ChangeId}>{change.stage || change.Stage}{(change.problemReason || change.ProblemReason) ? ` · ${change.problemReason || change.ProblemReason}` : ''}</small>)}</div>}
        {isDraft && !isAgreed && <Button className="wide" onClick={() => action(id, '/confirmation', { expectedTermsRevision: deal.termsRevision ?? deal.TermsRevision })}>Погодити умови</Button>}
        {isDraft && !isAgreed && <Button kind="secondary wide" onClick={() => setEditingTerms(value => ({ ...value, [id]: !value[id] }))}>{editingTerms[id] ? 'Закрити редагування умов' : 'Змінити умови'}</Button>}
        {editingTerms[id] && <><Field label="Широта передачі" type="number" step="any" value={termValues.receivingLatitude} onChange={e => setTermDrafts(value => ({ ...value, [id]: { ...termValues, receivingLatitude: e.target.value } }))} /><Field label="Довгота передачі" type="number" step="any" value={termValues.receivingLongitude} onChange={e => setTermDrafts(value => ({ ...value, [id]: { ...termValues, receivingLongitude: e.target.value } }))} /><Field label="Широта доставки" type="number" step="any" value={termValues.destinationLatitude} onChange={e => setTermDrafts(value => ({ ...value, [id]: { ...termValues, destinationLatitude: e.target.value } }))} /><Field label="Довгота доставки" type="number" step="any" value={termValues.destinationLongitude} onChange={e => setTermDrafts(value => ({ ...value, [id]: { ...termValues, destinationLongitude: e.target.value } }))} /><Field label="Винагорода без комісії" type="number" min="0" step="0.01" value={termValues.finalPriceWithoutCommission} onChange={e => setTermDrafts(value => ({ ...value, [id]: { ...termValues, finalPriceWithoutCommission: e.target.value } }))} /><Button className="wide" onClick={() => action(id, '/terms', { expectedTermsRevision: deal.termsRevision ?? deal.TermsRevision, receivingLatitude: Number(termValues.receivingLatitude), receivingLongitude: Number(termValues.receivingLongitude), destinationLatitude: Number(termValues.destinationLatitude), destinationLongitude: Number(termValues.destinationLongitude), finalPriceWithoutCommission: Number(termValues.finalPriceWithoutCommission) }, 'PUT')}>Зберегти нові умови</Button></>}
        {isDraft && <Button kind="secondary wide" onClick={() => action(id, '/cancel')}>Скасувати чернетку</Button>}
        {isDeliverer && (deal.status || deal.Status) === 'AwaitingHandover' && <><Field label="Код відправника для передачі" value={input.pickup || ''} onChange={e => setCodes(value => ({ ...value, [id]: { ...value[id], pickup: e.target.value } }))} /><Button className="wide" onClick={() => action(id, '/stage', { stage: 'PickedUp', pickupCode: input.pickup })}>Посилку забрано</Button></>}
        {isDeliverer && stage === 'PickedUp' && <Button className="wide" onClick={() => action(id, '/stage', { stage: 'InProgress' })}>Почати доставку</Button>}
        {roles.some(role => ['Deliverer', 'DeliveryRequester', 'Sender', 'Receiver'].includes(role)) && ['PickedUp', 'InProgress'].includes(stage) && <><Field label="Причина проблеми" value={reasons[id] || ''} onChange={e => setReasons(value => ({ ...value, [id]: e.target.value }))} /><Button kind="secondary wide" disabled={!reasons[id]?.trim()} onClick={() => action(id, '/stage', { stage: 'Problem', problemReason: reasons[id].trim() })}>Повідомити про проблему</Button></>}
        {isDeliverer && stage === 'Problem' && <Button className="wide" onClick={() => action(id, '/stage', { stage: 'InProgress' })}>Проблему вирішено</Button>}
        {['PickedUp', 'InProgress'].includes(stage) && <>{isDeliverer && <Field label="Код отримувача для завершення" value={input.delivery || ''} onChange={e => setCodes(value => ({ ...value, [id]: { ...value[id], delivery: e.target.value } }))} />}<Button className="wide" onClick={() => action(id, '/completion', isDeliverer ? { deliveryCode: input.delivery } : {})}>Підтвердити вручення</Button><p className="muted">{deal.completion?.completionStatus || deal.completion?.CompletionStatus || 'Очікується підтвердження сторін'}</p></>}
      </section>
    })}
    <Footer />
  </main>
}

function Role({ current, onBack, onSave }) {
  const [role, setRole] = useState(current || 'sender')
  return <main className="screen form-screen"><PageHeader title="Роль" back={onBack} backIcon="/figma-assets/role-icon.svg" /><section className="auth-hero"><h1>Оберіть вашу роль</h1><p>Ви можете змінити або поєднувати ролі пізніше в профілі.</p></section><div className="role-options"><button className={`role-option role-select ${role === 'sender' ? 'active' : ''}`} onClick={() => setRole('sender')}><span><img src="/figma-assets/role-imgPackage.svg" alt="" /></span><b>Замовник</b><small>Хочу надсилати посилки та знаходити попутних кур’єрів</small></button><button className={`role-option role-select ${role === 'courier' ? 'active' : ''}`} onClick={() => setRole('courier')}><span><img src="/figma-assets/role-imgRoute.svg" alt="" /></span><b>Кур’єр</b><small>Планую поїздки та хочу заробляти на доставці по дорозі</small></button></div><div className="auth-bottom"><Button className="wide" onClick={() => onSave(role)}>Продовжити</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div></main>
}

function Profile({ account, progress, onBack, open, onLogout, onToast, onRoleChange }) {
  const [activeRole, setActiveRole] = useState(progress.role || 'sender')
  const [isPaymentOpen, setIsPaymentOpen] = useState(false)
  const roles = progress.roles?.length ? progress.roles : progress.role ? [progress.role] : []
  function chooseRole(role) { setActiveRole(role); onRoleChange(role) }
  return <main className="screen form-screen profile-screen"><PageHeader title="Мій профіль" back={onBack} backIcon="/figma-assets/profile-imgArrow.svg" />
    <section className="profile-user-card"><div className="profile-avatar-wrap"><span className="profile-picture">{account.fullName?.slice(0, 1).toUpperCase() || 'Я'}</span><img className="profile-camera" src="/figma-assets/profile-imgCamera.svg" alt="" /></div><h1>{account.fullName || 'Користувач PassBy'}</h1>{progress.identityVerified && <span className="verified"><img src="/figma-assets/profile-imgCheck.svg" alt="" /> Особу підтверджено</span>}</section>
    <section className="profile-activity-card"><small className="profile-section-label">Активна роль · {roles.length}/2</small><div className="profile-role-switch"><button className={`${activeRole === 'sender' ? 'selected' : ''} ${roles.includes('sender') ? 'role-added' : 'add-role'}`} onClick={() => chooseRole('sender')}>{roles.includes('sender') ? 'Я Відправник' : '＋ Додати відправника'}</button><button className={`${activeRole === 'courier' ? 'selected' : ''} ${roles.includes('courier') ? 'role-added' : 'add-role'}`} onClick={() => chooseRole('courier')}>{roles.includes('courier') ? 'Я Кур’єр' : '＋ Додати кур’єра'}</button></div><button className="profile-row" onClick={() => open('my-parcels')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgBox.svg" alt="" /></span><span><b>Мої посилки</b><small>Переглянути посилки</small></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button><button className="profile-row" onClick={() => open('my-orders')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgOrders.svg" alt="" /></span><span><b>Мої замовлення</b><small>Переглянути замовлення</small></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button></section>
    <section className="profile-data-card"><div className="profile-data-heading"><b>Особисті дані</b><button onClick={() => onToast('Редагування даних буде доступне пізніше.')}>Редагувати дані</button></div><div><small>Телефон</small><b>{account.phone || 'Не вказано'}</b></div><div><small>Email</small><b>{account.email || 'Не вказано'}</b></div></section>
    <section className="profile-menu-card">
      <button className="profile-row" onClick={() => open('setup-payment')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgWallet.svg" alt="" /></span><span><b>Спосіб оплати</b><small>{progress.paymentAdded ? 'Картку додано' : 'Не налаштовано'}</small></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button>
      <button className="profile-row" onClick={() => setIsPaymentOpen(true)}><span className="profile-row-icon"><img src="/figma-assets/profile-imgWallet.svg" alt="" /></span><span><b>Оплата та замороження коштів</b><small>Вибір картки · Нова картка · Результат</small></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button>
      <button className="profile-row" onClick={() => open('verification')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgShield.svg" alt="" /></span><span><b>Верифікація особи</b><small>{progress.identityVerified ? 'Підтверджено' : 'Не підтверджено'}</small></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button>
      <button className="profile-row" onClick={() => open('deals')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgOrders.svg" alt="" /></span><span><b>Угоди та доставки</b><small>Дані з сервера PassBy</small></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button>
    </section>
    <Button kind="danger wide" onClick={onLogout}><img className="logout-icon" src="/figma-assets/profile-imgLogout.svg" alt="" />Вийти з акаунту</Button><Footer />
    <PaymentFreezeModal
      isOpen={isPaymentOpen}
      onClose={() => setIsPaymentOpen(false)}
      amount={350}
      savedCard="4512"
      onGoToDeal={() => open('deals')}
    />
  </main>
}

const searchUi = { PageHeader, Footer, Button, Field }

export default function App() {
  const [screen, setScreen] = useState('intro')
  const [returnToSearch, setReturnToSearch] = useState(false)
  const [authMode, setAuthMode] = useState('register')
  const [account, setAccount] = useState(null)
  const [loginEmail, setLoginEmail] = useState('')
  const [registrationNotice, setRegistrationNotice] = useState(false)
  const [pending, setPending] = useState(null)
  const [progress, setProgress] = useState(progressEmpty)
  const [toastText, setToastText] = useState('')
  const [searchResults, setSearchResults] = useState(null)
  useEffect(() => { if (!toastText) return; const id = setTimeout(() => setToastText(''), 2800); return () => clearTimeout(id) }, [toastText])
  const toast = value => setToastText(value)
  function enter(info, progressOverride = null) {
    if (info?.email) localStorage.setItem(LAST_EMAIL_KEY, info.email)
    setAccount(info)
    const nextProgress = normalizeProgress(progressOverride || saved(`passby-progress:${info.email}`, progressEmpty))
    setProgress(nextProgress)
    setScreen(isSetupComplete(nextProgress) ? 'registered-home' : 'home')
  }
  function goHome() { setScreen(isSetupComplete(progress) ? 'registered-home' : 'home') }
  function open(action) {
    const requiredAction = nextSetupAction(progress)
    if (requiredAction && ['verification', 'setup-payment', 'role'].includes(action) && action !== requiredAction) {
      const requiredLabel = requiredAction === 'verification' ? 'верифікацію' : requiredAction === 'setup-payment' ? 'додавання способу оплати' : 'вибір ролі'
      toast(`Спочатку завершіть ${requiredLabel}.`)
      return
    }
    setScreen(action)
  }
  function saveProgress(patch) {
    if (patch.identityVerified && !progress.documentValidated) { toast('Спочатку перевірте документ.'); return }
    if (patch.paymentAdded && !progress.identityVerified) { toast('Спочатку завершіть верифікацію.'); return }
    if (patch.role && (!progress.identityVerified || !progress.paymentAdded)) { toast('Спочатку завершіть верифікацію та додайте картку.'); return }
    const { verifiedFullName, ...progressPatch } = patch
    const next = normalizeProgress({ ...progress, ...progressPatch })
    setProgress(next)
    if (account?.email) localStorage.setItem(`passby-progress:${account.email}`, JSON.stringify(next))
    if (verifiedFullName && account?.email) {
      const updatedAccount = { ...account, fullName: verifiedFullName }
      setAccount(updatedAccount)
      localStorage.setItem(`passby-account:${account.email}`, JSON.stringify(updatedAccount))
    }
    if (patch.identityVerified || patch.paymentAdded || patch.role) setScreen(isSetupComplete(next) ? 'registered-home' : 'home')
  }
  function updateProfileRole(role) {
    const existingRoles = progress.roles?.length ? progress.roles : progress.role ? [progress.role] : []
    const saveRole = roles => {
      const next = { ...progress, role, roles }
      setProgress(next)
      if (account?.email) localStorage.setItem(`passby-progress:${account.email}`, JSON.stringify(next))
      setScreen(isSetupComplete(next) ? 'registered-home' : 'home')
    }
    if (existingRoles.includes(role)) { saveRole(existingRoles); return }
    const token = localStorage.getItem(ACCESS_TOKEN_KEY)
    if (!token) { toast('Увійдіть до акаунта, щоб додати роль.'); return }
    apiRequest('/api/roles/acquire', {
      method: 'POST', token,
      body: { role: role === 'courier' ? 'Deliverer' : 'DeliveryRequester' },
    }).then(({ response, payload }) => {
      if (!response.ok) { toast(payload?.message || `Не вдалося додати роль (${response.status}).`); return }
      const roles = [...new Set((payload?.roles || []).map(item => apiRoleToUiRole(item.name || item.Name)).filter(Boolean))]
      saveRole(roles.length ? roles : [...existingRoles, role])
    }).catch(() => toast('Не вдалося з’єднатися із сервером ролей.'))
  }
  async function register(info, setError) {
    if (!import.meta.env.DEV && !API_BASE_URL) { setError('Не налаштована адреса API фронтенду.'); return }
    let result
    try {
      result = await apiRequest('/api/auth/register', {
        method: 'POST',
        body: { emailAddress: info.email, password: info.password, phoneNumber: info.phone },
      })
    } catch {
      setError('Не вдалося з’єднатися з сервером. Перевір адресу API та мережу.')
      return
    }
    if (!result.response.ok) {
      setError(result.response.status === 409 ? 'Ця електронна пошта вже зареєстрована. Увійдіть.' : result.payload?.message || `Не вдалося створити акаунт (${result.response.status}).`)
      return
    }
    const phone = result.payload?.phoneNumber || result.payload?.PhoneNumber || info.phone
    localStorage.setItem(`passby-account:${info.email}`, JSON.stringify({ email: info.email, fullName: info.email.split('@')[0], phone }))
    setLoginEmail(info.email)
    setAuthMode('login')
    setRegistrationNotice(true)
    setPending(null)
    setScreen('auth')
  }
  async function login(email, password, setError) {
    if (!import.meta.env.DEV && !API_BASE_URL) {
      setError('Не налаштована адреса API фронтенду.')
      return
    }

    let loginResult
    try {
      loginResult = await apiRequest('/api/auth/login', {
        method: 'POST',
        body: { emailAddress: email, password },
      })
    } catch {
      setError('Не вдалося з’єднатися з сервером. Перевір адресу API та мережу.')
      return
    }

    const { response, payload } = loginResult
    if (!response.ok) {
      setError(response.status === 401
        ? 'Невірна електронна пошта або пароль.'
        : response.status === 403
          ? 'Акаунт заблоковано.'
          : payload?.message || payload?.title || `Помилка сервера (${response.status}).`)
      return
    }

    const accessToken = payload?.accessToken || payload?.AccessToken
    if (!accessToken) {
      setError('Сервер не повернув токен входу.')
      return
    }

    localStorage.setItem(ACCESS_TOKEN_KEY, accessToken)
    const [rolesResult, verificationResult, documentsResult] = await Promise.all([
      apiRequest('/api/roles/my', { token: accessToken }).catch(() => null),
      apiRequest('/api/verification/status', { token: accessToken }).catch(() => null),
      apiRequest('/api/verification/documents', { token: accessToken }).catch(() => null),
    ])

    const savedAccount = saved(`passby-account:${email}`, {}) || {}
    const savedProgress = saved(`passby-progress:${email}`, progressEmpty)
    const rolesLoaded = Boolean(rolesResult?.response.ok)
    const backendRoles = rolesLoaded
      ? [...new Set((rolesResult.payload?.roles || [])
        .map(role => apiRoleToUiRole(role.name || role.Name))
        .filter(Boolean))]
      : savedProgress.roles || (savedProgress.role ? [savedProgress.role] : [])
    const preferredRole = rolesLoaded
      ? (backendRoles.includes(savedProgress.role) ? savedProgress.role : backendRoles[0] || null)
      : savedProgress.role || null
    const verificationLoaded = Boolean(verificationResult?.response.ok)
    const lastAttempt = verificationResult?.payload?.lastAttempt || verificationResult?.payload?.LastAttempt
    const documents = documentsResult?.response.ok ? (documentsResult.payload?.documents || []) : []
    const latestDocument = documents[0] || null
    const documentId = latestDocument?.documentId || latestDocument?.DocumentId || savedProgress.verificationDocumentId || null
    const documentDetailsResult = documentId
      ? await apiRequest(`/api/verification/documents/${documentId}`, { token: accessToken }).catch(() => null)
      : null
    const identityVerified = verificationLoaded
      ? (lastAttempt?.verificationCode || lastAttempt?.VerificationCode) === 'Succeeded'
      : savedProgress.identityVerified
    const nextProgress = normalizeProgress({
      ...savedProgress,
      documentValidated: Boolean(latestDocument) || savedProgress.documentValidated || identityVerified,
      verificationDocumentId: documentId,
      verificationDocument: documentDetailsResult?.response.ok ? documentDetailsResult.payload : savedProgress.verificationDocument || null,
      verificationDocumentReference: savedProgress.verificationDocumentReference || '',
      identityVerified,
      role: preferredRole,
      roles: backendRoles,
    })
    const account = {
      ...savedAccount,
      email,
      fullName: savedAccount.fullName || email.split('@')[0],
      phone: savedAccount.phone || '',
    }

    localStorage.setItem(`passby-progress:${email}`, JSON.stringify(nextProgress))
    setRegistrationNotice(false)
    setLoginEmail(email)
    enter(account, nextProgress)
  }
  let view
  if (['my-parcels', 'my-orders', 'create-parcel', 'create-order'].includes(screen)) {
    return (
      <div className="app-shell">
        <Orders
          key={`${screen}-${account?.email}`}
          account={account}
          initialRole={returnToSearch ? 'sender' : (progress.role || 'sender')}
          initialScreen={{
            'my-parcels': 'parcels',
            'my-orders': 'orders',
            'create-parcel': 'parcel-form',
            'create-order': 'order-form'
          }[screen]}
          onBack={() => { if (returnToSearch) { setReturnToSearch(false); setScreen('search') } else goHome() }}
        />
      </div>
    )
  }
  if (screen === 'intro') view = <Intro onRegister={() => { setAuthMode('register'); setScreen('auth') }} onLogin={() => { setAuthMode('login'); setScreen('auth') }} />
  else if (screen === 'auth') view = <Auth mode={authMode} setMode={setAuthMode} onBack={() => setScreen('intro')} onRegister={info => { setPending(info); setScreen('confirmation') }} onLogin={login} initialEmail={loginEmail} registrationNotice={registrationNotice} />
  else if (screen === 'confirmation') view = <Confirmation phone={pending?.phone} onBack={() => { setPending(null); setScreen('auth') }} onConfirm={setError => register(pending, setError)} />
  else if (screen === 'home' || screen === 'registered-home') view = <Home account={account || { fullName: 'Ярослав Коваленко' }} progress={progress} open={open} onProfile={() => setScreen('profile')} onOrder={order => { if (order?.apiOffer) setScreen('search'); else toast('Деталі замовлення поки недоступні.') }} toast={toast} searchResults={searchResults} onSearch={() => setScreen('search')} onClearSearch={() => setSearchResults(null)} isRegistered={screen === 'registered-home'} />
  else if (screen === 'verification') view = <Verification account={account || { fullName: 'Користувач' }} progress={progress} onBack={goHome} onUpdate={saveProgress} />
  else if (screen === 'setup-payment') view = <SetupPayment onBack={goHome} onSave={() => saveProgress({ paymentAdded: true })} />
  else if (screen === 'role') view = <Role current={progress.role} onBack={goHome} onSave={updateProfileRole} />
  else if (screen === 'profile') view = <Profile account={account || { fullName: '', email: '', phone: '' }} progress={progress} onBack={goHome} open={open} onLogout={() => { localStorage.removeItem(ACCESS_TOKEN_KEY); localStorage.removeItem(LAST_EMAIL_KEY); setAccount(null); setProgress(progressEmpty); setScreen('intro') }} onToast={toast} onRoleChange={updateProfileRole} />
  else if (screen === 'deals') view = <Deals onBack={() => setScreen('profile')} />
  else if (screen === 'search') view = <CourierSearch key={`courier-search-${account?.email || 'default'}`} account={account} onBack={() => account ? goHome() : setScreen('intro')} onCreateOrder={() => { setReturnToSearch(true); setScreen('create-order') }} onSignIn={() => { setAuthMode('login'); setScreen('auth') }} ui={searchUi} />
  return <div className="app-shell">{view}{toastText && <div className="toast" role="status">{toastText}</div>}</div>
}