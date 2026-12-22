import { verificationStatus } from '../../api/account.js'
import { HttpError } from '../../api/httpClient.js'

export function maskPhone(value) {
  if (!value) return 'Номер недоступний'
  if (/^\+380\d{9}$/.test(value)) return '+380 ' + value.slice(4,6) + ' ••• •• ' + value.slice(-2)
  return '••• •• ' + value.slice(-2)
}

export function validate(kind, fields) {
  if (kind === 'phone') {
    if (!/^\+[1-9]\d{1,14}$/.test(fields.phone)) return 'Введіть міжнародний номер із + та кодом країни.'
  } else if (kind === 'code') {
    if (!/^\d{6}$/.test(fields.code)) return 'Введіть шестизначний код.'
  } else {
    if (kind !== 'password' && (!/^[^\s@]+@[^\s@]+$/.test(fields.email.trim()) || fields.email.trim().length > 320))
      return 'Перевірте адресу електронної пошти.'
    if (!fields.currentPassword.trim()) return 'Введіть пароль.'
    if (fields.currentPassword.length > 1024) return 'Поточний пароль задовгий.'
    if (kind === 'password') {
      if (!fields.newPassword.trim() || fields.newPassword.length < 12 || fields.newPassword.length > 1024)
        return 'Новий пароль має містити від 12 до 1024 символів.'
      if (fields.newPassword !== fields.repeat) return 'Паролі не збігаються.'
    }
  }
  return ''
}

export function singleFlight() {
  let active = false
  return async action => {
    if (active) return
    active = true
    try { return await action() } finally { active = false }
  }
}

export function createCredentials(client, session) {
  async function update(path, body, signal) {
    const response = await client.request(path, { method:'PUT', body, signal, parseResponse:() => {
      throw new Error('Expected HTTP 204')
    } })
    if (response !== null) throw new HttpError('Не вдалося підтвердити зміну.')
  }

  return {
    status:signal => verificationStatus(client,signal),
    async email({ email, currentPassword }, signal) {
      const emailAddress = email.trim().toLowerCase()
      await update('/api/users/me/email', { emailAddress, currentPassword }, signal)
      session.updateEmail(emailAddress)
      return { email:emailAddress }
    },
    async password({ currentPassword, newPassword }, signal) {
      await update('/api/users/me/password', { currentPassword, newPassword }, signal)
      session.clear(undefined, 'password')
    },
  }
}

export function errorText(error, kind) {
  if (error.status === 403 && kind !== 'login') return 'Для зміни даних потрібна чинна верифікація особи.'
  if (error.status === 409) return kind === 'email'
    ? 'Ця адреса вже зайнята або дані акаунта змінилися.'
    : 'Дані акаунта змінилися. Увійдіть повторно.'
  if (error instanceof HttpError) return error.message
  return 'Не вдалося виконати запит. Спробуйте ще раз.'
}
