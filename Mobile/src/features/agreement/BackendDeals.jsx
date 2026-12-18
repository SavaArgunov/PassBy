import { useEffect, useState } from 'react'
import { dealsApi } from '../../api.js'
import './agreement.css'

const statusLabels = {
  Draft: 'Чернетка',
  AwaitingHandover: 'Очікується передавання',
  InTransit: 'Посилка в дорозі',
  AwaitingPayout: 'Доставлено',
  Fulfilled: 'Виконано',
  Failed: 'Скасовано',
}

export default function BackendDeals({ ui, onBack }) {
  const { PageHeader, Button, Footer } = ui

  const [deals, setDeals] = useState([])
  const [busy, setBusy] = useState(true)
  const [error, setError] = useState('')

  async function loadDeals() {
    setBusy(true)
    setError('')

    try {
      const data = await dealsApi.list()

      if (!Array.isArray(data)) {
        throw new Error('Неочікуваний формат списку угод.')
      }

      setDeals(data)
    } catch (reason) {
      setError(reason.message)
    } finally {
      setBusy(false)
    }
  }

  useEffect(() => {
    loadDeals()
  }, [])

  return (
    <div className="ag-feature">
      <main className="screen ag-screen ag-details">

        <PageHeader
          title="Мої угоди"
          back={onBack}
        />

        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}

        {busy && <p>Завантаження...</p>}

        {!busy && !error && !deals.length && (
          <section className="ag-panel">
            <h2>У вас поки немає угод</h2>
          </section>
        )}

        {deals.map(deal => (
          <section
            className="ag-panel ag-state-panel"
            key={deal.dealId}
          >
            <span className="ag-badge">
              {statusLabels[deal.status] || deal.status}
            </span>

            <h2>Угода №{deal.dealId}</h2>

            <p>
              {deal.isAgreed
                ? 'Умови погоджено'
                : 'Очікується погодження'}
            </p>

            {deal.agreedAtUtc && (
              <p>
                {new Date(
                  deal.agreedAtUtc
                ).toLocaleString('uk-UA')}
              </p>
            )}
          </section>
        ))}

        <Button
          kind="secondary"
          disabled={busy}
          onClick={loadDeals}
        >
          Оновити угоди
        </Button>

        <Footer />

      </main>
    </div>
  )
}