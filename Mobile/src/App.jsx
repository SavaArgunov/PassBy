import { apiClient, authSession } from './api/runtime.js'
import { registerAccount } from './api/authService.js'
import { HttpError } from './api/httpClient.js'
import { acquireRole, loadAccount } from './api/account.js'
import { useCallback, useEffect, useRef, useState } from 'react'
import Management from './features/profile-management/Management.jsx'
import ActivityFlow from './features/my-activity/ActivityFlow.jsx'
import { createApiActivitySource } from './features/my-activity/apiActivitySource.js'
import Orders from './Orders.jsx'

const activitySource = createApiActivitySource(apiClient)

const sampleOrders = [
  { id: 'PB-1048', from: 'Київ', to: 'Львів', route: 'Київ → Львів', item: 'Документи', size: '0,5 кг', price: 250, courier: 'Марко', time: 'Сьогодні, 14:30', ownerType: 'sender' },
  { id: 'PB-1051', from: 'Одеса', to: 'Київ', route: 'Одеса → Київ', item: 'Невелика посилка', size: '1,2 кг', price: 320, courier: 'Олена', time: 'Завтра, 09:00', ownerType: 'courier' },
  { id: 'PB-1055', from: 'Львів', to: 'Дніпро', route: 'Львів → Дніпро', item: 'Особисті речі', size: '2 кг', price: 410, courier: 'Андрій', time: 'Завтра, 11:20', ownerType: 'sender' },
]

const orderPool = [
  ...sampleOrders,
  ...sampleOrders.flatMap((order, routeIndex) => Array.from({ length: 23 }, (_, index) => ({
    ...order,
    id: `PB-${1100 + routeIndex * 100 + index}`,
    price: order.price + ((index % 5) - 2) * 10,
    ownerType: (index + routeIndex) % 2 ? 'courier' : 'sender',
    courier: ['Марко', 'Олена', 'Андрій', 'Ірина', 'Дмитро'][index % 5],
  }))),
]

