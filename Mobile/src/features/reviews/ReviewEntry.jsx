export default function ReviewEntry({ access, Button, onOpen, onRetry }) {
  if (access.loading) return <p role="status">Перевіряємо, чи можна залишити відгук…</p>
  if (access.error) return <div>
    <p role="alert">Не вдалося перевірити право на відгук.</p>
    <Button type="button" kind="secondary" onClick={onRetry}>Спробувати ще раз</Button>
  </div>
  if (access.value?.hasReview) return <p className="rv-reviewed" role="status">Відгук залишено</p>
  if (!access.value?.canCreateReview) return <p>Відгук за цією угодою поки недоступний.</p>
  return <Button type="button" onClick={() => onOpen(access.value)}>Залишити відгук</Button>
}
