
import { useEffect, useRef, useState } from 'react'
import { BrowserQRCodeReader } from '@zxing/browser'
import './qrConfirmation.css'
import scannerCat from './scanner-cat.png'

export default function CourierScanner({
  mode = 'delivery',
  onScan,
  onBack,
  ui,
  busy = false,
  completionNote,
  manualRetry = false,
}) {
  const { PageHeader, Button } = ui

  const videoRef = useRef(null)
  const controlsRef = useRef(null)
  const scannedRef = useRef(false)
  const onScanRef = useRef(onScan)

  const [cameraError, setCameraError] = useState('')
  const [manualCode, setManualCode] = useState('')
  const [scanError, setScanError] = useState('')
  const [scanning, setScanning] = useState(false)
  const [attempt, setAttempt] = useState(0)
  const [needsRetry, setNeedsRetry] = useState(false)

  const isPickup = mode === 'pickup'

  useEffect(() => {
    onScanRef.current = onScan
  }, [onScan])

  async function submitCode(value) {
    const code = String(value || '').trim()

    if (!code || scannedRef.current) return

    scannedRef.current = true
    controlsRef.current?.stop()
    setScanning(false)
    setScanError('')

    try {
      const success = await onScanRef.current(code)

      if (success === false) {
        setScanError('Код не підтверджено. Спробуйте ще раз.')
        if (manualRetry) setNeedsRetry(true)
        else {
          scannedRef.current = false
          setAttempt(value => value + 1)
        }
      }
    } catch (error) {
      setScanError(
        error.message || 'Не вдалося перевірити код.'
      )
      if (manualRetry) setNeedsRetry(true)
      else {
        scannedRef.current = false
        setAttempt(value => value + 1)
      }
    }
  }

  useEffect(() => {
    const reader = new BrowserQRCodeReader()
    let active = true
    let controls

    scannedRef.current = false
    setCameraError('')

    async function startCamera() {
      try {
        controls = await reader.decodeFromConstraints(
          {
            audio: false,
            video: {
              facingMode: { ideal: 'environment' },
            },
          },
          videoRef.current,
          (result, error, scannerControls) => {
            if (!active || !result || scannedRef.current) return

            controlsRef.current = scannerControls
            submitCode(result.getText())
          }
        )

        if (!active || scannedRef.current) {
          controls.stop()
          return
        }

        controlsRef.current = controls
        setScanning(true)
      } catch {
        if (!active) return

        setScanning(false)
        setCameraError(
          'Не вдалося отримати доступ до камери. ' +
          'Перевірте дозволи браузера або введіть код вручну.'
        )
      }
    }

    startCamera()

    return () => {
      active = false
      controls?.stop()
      controlsRef.current?.stop()
      controlsRef.current = null
    }
  }, [attempt])

  return (
    <main className="screen ag-screen qr-screen">

      <PageHeader
        title="Сканування коду"
        back={onBack}
      />

      <div className="qr-screen-content">

        <span className="qr-step-label">
          {isPickup
            ? 'ПІДТВЕРДЖЕННЯ ПЕРЕДАЧІ'
            : 'ПІДТВЕРДЖЕННЯ ВРУЧЕННЯ'}
        </span>

        <h1 className="qr-scanner-title">
          {isPickup
            ? 'Відскануйте код відправника для підтвердження передачі'
            : 'Відскануйте код отримувача для підтвердження вручення'}
        </h1>

        <p className="qr-description">
          Розмістіть QR-код у рамці.
        </p>

        <div className="qr-scanner">
<img
  src={scannerCat}
  alt="Попередній перегляд сканера"
  className="qr-camera-placeholder"
  style={{ display: scanning ? 'none' : 'block' }}
/>
          <video
  ref={videoRef}
  className="qr-camera-video"
  style={{ opacity: scanning ? 1 : 0 }}
  autoPlay
  muted
  playsInline
/>

          <div className="qr-scanner-frame">
            <span className="qr-corner top-left" />
            <span className="qr-corner top-right" />
            <span className="qr-corner bottom-left" />
            <span className="qr-corner bottom-right" />
            <span className="qr-scan-line" />
          </div>

          <span className="qr-scanner-status">
            {busy
              ? 'Перевірка коду...'
              : scanning
                ? 'Очікування QR-коду...'
                : 'Камера неактивна'}
          </span>

        </div>

        {cameraError && (
          <div className="qr-warning">
            {cameraError}
          </div>
        )}

        {scanError && (
          <div className="qr-error" role="alert">
            {scanError}
          </div>
        )}

        <section className="qr-manual-card">

          <label htmlFor="manual-confirmation-code">
            Ввести код вручну
          </label>

          <input
            id="manual-confirmation-code"
            className="qr-manual-input"
            type="text"
            value={manualCode}
            onChange={event => setManualCode(event.target.value)}
            placeholder="Код підтвердження"
            autoComplete="off"
            disabled={busy}
          />

          <Button
            disabled={busy || needsRetry || !manualCode.trim()}
            onClick={() => submitCode(manualCode)}
          >
            Підтвердити код
          </Button>

          {needsRetry && <Button kind="secondary" disabled={busy} onClick={() => {
            scannedRef.current = false
            setNeedsRetry(false)
            setScanError('')
            setManualCode('')
            setAttempt(value => value + 1)
          }}>Спробувати інший код</Button>}

        </section>

        <p className="qr-scanner-note">
          {isPickup
            ? 'Після підтвердження передачі посилка перейде до етапу доставки.'
            : (completionNote || 'Для завершення доставки необхідне підтвердження обох сторін.')}
        </p>

      </div>

      <div className="qr-bottom-actions">
        <Button
          kind="secondary"
          onClick={onBack}
          disabled={busy}
        >
          Скасувати
        </Button>
      </div>

    </main>
  )
}
