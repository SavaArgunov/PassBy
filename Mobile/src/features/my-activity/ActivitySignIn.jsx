import { useEffect, useRef, useState } from 'react'
import { HttpError } from '../../api/httpClient.js'

export default function ActivitySignIn({ initialEmail, onLogin, onBack, PageHeader, Field, Button, Footer }) {
  const [email, setEmail] = useState(initialEmail ?? '')
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const request = useRef(null)
  useEffect(() => () => request.current?.abort(), [])

  async function submit(event) {
    event.preventDefault()
    if (request.current) return
    const controller = new AbortController()
    request.current = controller
    setBusy(true)
    setError('')
    try {
      await onLogin(email, password, controller.signal)
    } catch (reason) {
      if (!controller.signal.aborted) setError(reason instanceof HttpError ? reason.message : 'Не вдалося увійти.')
    } finally {
      request.current = null
      if (!controller.signal.aborted) setBusy(false)
    }
  }

  return <main className="screen auth-screen">
    <PageHeader title="Вхід" back={onBack} />
    <section className="auth-hero"><h1>Моя активність</h1><p>Увійдіть до серверного акаунта PassBy, щоб переглянути свої дані.</p></section>
    <form className="form-card" onSubmit={submit} aria-busy={busy}>
      <Field label="Електронна пошта" type="email" autoComplete="email" disabled={busy} value={email} onChange={event => setEmail(event.target.value)} />
      <Field label="Пароль" type="password" autoComplete="current-password" disabled={busy} value={password} onChange={event => setPassword(event.target.value)} />
      {error && <p className="error" role="alert">{error}</p>}
      <Button type="submit" className="wide" disabled={busy}>{busy ? 'Зачекайте…' : 'Увійти'}</Button>
    </form>
    <Footer />
  </main>
}
