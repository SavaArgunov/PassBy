import { useEffect, useId, useRef, useState } from 'react'
import { COMMENT_LIMIT, ReviewError, reviewInput } from './reviewModel.js'

const descriptions = ['Дуже погано', 'Погано', 'Задовільно', 'Добре', 'Відмінно']
const roleLabels = { Deliverer: 'кур’єр', DeliveryRequester: 'замовник' }

function Star({ filled }) {
  return <svg aria-hidden="true" viewBox="0 0 24 24" width="22" height="22">
    <path d="m12 2.9 2.74 5.55 6.13.9-4.43 4.32 1.04 6.1L12 16.9l-5.48 2.87 1.04-6.1L3.13 9.35l6.13-.9Z"
      fill={filled ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="1.75" strokeLinejoin="round" />
  </svg>
}

export default function ReviewDialog({ eligibility, service, Button, draft, onDraft, onClose, onCreated, onEligibilityChanged, onError }) {
  const dialog = useRef(null)
  const heading = useRef(null)
  const terminalNotice = useRef(null)
  const submitting = useRef(false)
  const titleId = useId()
  const descriptionId = useId()
  const ratingId = useId()
  const [pending, setPending] = useState(false)
  const [error, setError] = useState('')
  const [terminal, setTerminal] = useState('')

  useEffect(() => {
    const element = dialog.current
    element.showModal()
    heading.current.focus()
    return () => element.close()
  }, [])

  useEffect(() => {
    if (terminal) terminalNotice.current.focus()
  }, [terminal])

  function close() {
    if (!submitting.current) onClose()
  }

  async function submit(event) {
    event.preventDefault()
    if (submitting.current || terminal) return
    setError('')
    submitting.current = true
    setPending(true)
    try {
      const result = await service.createReview(eligibility.negotiationId, reviewInput(draft))
      setTerminal('success')
      onCreated(result)
    } catch (reason) {
      onError?.(reason)
      setError(reason instanceof ReviewError ? reason.message : 'Не вдалося опублікувати відгук. Спробуйте ще раз.')
      if (['DUPLICATE', 'INELIGIBLE', 'NOT_FOUND'].includes(reason?.code)) {
        setTerminal('unavailable')
        onEligibilityChanged()
      }
    } finally {
      submitting.current = false
      setPending(false)
    }
  }

  return <dialog ref={dialog} className="rv-dialog" aria-labelledby={titleId} aria-describedby={descriptionId}
    onCancel={event => { event.preventDefault(); close() }}
    onClick={event => {
      if (event.target !== event.currentTarget) return
      const rect = event.currentTarget.getBoundingClientRect()
      if (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom) close()
    }}>
    <div className="rv-dialog-heading">
      <h2 id={titleId} ref={heading} tabIndex={-1}>Залишити відгук</h2>
      <button type="button" className="rv-close" aria-label="Закрити" disabled={pending} onClick={close}>
        <svg aria-hidden="true" width="24" height="24" viewBox="0 0 24 24"><path d="m6 6 12 12M18 6 6 18" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></svg>
      </button>
    </div>
    <p id={descriptionId} className="rv-dialog-context">
      {eligibility.target.name} · {roleLabels[eligibility.target.role]} · угода {eligibility.reference}
    </p>
    {terminal ? <div className="rv-terminal">
      <p ref={terminalNotice} tabIndex={-1} role={terminal === 'success' ? 'status' : 'alert'}>{terminal === 'success' ? 'Дякуємо! Відгук опубліковано.' : error}</p>
      <Button type="button" onClick={close}>Закрити</Button>
    </div> : <form className="rv-form" onSubmit={submit} aria-busy={pending}>
      <fieldset className="rv-rating" disabled={pending} aria-describedby={ratingId}>
        <legend>Як пройшла доставка?</legend>
        <div className="rv-stars">
          {descriptions.map((description, index) => {
            const value = index + 1
            return <label key={value} className={value <= draft.rating ? 'rv-star rv-filled' : 'rv-star'}>
              <input type="radio" name={ratingId} value={value} checked={draft.rating === value}
                aria-label={`${value} із 5 · ${description}`} onChange={() => onDraft({ ...draft, rating: value })} />
              <span><Star filled={value <= draft.rating} /></span>
            </label>
          })}
        </div>
        <p id={ratingId} className="rv-rating-text" aria-live="polite">
          {draft.rating ? `${draft.rating} із 5 · ${descriptions[draft.rating - 1]}` : 'Оберіть оцінку від 1 до 5'}
        </p>
      </fieldset>
      <label className="rv-comment">
        <span>Коментар · необов’язково</span>
        <textarea value={draft.comment} maxLength={COMMENT_LIMIT} disabled={pending}
          onChange={event => onDraft({ ...draft, comment: event.target.value })} />
      </label>
      {error && <p className="rv-error" role="alert">{error}</p>}
      {pending && <span role="status" className="rv-sr">Публікуємо відгук…</span>}
      <Button type="submit" disabled={pending}>{pending ? 'Публікуємо…' : error ? 'Спробувати ще раз' : 'Опублікувати відгук'}</Button>
      <Button type="button" kind="secondary" disabled={pending} onClick={close}>Не зараз</Button>
    </form>}
  </dialog>
}