function shuffleOrders(orders) {
  const shuffled = [...orders]
  for (let index = shuffled.length - 1; index > 0; index -= 1) {
    const other = Math.floor(Math.random() * (index + 1))
    ;[shuffled[index], shuffled[other]] = [shuffled[other], shuffled[index]]
  }
  return shuffled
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

function Intro({ onRegister, onLogin, onActivity }) {
  return <main className="screen intro-screen">
    <PageHeader right={<Button kind="outline compact" onClick={onLogin}>Увійти</Button>} />
    <section className="intro-hero">
      <span className="eyebrow">ПОПУТНА ДОСТАВКА ПОСИЛОК</span>
      <h1>Посилка їде туди.<br /><em>Кур’єр — дорогою.</em></h1>
      <p>PassBy поєднує людей, які хочуть надіслати посилку, з тими, хто вже прямує у потрібному напрямку та може доставити її дорогою.</p>
    </section>
    <Button className="wide" onClick={onRegister}>Створити акаунт <span>→</span></Button>
    <Button kind="secondary wide" onClick={onLogin}>У мене вже є акаунт</Button>
    <Button kind="secondary wide" onClick={onActivity}>Моя активність</Button>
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

function Auth({ mode, setMode, onBack, onRegister, onLogin, initialEmail = '', notice }) {
  const [email, setEmail] = useState(initialEmail)
  const [phone, setPhone] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const registering = mode === 'register'
  const [busy,setBusy] = useState(false)
  const submitting = useRef(null)
  useEffect(() => () => submitting.current?.abort(), [])

  async function submit(event) {
    event.preventDefault()
    if (submitting.current) return
    const emailAddress = email.trim().toLowerCase()
    if (!/^[^\s@]+@[^\s@]+$/.test(emailAddress) || emailAddress.length > 320)
      return setError('Перевірте адресу електронної пошти.')
    if (!password.trim()) return setError('Введіть пароль.')
    const controller = new AbortController()
    submitting.current = controller
    setError('')
    setBusy(true)
    try {
      const { signal } = controller
      if (registering) {
        const result = await registerAccount(apiClient, { email:emailAddress, password, phone }, signal)
        if (!signal.aborted) onRegister(result)
      } else {
        await authSession.login(apiClient,emailAddress,password,{ signal })
        if (!signal.aborted) onLogin()
      }
    } catch (reason) {
      if (controller.signal.aborted) return
      if (reason.status === 409) setError('Ця електронна адреса вже зареєстрована.')
      else setError(reason instanceof HttpError ? reason.message : 'Не вдалося виконати запит.')
    } finally {
      submitting.current = null
      if (!controller.signal.aborted) setBusy(false)
    }
  }
  return <main className="screen auth-screen"><PageHeader title={registering ? 'Реєстрація' : 'Вхід'} back={onBack} backLabel="На головну" backIcon={registering ? '/figma-assets/register-icon.svg' : '/figma-assets/login-icon.svg'} />
    <section className="auth-hero"><span className="eyebrow">{registering ? 'НОВИЙ АКАУНТ' : 'ВХІД ДО PASSBY'}</span><h1>{registering ? 'Створити акаунт' : 'З поверненням!'}</h1><p>{registering ? 'Зареєструйтеся, щоб надіслати посилку або доставити її дорогою.' : 'Увійдіть за електронною поштою та паролем.'}</p></section>
    {!registering && notice && <p className="success-note" role="status">{notice}</p>}
    <form id="auth-form" className="form-card" onSubmit={submit} noValidate>
      <div className="segmented"><button type="button" className={!registering ? 'selected' : ''} disabled={busy} onClick={() => { setMode('login'); setError('') }}>Вхід</button><button type="button" className={registering ? 'selected' : ''} disabled={busy} onClick={() => { setMode('register'); setError('') }}>Реєстрація</button></div>
      <Field disabled={busy} label="Електронна пошта" type="email" autoComplete="email" value={email} onChange={e => setEmail(e.target.value)} placeholder="name@example.com" />
      <Field disabled={busy} label="Пароль" type="password" autoComplete={registering ? 'new-password' : 'current-password'} value={password} onChange={e => setPassword(e.target.value)} placeholder={registering ? "Щонайменше 12 символів" : "Введіть пароль"} />
      {registering && <Field disabled={busy} label="Номер телефону" type="tel" autoComplete="tel" value={phone} onChange={e => setPhone(e.target.value)} placeholder="+380 67 123 45 67" />}
      {error && <p className="error" role="alert">{error}</p>}
    </form>
    <p className="switch-copy">{registering ? 'Вже маєте акаунт?' : 'Ще не маєте акаунта?'} <button type="button" disabled={busy} onClick={() => { setMode(registering ? 'login' : 'register'); setError('') }}>{registering ? 'Увійти' : 'Зареєструватися'}</button></p>
    <div className="auth-bottom"><Button className="wide" type="submit" form="auth-form" disabled={busy}>{busy ? 'Зачекайте…' : registering ? 'Зареєструватися' : 'Увійти'} →</Button><Footer /></div>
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
    ['Спосіб оплати', progress.paymentAdded === null ? 'Не вдалося перевірити' : progress.paymentAdded ? 'Картку додано' : 'Ще не додано', 'setup-payment'],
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

function Home({ account, progress, open, onProfile, onOrder, toast, searchResults, onSearch, onClearSearch, isRegistered, onActivity }) {
  const [visibleCount, setVisibleCount] = useState(3)
  const [randomOrders] = useState(() => shuffleOrders(orderPool))
  const setupComplete = isSetupComplete(progress)
  const activeAction = nextSetupAction(progress)
  const registeredHome = setupComplete
  const listedOrders = searchResults?.items || randomOrders
  const listKey = searchResults?.key || 'random'
  useEffect(() => { setVisibleCount(searchResults ? 10 : 3) }, [listKey])
  return <main className="screen home-screen" data-screen={isRegistered ? 'registered-home' : 'home'}><PageHeader right={<button className="avatar" aria-label="Профіль" onClick={onProfile}>{account.email[0].toUpperCase()}</button>} />
    {!setupComplete && <Progress progress={progress} open={open} activeAction={activeAction} />}
    {registeredHome ? <section className="welcome-card home-ready-card"><span className="eyebrow">ПЛАТФОРМА СПІЛЬНОЇ ДОСТАВКИ</span><h1>Вітаємо!</h1><p>Переглядайте посилки, які можна доставити дорогою.</p><img className="welcome-art" src="/figma-assets/home-ready-icon.svg" alt="" /></section> : <section className="welcome-card role-welcome"><span className="eyebrow">ПЛАТФОРМА СПІЛЬНОЇ ДОСТАВКИ</span><h1>{progress.role ? 'Вітаємо!' : 'Оберіть свою роль'}</h1><p>{progress.role ? 'Надсилайте посилки або доставляйте їх дорогою.' : 'Надсилайте посилки або доставляйте їх дорогою. Оберіть, як користуватися PassBy.'}</p><img className="welcome-art people-art" src="/role-exchange.png" alt="Замовник і кур’єр обмінюються посилкою" /></section>}
    {!progress.role && <section className="hint-card"><b>Почніть із вибору ролі</b><p>Відправник — надсилайте посилки.<br />Кур’єр — доставляйте їх дорогою.<br />Оберіть роль, щоб почати.</p><Button disabled={activeAction !== 'role'} onClick={() => open('role')}>Обрати роль</Button></section>}
    <section className="popular-section"><div className="section-heading"><div><h2>Замовлення інших</h2>{searchResults && <p>Результати пошуку · {searchResults.route}</p>}</div><div className="section-heading-actions">{searchResults && <button className="clear-search-button" onClick={onClearSearch}>Скинути</button>}<button className="search-icon-button" aria-label="Пошук замовлень" onClick={() => onSearch()}><img src="/figma-assets/home-ready-imgSearch.svg" alt="" /></button></div></div>
      {listedOrders.slice(0, visibleCount).map((order, i) => <article className="order-card" key={order.id} onClick={() => onOrder(order)}><span className="location-icon"><img src={`/figma-assets/home-ready-imgPin${i % 3 || ''}.svg`} alt="" /></span><div>{!registeredHome && <span className={`order-type-badge ${order.ownerType}`}>{order.ownerType === 'courier' ? 'Кур’єр' : 'Замовник'}</span>}<b>{order.route}</b><small>{order.item} · {order.size}</small><button className="pill-button" onClick={e => { e.stopPropagation(); onOrder(order) }}>{registeredHome ? 'Доставити' : 'Переглянути деталі'}</button></div><strong>{order.price} ₴</strong></article>)}
      {visibleCount < listedOrders.length && <button className="show-more-button" onClick={() => setVisibleCount(count => Math.min(count + 10, listedOrders.length))}>Показати ще <span>+10</span></button>}
    </section>
    <Button className="wide" kind="secondary" onClick={onActivity}>Моя активність</Button>
    {registeredHome ? <div className="home-actions"><Button kind="outline" onClick={() => open('my-parcels')}><img className="home-action-icon" src="/figma-assets/home-ready-img1.svg" alt="" />+ Посилка</Button><Button onClick={() => open('my-orders')}>+ Замовлення</Button></div> : <Button className="wide" onClick={() => progress.role ? toast('Створення відправлення доступне після підключення сервера.') : toast('Для виконання дії підтвердіть роль.')}>＋ Створити відправлення</Button>}
    <Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" />
  </main>
}

function SetupStatus({ verification, progress, onBack, onRefresh }) {
  const title = verification ? 'Верифікація' : 'Спосіб оплати'
  const payment = progress.paymentAdded === null ? 'Не вдалося завантажити способи оплати.'
    : progress.paymentAdded ? 'Є активний спосіб оплати.' : 'Активних способів оплати немає.'
  return <main className="screen form-screen">
    <PageHeader title={title} back={onBack} />
    <section className="auth-hero">
      <h1>{verification ? (progress.identityVerified ? 'Особу підтверджено' : 'Немає чинної верифікації') : payment}</h1>
      <p>{verification ? 'Проходження перевірки в застосунку поки недоступне.' : 'Додавання картки в застосунку поки недоступне.'}</p>
    </section>
    <Button onClick={onRefresh}>Оновити статус</Button>
  </main>
}

function Role({ current, onBack, onSave }) {
  const [role, setRole] = useState(current || 'sender')
  return <main className="screen form-screen"><PageHeader title="Роль" back={onBack} backIcon="/figma-assets/role-icon.svg" /><section className="auth-hero"><h1>Оберіть вашу роль</h1><p>Ви можете змінити або поєднувати ролі пізніше в профілі.</p></section><div className="role-options"><button className={`role-option role-select ${role === 'sender' ? 'active' : ''}`} onClick={() => setRole('sender')}><span><img src="/figma-assets/role-imgPackage.svg" alt="" /></span><b>Замовник</b><small>Хочу надсилати посилки та знаходити попутних кур’єрів</small></button><button className={`role-option role-select ${role === 'courier' ? 'active' : ''}`} onClick={() => setRole('courier')}><span><img src="/figma-assets/role-imgRoute.svg" alt="" /></span><b>Кур’єр</b><small>Планую поїздки та хочу заробляти на доставці по дорозі</small></button></div><div className="auth-bottom"><Button className="wide" onClick={() => onSave(role)}>Продовжити</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div></main>
}

function Profile({ account, progress, onBack, open, onLogout, onToast, onRoleChange, onActivity }) {
  const { role:activeRole, roles } = progress
  return <main className="screen form-screen profile-screen"><PageHeader title="Мій профіль" back={onBack} backIcon="/figma-assets/profile-imgArrow.svg" />
    <section className="profile-user-card"><div className="profile-avatar-wrap"><span className="profile-picture">{account.email[0].toUpperCase()}</span></div>
      <h1 style={{ overflowWrap:'anywhere' }}>{account.email}</h1>
      {progress.identityVerified ? <span className="verified"><img src="/figma-assets/profile-imgCheck.svg" alt="" /> Особу підтверджено</span>
        : <small>Немає чинної верифікації</small>}
    </section>
    <section className="profile-activity-card"><small className="profile-section-label">Активна роль · {roles.length}/2</small><div className="profile-role-switch"><button className={`${activeRole === 'sender' ? 'selected' : ''} ${roles.includes('sender') ? 'role-added' : 'add-role'}`} onClick={() => onRoleChange('sender')}>{roles.includes('sender') ? 'Я Замовник' : '＋ Додати замовника'}</button><button className={`${activeRole === 'courier' ? 'selected' : ''} ${roles.includes('courier') ? 'role-added' : 'add-role'}`} onClick={() => onRoleChange('courier')}>{roles.includes('courier') ? 'Я Кур’єр' : '＋ Додати кур’єра'}</button></div><button className="profile-row" onClick={() => onActivity('parcels')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgBox.svg" alt="" /></span><span><b>Мої посилки</b><small>Активні відправлення</small></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button><button className="profile-row" onClick={() => onActivity('orders')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgOrders.svg" alt="" /></span><span><b>Мої замовлення</b><small>Доставки у виконанні</small></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button></section>
    <section className="profile-data-card"><div className="profile-data-heading"><b>Особисті дані</b><button onClick={() => open('management')}>Редагувати дані</button></div><div><small>Email</small><b style={{overflowWrap:"anywhere"}}>{account.email}</b></div></section>
    <section className="profile-menu-card"><button className="profile-row" onClick={() => open('setup-payment')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgWallet.svg" alt="" /></span><span><b>Гаманець та виплати</b></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button><button className="profile-row" onClick={() => onToast('Способи пересування з’являться тут.')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgCar.svg" alt="" /></span><span><b>Способи пересування</b></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button><button className="profile-row" onClick={() => open('verification')}><span className="profile-row-icon"><img src="/figma-assets/profile-imgShield.svg" alt="" /></span><span><b>Безпека та верифікація</b></span><img className="profile-chevron" src="/figma-assets/profile-imgChevron.svg" alt="" /></button></section>
    <Button kind="danger wide" onClick={onLogout}><img className="logout-icon" src="/figma-assets/profile-imgLogout.svg" alt="" />Вийти з акаунту</Button><Footer />
  </main>
}

function Search({ onBack, toast, onSearchResults }) {
  const [side, setSide] = useState('sender')
  const [orderId, setOrderId] = useState(sampleOrders[0].id)
  const order = sampleOrders.find(item => item.id === orderId) || sampleOrders[0]
  return <main className="screen form-screen search-screen"><PageHeader title="Пошук" back={onBack} backIcon="/figma-assets/search-icon.svg" />
    <div className="segmented"><button className={side === 'sender' ? 'selected' : ''} onClick={() => setSide('sender')}>Замовник</button><button className={side === 'courier' ? 'selected' : ''} onClick={() => setSide('courier')}>Кур’єр</button></div>
    <label className="field search-order-select"><span>Моє замовлення</span><select value={orderId} onChange={e => setOrderId(e.target.value)}>{sampleOrders.map(item => <option key={item.id} value={item.id}>{item.id} · {item.route}</option>)}</select></label>
    <section className="hint-card search-intro"><b>{side === 'sender' ? 'Пошук за замовленням' : 'Пошук поїздки'}</b><p>{side === 'sender' ? 'Використаємо маршрут і параметри посилки з вашого існуючого замовлення.' : 'Знайдемо замовників, яким підходить ваш маршрут.'}</p></section>
    <section className="search-order-card"><span className="eyebrow">МОЄ ЗАМОВЛЕННЯ</span><h2>{order.route}</h2><small>Посилка</small><b>{order.item === 'Документи' ? 'Ноутбук MacBook Pro 16' : order.item}</b><div className="package-size"><small>Вага та габарити</small><b>{order.size === '0,5 кг' ? '2,5 кг · 40 × 30 × 10 см' : `${order.size} · 30 × 20 × 10 см`}</b></div><div className="search-place"><small>Звідки</small><b>{order.from}{order.from === 'Київ' ? ', Вокзальна пл., 1' : ''}</b></div><div className="search-place"><small>Куди</small><b>{order.to}{order.to === 'Львів' ? ', пл. Ринок, 1' : ''}</b></div></section>
    <section className="hint-card search-empty"><b>Не знайшли відповідного {side === 'sender' ? 'кур’єра' : 'замовника'}?</b><p>Після пошуку можна розширити результати: залишити лише вагу або перевірити всі три габарити посилки разом.</p></section>
    <div className="search-bottom"><Button className="wide" onClick={() => { onSearchResults(orderPool.filter(item => item.route === order.route), order.route); onBack() }}>Знайти {side === 'sender' ? 'кур’єра' : 'замовника'}</Button><Button kind="secondary wide" onClick={onBack}>Скасувати</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div>
  </main>
}

export default function App({ Demo }) {
  if (import.meta.env.DEV && Demo) {
    return <div className="app-shell"><Demo {...{ PageHeader, Button, Footer, Field, Role }} /></div>
  }
  return <PassByApp />
}

function PassByApp() {
  const [screen, setScreen] = useState('intro')
  const [activity, setActivity] = useState(null)
  const [authMode, setAuthMode] = useState('login')
  const [account, setAccount] = useState(null)
  const [loginEmail, setLoginEmail] = useState('')
  const [notice, setNotice] = useState('')
  const [progress, setProgress] = useState(null)
  const [loadError, setLoadError] = useState('')
  const [reload, setReload] = useState(0)
  const [toastText, setToastText] = useState('')
  const [searchResults, setSearchResults] = useState(null)
  const roleRequest = useRef(null)
  useEffect(() => {
    if (!toastText) return
    const id = setTimeout(() => setToastText(''), 2800)
    return () => clearTimeout(id)
  }, [toastText])

  function showAuth(mode, email = '', message = '') {
    setAuthMode(mode)
    setLoginEmail(email)
    setNotice(message)
    setScreen('auth')
  }

  useEffect(() => {
    return authSession.onEnd(reason => {
      roleRequest.current?.abort()
      roleRequest.current = null
      setActivity(null)
      setAccount(null)
      setProgress(null)
      setLoadError('')
      setSearchResults(null)
      setToastText('')
      const message = reason === 'password' ? 'Пароль змінено. Увійдіть із новим паролем.'
        : reason === 'expired' ? 'Сеанс завершився. Увійдіть повторно.' : ''
      showAuth('login', reason === 'logout' ? '' : account?.email, message)
    })
  }, [account])

  const expiresAt = account?.expiresAt
  useEffect(() => {
    if (!expiresAt) return
    const checkSession = () => authSession.getToken()
    const timer = setTimeout(checkSession, Math.max(0, expiresAt - Date.now()) + 1)
    window.addEventListener('pageshow', checkSession)
    document.addEventListener('visibilitychange', checkSession)
    return () => {
      clearTimeout(timer)
      window.removeEventListener('pageshow', checkSession)
      document.removeEventListener('visibilitychange', checkSession)
    }
  }, [expiresAt])

  useEffect(() => {
    if (!expiresAt) return
    const controller = new AbortController()
    const { signal } = controller
    setLoadError('')
    loadAccount(apiClient,signal).then(data => {
      if (signal.aborted || !authSession.getToken()) return
      setProgress(previous => data.roles.includes(previous?.role) ? { ...data, role:previous.role } : data)
      setScreen(current => current === 'loading-activity' ? 'activity' : 'home')
    }).catch(error => {
      if (!signal.aborted && error.status !== 401) setLoadError(error.message)
    })
    return () => controller.abort()
  }, [expiresAt,reload])

  function openActivity(tab) {
    setActivity({ tab, from:screen === 'profile' ? 'profile' : 'home' })
    if (account) setScreen('activity')
    else showAuth('login')
  }

  function refresh() {
    setScreen(activity ? 'loading-activity' : 'loading')
    setReload(value => value + 1)
  }

  const setVerified = useCallback(identityVerified => {
    setProgress(previous => previous && { ...previous, identityVerified })
  }, [])

  const goHome = () => setScreen('home')
  const toast = setToastText
  const open = setScreen
  const logout = () => authSession.clear()

  async function selectRole(role) {
    if (roleRequest.current) return
    if (progress.roles.includes(role)) {
      setProgress({ ...progress, role })
      if (screen === 'role') goHome()
      return
    }
    const controller = new AbortController()
    roleRequest.current = controller
    try {
      const roles = await acquireRole(apiClient,role,controller.signal)
      if (controller.signal.aborted) return
      setProgress(previous => ({ ...previous, roles, role }))
      setScreen(current => current === 'role' ? 'home' : current)
    } catch (error) {
      if (!controller.signal.aborted) toast(error.status === 409 ? 'Роль уже додано або заблоковано.' : error.message)
    } finally {
      if (roleRequest.current === controller) roleRequest.current = null
    }
  }

  let view
  if (screen === 'activity') view = <ActivityFlow source={activitySource}
    initialTab={activity.tab ?? (progress.role === 'courier' ? 'orders' : 'parcels')}
    initialRole={progress.role} granted={progress.roles} userId={progress.userId}
    onBack={() => { setScreen(activity.from); setActivity(null) }}
    onSignIn={logout} onSignOut={logout} PageHeader={PageHeader} Button={Button} Footer={Footer} />
  else if (screen === 'management') view = <Management PageHeader={PageHeader}
    initialEmail={account.email} onVerified={setVerified}
    onUpdate={() => setAccount(authSession.getAccount())}
    onBack={() => setScreen('profile')} />
  else if (screen === 'intro') view = <Intro onActivity={() => openActivity()} onRegister={() => showAuth('register')} onLogin={() => showAuth('login')} />
  else if (screen === 'auth') view = <Auth key={authMode} mode={authMode} setMode={mode => showAuth(mode)}
    onBack={() => { setActivity(null); setScreen('intro') }} initialEmail={loginEmail} notice={notice}
    onRegister={({email}) => showAuth('login',email,'Акаунт створено. Увійдіть, щоб продовжити.')}
    onLogin={() => {
      setAccount(authSession.getAccount())
      setLoginEmail('')
      setNotice('')
      setScreen(activity ? 'loading-activity' : 'loading')
    }} />
  else if (screen === 'loading' || screen === 'loading-activity') view = <main className="screen form-screen"><PageHeader />
    {loadError ? <><p role="alert" className="error">{loadError}</p>
      <Button onClick={refresh}>Спробувати ще раз</Button></> : <p role="status">Завантажуємо профіль…</p>}
    <Button kind="secondary" onClick={logout}>Вийти з акаунту</Button>
  </main>
  else if (screen === 'home') view = <Home onActivity={() => openActivity()} account={account} progress={progress} open={open} onProfile={() => setScreen('profile')}
    onOrder={() => toast('Деталі замовлення поки недоступні.')} toast={toast} searchResults={searchResults}
    onSearch={() => setScreen('search')} onClearSearch={() => setSearchResults(null)} isRegistered={isSetupComplete(progress)} />
  else if (screen === 'verification' || screen === 'setup-payment') view = <SetupStatus
    verification={screen === 'verification'} progress={progress} onBack={goHome} onRefresh={refresh} />
  else if (screen === 'role') view = <Role current={progress.role} onBack={goHome} onSave={selectRole} />
  else if (screen === 'profile') view = <Profile onActivity={openActivity} account={account} progress={progress} onBack={goHome}
    open={open} onLogout={logout} onToast={toast} onRoleChange={selectRole} />
  else if (screen === 'my-parcels' || screen === 'my-orders') view = <Orders
    account={{ ...account, userId:progress.userId }} initialRole={progress.role}
    initialScreen={screen === 'my-parcels' ? 'parcels' : 'orders'} onBack={goHome} />
  else if (screen === 'search') view = <Search onBack={goHome} toast={toast} onSearchResults={(items, route) => setSearchResults({ items, route, key: `search-${Date.now()}` })} />
  return <div className="app-shell">{view}{toastText && <div className="toast" role="status">{toastText}</div>}</div>
}
