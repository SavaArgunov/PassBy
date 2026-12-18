
import { QRCodeSVG } from 'qrcode.react'
import './qrConfirmation.css'

export default function SenderConfirmation({
  context,
  pickupCode,
  onBack,
  ui,
}) {
  const { PageHeader, Button } = ui

  return (
    <main className="screen ag-screen qr-screen">

      <PageHeader
        title="Підтвердження посилки"
        back={onBack}
      />

      <div className="qr-screen-content">

        <span className="qr-step-label">
          ВІДПРАВНИК · ЕТАП 1 З 2
        </span>

        <h1>Передача кур’єру</h1>

        <p className="qr-description">
          Передайте посилку та покажіть свій
          QR-код кур’єру для підтвердження.
        </p>

        <section className="qr-order-card">
          <h3>
            {context.order.from} → {context.order.to}
          </h3>

          <p>{context.order.parcel}</p>

          <small>
            Кур’єр: {context.deliverer.name}
          </small>
        </section>

        <section className="qr-code-card">

          <h3>Ваш унікальний QR-код</h3>

          {pickupCode ? (
            <>
              <div className="qr-image">
                <QRCodeSVG
                  value={String(pickupCode)}
                  size={180}
                  level="M"
                  marginSize={4}
                  bgColor="#ffffff"
                  fgColor="#000000"
                />
              </div>

              <p className="qr-code-value">
                Код: {pickupCode}
              </p>

              <span className="qr-waiting">
                Очікує сканування кур’єром
              </span>
            </>
          ) : (
            <p className="qr-description">
              Код підтвердження поки недоступний.
            </p>
          )}

        </section>

        <div className="qr-warning">
          Показуйте код лише кур’єру, коли
          передаєте йому посилку.
        </div>

      </div>

      <div className="qr-bottom-actions">
        <Button onClick={onBack}>
          Повернутися до угоди
        </Button>
      </div>

    </main>
  )
}
