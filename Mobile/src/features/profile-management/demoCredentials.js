import { HttpError } from '../../api/httpClient.js'

export function demoCredentials(scenario) {
  let pendingPhone
  async function simulate() {
    await new Promise(resolve => setTimeout(resolve, 300))
    if (scenario === 'wrong') throw new HttpError('Поточний пароль неправильний.', { status:400 })
    if (scenario === 'conflict') throw new HttpError('', { status:409 })
    if (scenario === 'offline') throw new HttpError('Немає з’єднання із сервером.')
    if (scenario === 'server') throw new HttpError('Помилка сервера. Спробуйте ще раз.', { status:500 })
  }
  return {
    account:{ email:'yaroslav@example.com', phone:'+380670000091', initial:'Я' },
    service:{
      status:async () => scenario !== 'denied',
      async email({ email }) { await simulate(); return { email:email.trim().toLowerCase() } },
      password:simulate,
      async phone({ phone }) { await simulate(); pendingPhone = phone; return { phone } },
      resend:simulate,
      async code({ code }) {
        await simulate()
        if (!pendingPhone || code !== '482163') throw new HttpError('Код неправильний. Спробуйте ще раз.')
        const phone = pendingPhone
        pendingPhone = null
        return { phone }
      },
      logout:() => { pendingPhone = null },
    },
  }
}
