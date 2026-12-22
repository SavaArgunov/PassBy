import React, { useState } from 'react';
import './PaymentFreezeModal.css';

export default function PaymentFreezeModal({
  isOpen,
  onClose,
  amount = 350,
  savedCard = '4512',
  onGoToDeal,
  onConfirmPayment, // необов'язковий колбек для реального API
}) {
  const [step, setStep] = useState('select'); // 'select' | 'new-card' | 'success' | 'error'
  const [selectedCard, setSelectedCard] = useState(savedCard);
  const [cardNumber, setCardNumber] = useState('');
  const [expiry, setExpiry] = useState('');
  const [cvv, setCvv] = useState('');
  const [loading, setLoading] = useState(false);

  if (!isOpen) return null;

  const resetAndClose = () => {
    setStep('select');
    onClose();
  };

  const handlePay = async () => {
    setLoading(true);
    try {
      if (onConfirmPayment) {
        await onConfirmPayment({
          isNewCard: step === 'new-card',
          cardNumber: step === 'new-card' ? cardNumber : savedCard,
          expiry,
          cvv,
          amount,
        });
      } else {
        // Демо-імітація запиту (якщо номер картки закінчується на 0000 -> помилка)
        await new Promise((r) => setTimeout(r, 700));
        if (step === 'new-card' && cardNumber.replace(/\s/g, '').endsWith('0000')) {
          throw new Error('Payment declined');
        }
      }
      setStep('success');
    } catch {
      setStep('error');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="pbm-overlay" onClick={resetAndClose}>
      <div className="pbm-modal" onClick={(e) => e.stopPropagation()}>
        {/* SCRUM-314: Вибір та заміна способу оплати */}
        {step === 'select' && (
          <>
            <div className="pbm-header">
              <div>
                <div className="pbm-eyebrow">ЗАМОВНИК · ПОГОДЖЕННЯ УГОДИ</div>
                <h2 className="pbm-title">Оплата та замороження коштів</h2>
              </div>
              <button className="pbm-close" onClick={resetAndClose} aria-label="Закрити">
                ✕
              </button>
            </div>

            <div className="pbm-amount-box">
              <div className="pbm-amount-label">Сума до оплати</div>
              <div className="pbm-amount-value">{amount} грн</div>
            </div>

            <div className="pbm-section-label">Оберіть картку для оплати</div>
            <label className={`pbm-card-option ${selectedCard === savedCard ? 'active' : ''}`}>
              <div className="pbm-card-left">
                <span className="pbm-card-icon">💳</span>
                <div>
                  <div className="pbm-card-number">•••• {savedCard}</div>
                  <div className="pbm-card-sub">Збережена картка</div>
                </div>
              </div>
              <input
                type="radio"
                name="card"
                checked={selectedCard === savedCard}
                onChange={() => setSelectedCard(savedCard)}
              />
            </label>

            <button
              type="button"
              className="pbm-btn pbm-btn-outline pbm-btn-add"
              onClick={() => setStep('new-card')}
            >
              + Додати нову картку
            </button>

            <p className="pbm-hint">
              Кошти будуть заморожені до вручення посилки та підтвердження отримувачем.
            </p>

            <button
              type="button"
              className="pbm-btn pbm-btn-primary"
              disabled={loading}
              onClick={handlePay}
            >
              {loading ? 'Обробка...' : 'Підтвердити та оплатити'}
            </button>
            <button type="button" className="pbm-btn pbm-btn-outline" onClick={resetAndClose}>
              Скасувати
            </button>
          </>
        )}

        {/* SCRUM-315: Додавання нової картки в угоді */}
        {step === 'new-card' && (
          <>
            <div className="pbm-header">
              <div>
                <div className="pbm-eyebrow">ЗАМОВНИК · НОВА КАРТКА</div>
                <h2 className="pbm-title">Оплата та замороження коштів</h2>
              </div>
              <button className="pbm-close" onClick={resetAndClose} aria-label="Закрити">
                ✕
              </button>
            </div>

            <div className="pbm-amount-box">
              <div className="pbm-amount-label">Сума до оплати</div>
              <div className="pbm-amount-value">{amount} грн</div>
            </div>

            <div className="pbm-field">
              <label>Номер картки</label>
              <input
                type="text"
                placeholder="4000 0000 0000 0002"
                value={cardNumber}
                onChange={(e) => setCardNumber(e.target.value)}
              />
            </div>

            <div className="pbm-row">
              <div className="pbm-field">
                <label>Термін дії</label>
                <input
                  type="text"
                  placeholder="08/28"
                  value={expiry}
                  onChange={(e) => setExpiry(e.target.value)}
                />
              </div>
              <div className="pbm-field">
                <label>Код безпеки</label>
                <input
                  type="password"
                  placeholder="•••"
                  maxLength={3}
                  value={cvv}
                  onChange={(e) => setCvv(e.target.value)}
                />
              </div>
            </div>

            <p className="pbm-hint">
              Кошти заморожуються до вручення посилки. Реквізити не відображаються кур’єру.
            </p>

            <button
              type="button"
              className="pbm-btn pbm-btn-primary"
              disabled={loading}
              onClick={handlePay}
            >
              {loading ? 'Перевірка картки...' : 'Підтвердити та оплатити'}
            </button>
            <button
              type="button"
              className="pbm-btn pbm-btn-outline"
              onClick={() => setStep('select')}
            >
              До збереженої картки
            </button>
          </>
        )}

        {/* SCRUM-316 (Success): Успішне замороження */}
        {step === 'success' && (
          <div className="pbm-result">
            <div className="pbm-status-icon pbm-success">✓</div>
            <h2 className="pbm-title pbm-center">Кошти заморожено. Угоду сформовано</h2>
            <p className="pbm-hint pbm-center">
              {amount} грн заморожено до підтвердження вручення посилки отримувачу.
            </p>
            <div className="pbm-status-pill">Очікування передачі посилки</div>
            <button
              type="button"
              className="pbm-btn pbm-btn-primary"
              onClick={() => {
                if (onGoToDeal) onGoToDeal();
                resetAndClose();
              }}
            >
              Перейти до угоди
            </button>
          </div>
        )}

        {/* SCRUM-316 (Error): Помилка списання */}
        {step === 'error' && (
          <div className="pbm-result">
            <div className="pbm-status-icon pbm-error">!</div>
            <h2 className="pbm-title pbm-center">Не вдалося списати кошти</h2>
            <p className="pbm-hint pbm-center">
              Перевірте баланс або оберіть іншу картку. Угоду ще не сформовано.
            </p>
            <div className="pbm-amount-box">
              <div className="pbm-amount-label">Сума платежу</div>
              <div className="pbm-amount-value">{amount} грн</div>
            </div>
            <button type="button" className="pbm-btn pbm-btn-primary" onClick={handlePay}>
              Спробувати ще раз
            </button>
            <button
              type="button"
              className="pbm-btn pbm-btn-outline"
              onClick={() => setStep('select')}
            >
              Обрати іншу картку
            </button>
          </div>
        )}
      </div>
    </div>
  );
}