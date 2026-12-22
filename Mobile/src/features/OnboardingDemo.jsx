import { useRef, useState } from 'react'

// Keep the team's prototype screens isolated from the authenticated account.
const mockDocumentOwner = 'Ярослав Коваленко'

export default function OnboardingDemo({ PageHeader, Button, Footer, Field, Role }) {
  const [step, setStep] = useState('phone')
  const [progress, setProgress] = useState({ documentValidated:false })
  const ui = { PageHeader, Button, Footer, Field }
  if (step === 'phone') return <Confirmation {...ui} phone="+380 00 000 00 00"
    onBack={() => window.location.assign('/')} onConfirm={() => setStep('document')} />
  if (step === 'document') return <Verification {...ui} progress={progress}
    onBack={() => setStep('phone')} onUpdate={patch => {
      if (patch.identityVerified) setStep('payment')
      else setProgress(patch)
    }} />
  if (step === 'payment') return <SetupPayment {...ui} onBack={() => setStep('document')} onSave={() => setStep('role')} />
  return <Role onBack={() => setStep('payment')} onSave={() => window.location.assign('/')} />
}

function Confirmation({ PageHeader, Button, Footer, phone, onConfirm, onBack }) {
  const [code, setCode] = useState('842')
  const [error, setError] = useState('')
  const inputRefs = useRef([])
  function changeDigit(index, value) {
    const digit = value.replace(/\D/g, '').slice(-1)
    setCode(current => { const next = current.padEnd(4, ' ').split(''); next[index] = digit || ' '; return next.join('').trimEnd() })
    setError('')
    if (digit && index < 3) inputRefs.current[index + 1]?.focus()
  }
  return <main className="screen auth-screen confirmation-screen"><PageHeader title="Підтвердження" back={onBack} backIcon="/figma-assets/confirmation-icon.svg" />
    <section className="auth-hero"><h1>Підтвердження номера</h1><p>Демонстрація для {phone}. Введіть тестовий код 8420.</p></section>
    <form id="confirmation-form" className="form-card otp-form" onSubmit={e => { e.preventDefault(); code === '8420' ? onConfirm() : setError('Демо-код: 8420.') }}>
      <div className="otp">{[0, 1, 2, 3].map(index => <input key={index} ref={node => { inputRefs.current[index] = node }} aria-label={`Цифра ${index + 1}`} inputMode="numeric" maxLength={1} value={(code[index] || '').trim()} onChange={e => changeDigit(index, e.target.value)} onKeyDown={e => { if (e.key === 'Backspace' && !code[index] && index > 0) inputRefs.current[index - 1]?.focus() }} />)}</div><p className="muted center">Надіслати код повторно через 00:59</p>{error && <p className="error" role="alert">{error}</p>}
    </form><div className="auth-bottom"><Button className="wide" type="submit" form="confirmation-form">Підтвердити</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div>
  </main>
}

function Verification({ PageHeader, Button, Footer, Field, progress, onBack, onUpdate }) {
  const [number, setNumber] = useState('')
  const [error, setError] = useState('')
  function submitDocument(e) {
    e.preventDefault()
    const normalized = number.replace(/\s+/g, '').toUpperCase()
    if (!/^(?:[A-ZА-ЯІЇЄҐ]{2}\d{6}|\d{9})$/u.test(normalized)) {
      setError('Введіть номер у форматі AA123456 або дев’ять цифр.')
      return
    }
    setNumber(normalized)
    onUpdate({ documentValidated: true })
  }
  return <main className="screen form-screen"><PageHeader title="Верифікація" back={onBack} backIcon={progress.documentValidated ? '/figma-assets/verification-end-icon.svg' : '/figma-assets/verification-start-icon.svg'} />
    <section className="auth-hero"><span className="eyebrow">КРОК 1 · ВЕРИФІКАЦІЯ</span><h1>{progress.identityVerified ? 'Особу підтверджено' : progress.documentValidated ? 'Це ваші дані?' : 'Перевірка документа'}</h1><p>{progress.documentValidated ? 'Чи належать ці дані вам?' : 'Введіть тестовий номер документа, щоб побачити дані. Це демонстраційна перевірка.'}</p></section>
    {progress.documentValidated ? <section className="form-card verification-result"><div className="success-note">Дані документа підтверджено</div><small>Власник документа</small><b>{mockDocumentOwner}</b></section> : <form id="verification-form" className="form-card" onSubmit={submitDocument} noValidate><Field label="Номер документа" value={number} onChange={e => { setNumber(e.target.value); setError('') }} placeholder="Наприклад, AA123456" autoComplete="off" autoCapitalize="characters" />{error && <p className="error" role="alert">{error}</p>}</form>}
    {progress.documentValidated && !progress.identityVerified ? <div className="auth-bottom"><Button className="wide" onClick={() => onUpdate({ identityVerified: true, verifiedFullName: mockDocumentOwner })}>Так, це я</Button><Button kind="secondary wide" onClick={() => onUpdate({ documentValidated: false })}>Ні, перевірити інший</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div> : !progress.documentValidated ? <div className="auth-bottom"><Button className="wide" type="submit" form="verification-form">Перевірити документ</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div> : <Footer />}
  </main>
}

function SetupPayment({ PageHeader, Button, Footer, Field, onBack, onSave }) {
  const [card, setCard] = useState('4242424242424242')
  return <main className="screen form-screen"><PageHeader title="Спосіб оплати" back={onBack} backIcon="/figma-assets/payment-icon.svg" /><section className="auth-hero"><h1>Платіжна картка</h1><p>Демонстрація. Використовуйте лише тестові дані картки.</p></section><form id="payment-form" className="form-card payment-form" onSubmit={e => { e.preventDefault(); onSave() }}><Field label="Номер картки" inputMode="numeric" value={card.replace(/(\d{4})(?=\d)/g, '$1 ')} onChange={e => setCard(e.target.value.replace(/\D/g, '').slice(0, 16))} placeholder="4242 4242 4242 4242" /><div className="split-fields"><Field label="Термін дії (MM/YY)" defaultValue="08/28" /><Field label="CVC/CVV" inputMode="numeric" defaultValue="123" /></div><Field label="Ім’я на картці" defaultValue="Jane Doe" /></form><div className="auth-bottom"><Button className="wide" type="submit" form="payment-form">Зберегти картку</Button><Footer text="PassBy · З’єднуємо відправників і тих, кому зручно доставити дорогою" /></div></main>
}
