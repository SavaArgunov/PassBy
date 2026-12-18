
import { QRCodeSVG } from 'qrcode.react'
import './qrConfirmation.css'

export default function ReceiverConfirmation({
  context,
  deliveryCode,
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
          ОТРИМУВАЧ · ЕТАП 2 З 2
        </span>

        <h1>Отримання посилки</h1>

        <p className="qr-description">
          Отримайте посилку та покажіть свій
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

          {deliveryCode ? (
            <>
              <div className="qr-image">
                <QRCodeSVG
                  value={String(deliveryCode)}
                  size={180}
                  level="M"
                  marginSize={4}
                  bgColor="#ffffff"
                  fgColor="#000000"
                />
              </div>

              <p className="qr-code-value">
                Код: {deliveryCode}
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
          Спершу огляньте посилку. Сканування
          підтверджує її отримання.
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
