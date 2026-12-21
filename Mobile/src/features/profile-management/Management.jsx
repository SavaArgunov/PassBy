import { useEffect, useRef, useState } from 'react'
import { createCredentials, errorText, maskPhone, singleFlight, validate } from './credentials.js'
import { apiClient, authSession } from '../../api/runtime.js'
import './management.css'

const server = createCredentials(apiClient, authSession)
const labels = { email:'Електронна пошта', phone:'Номер телефону', password:'Пароль' }
const titles = {
  email:'Змінити електронну пошту', phone:'Змінити номер телефону',
  code:'Підтвердити новий номер', password:'Змінити пароль',
}
const actions = {
  email:'Зберегти адресу', phone:'Надіслати код', code:'Підтвердити номер', password:'Зберегти пароль',
}
const icons = {
  email:'M4 5h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z M3 7l9 6 9-6',
  phone:'M8 2h8a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2z M11 18h2',
  password:'M5 10h14v11H5z M8 10V7a4 4 0 0 1 8 0v3 M12 14v3',
  close:'M5 5l14 14M19 5L5 19',
  eye:'M2 12Q12 0 22 12Q12 24 2 12z M15 12a3 3 0 1 1-6 0 3 3 0 1 1 6 0',
}

function Icon({ name, size=18 }) {
  return <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none"
    stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">
    <path d={icons[name]} />
  </svg>
}

function Password({ label, name }) {
  const [visible,setVisible] = useState(false)
  return <div className="pm-field">
    <label htmlFor={name}>{label}</label>
    <div className="pm-input">
      <input id={name} name={name} type={visible ? 'text' : 'password'} maxLength={1024}
        autoComplete={name === 'currentPassword' ? 'current-password' : 'new-password'} />
      <button type="button" aria-pressed={visible} aria-label={(visible ? 'Приховати ' : 'Показати ') + label.toLowerCase()}
        onClick={() => setVisible(!visible)}><Icon name="eye" /></button>
    </div>
  </div>
}

function Code() {
  const [value,setValue] = useState('')
  return <label className="pm-field">Код підтвердження
    <span className="pm-code">
      {Array.from({ length:6 }, (_,index) => <span key={index} className={index === Math.min(value.length,5) ? 'active' : ''}>{value[index]}</span>)}
      <input autoComplete="one-time-code" inputMode="numeric" name="code" value={value}
        onChange={event => setValue(event.target.value.replace(/\D/g,'').slice(0,6))} />
    </span>
  </label>
}

function Editor({ kind, service, pendingPhone, onClose, onDone }) {
  const dialog = useRef(null)
  const [submitOnce] = useState(singleFlight)
  const [busy,setBusy] = useState(false)
  const [error,setError] = useState('')
  const [notice,setNotice] = useState('')
  const [generation,setGeneration] = useState(0)
  const request = useRef(null)
  useEffect(() => {
    const element = dialog.current
    const viewport = window.visualViewport
    function fitKeyboard() {
      if (!viewport) return
      element.style.setProperty('--pm-height', viewport.height + 'px')
      element.style.setProperty('--pm-center', (viewport.offsetTop + viewport.height / 2) + 'px')
      if (element.contains(document.activeElement)) document.activeElement.scrollIntoView({ block:'nearest' })
    }
    element.showModal()
    element.querySelector('input')?.focus()
    fitKeyboard()
    viewport?.addEventListener('resize', fitKeyboard)
    viewport?.addEventListener('scroll', fitKeyboard)
    return () => {
      viewport?.removeEventListener('resize', fitKeyboard)
      viewport?.removeEventListener('scroll', fitKeyboard)
      request.current?.abort()
      element.close()
    }
  }, [])

  function send(event) {
    event.preventDefault()
    const fields = Object.fromEntries(new FormData(event.currentTarget))
    const resend = event.nativeEvent.submitter?.value === 'resend'
    if (kind === 'phone') fields.phone = fields.phone.replace(/[ ()-]/g,'')
    const message = resend ? '' : validate(kind,fields)
    setNotice('')
    setError(message)
    if (message) return
    submitOnce(async () => {
      const controller = new AbortController()
      request.current = controller
      setBusy(true)
      try {
        const result = await service[resend ? 'resend' : kind](fields,controller.signal)
        if (controller.signal.aborted) return
        if (resend) {
          setGeneration(value => value+1)
          setNotice('Новий код надіслано.')
        } else onDone(kind,result)
      } catch (reason) {
        if (controller.signal.aborted) return
        setError(errorText(reason,kind))
      } finally {
        if (!controller.signal.aborted) setBusy(false)
      }
    })
  }

  return <dialog ref={dialog} className="pm-modal" aria-labelledby="pm-title"
    onCancel={event => { event.preventDefault(); if (!busy) onClose() }}>
    <form noValidate onSubmit={send} aria-busy={busy}>
      <fieldset disabled={busy}>
        <div className="pm-top"><span className="pm-icon"><Icon name={kind === 'code' ? 'phone' : kind} size={20} /></span>
          <button type="button" aria-label="Закрити" onClick={onClose}><Icon name="close" size={22}/></button></div>
        <h2 id="pm-title">{titles[kind]}</h2>
        <p>{{
          email:'Введіть нову адресу й поточний пароль. Адреса для входу зміниться одразу.',
          password:'Введіть поточний пароль і задайте новий.',
          phone:'Введіть номер у міжнародному форматі.',
          code:'Введіть 6-значний код для підтвердження нового номера.',
        }[kind]}</p>
        {kind === 'email' && <label className="pm-field">Нова електронна пошта
          <span className="pm-input"><Icon name="email"/>
            <input type="email" name="email" autoComplete="email" maxLength={320} />
          </span></label>}
        {kind === 'phone' && <label className="pm-field">Новий номер
          <span className="pm-input"><Icon name="phone"/><input name="phone" type="tel" autoComplete="tel" defaultValue={pendingPhone || '+380'}/></span>
        </label>}
        {kind === 'code' && <>
          <div className="pm-number"><div><small>Новий номер</small>{maskPhone(pendingPhone)}</div>
            <button type="button" onClick={() => onDone('edit')}>Змінити</button></div>
          <Code key={generation}/>
        </>}
        {['email','password'].includes(kind) && <Password label="Поточний пароль" name="currentPassword"/>}
        {kind === 'password' && <>
          <Password name="newPassword" label="Новий пароль"/>
          <Password name="repeat" label="Повторіть новий пароль"/>
          <p className="pm-hint">Новий пароль має містити щонайменше 12 символів.</p>
        </>}
        {error && <p role="alert">{error}</p>}
        {notice && <p role="status">{notice}</p>}
        <button type="submit" className="pm-primary">{busy ? 'Зачекайте…' : actions[kind]}</button>
        {kind === 'code' && <button type="submit" value="resend" className="pm-resend">Надіслати код ще раз</button>}
      </fieldset>
    </form>
  </dialog>
}

export default function Management({ PageHeader, initialEmail, onBack, onUpdate, onVerified, demo }) {
  const service = demo?.service ?? server
  const [account,setAccount] = useState(demo?.account ?? { email:initialEmail })
  const [editor,setEditor] = useState(null)
  const [pendingPhone,setPendingPhone] = useState('')
  const [notice,setNotice] = useState('')
  const [reload,setReload] = useState(0)
  const [verified,setVerified] = useState(null)
  const [error,setError] = useState('')
  useEffect(() => {
    const controller = new AbortController()
    setError('')
    setVerified(null)
    service.status(controller.signal).then(result => {
      if (controller.signal.aborted) return
      setVerified(result)
      onVerified?.(result)
    }).catch(reason => {
      if (controller.signal.aborted) return
      setError(errorText(reason,'status'))
    })
    return () => controller.abort()
  }, [reload, service, onVerified])

  function done(kind, result) {
    if (kind === 'edit') return setEditor('phone')
    if (kind === 'phone') {
      setPendingPhone(result.phone)
      return setEditor('code')
    }
    if (kind === 'password' && !demo) return
    const next = { ...account, ...result }
    setAccount(next)
    onUpdate?.(next.email)
    setEditor(null)
    setPendingPhone('')
    setNotice({ email:'Електронну пошту змінено.', password:'Пароль змінено.', code:'Номер телефону підтверджено.' }[kind] || '')
  }

  const values = { email:account.email, phone:maskPhone(account.phone), password:'••••••••••' }
  return <main className="screen pm-screen">
    <PageHeader right={<button className="pm-avatar" aria-label="Назад до профілю" onClick={onBack}>{account.initial || account.email?.[0]?.toUpperCase() || '←'}</button>} />
    <section className="pm-hero"><small>НАЛАШТУВАННЯ ПРОФІЛЮ</small><h1>Керування обліковими даними</h1>
      <p>Оновлюйте дані для входу до свого акаунта PassBy.</p></section>
      <section className="pm-card"><h2>Дані для входу</h2>
        {Object.keys(labels).map(key => <div className="pm-row" key={key}>
          <span className="pm-icon"><Icon name={key} size={16}/></span>
          <div><strong>{labels[key]}</strong><small>{values[key]}</small></div>
          <button type="button" aria-label={'Змінити · ' + labels[key]} disabled={!verified || !service[key]}
            onClick={() => { setNotice(''); setEditor(key) }}>Змінити</button>
        </div>)}
      </section>
      {notice && <p role="status">{notice}</p>}
      {verified === null && !error && <p role="status">Перевіряємо статус верифікації…</p>}
      {verified === false && <p role="alert">Для зміни даних потрібна чинна верифікація особи.</p>}
      {error && <p role="alert">{error}</p>}
      {(error || verified === false) && <button className="pm-link" onClick={() => setReload(value => value+1)}>Перевірити ще раз</button>}
      {!service.phone && <p>Зміна номера телефону поки недоступна.</p>}
      <button className="pm-link" onClick={onBack}>← Назад</button>
    {editor && <Editor key={editor} {...{ kind:editor, service, pendingPhone }}
      onDone={done}
      onClose={() => { setEditor(null); setPendingPhone('') }}/>}
  </main>
}
