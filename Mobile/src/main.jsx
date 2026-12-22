import React from 'react'
import { createRoot } from 'react-dom/client'
import App from './App.jsx'
import './styles.css'
import './figma.css'

const root = createRoot(document.getElementById('root'))
function render(Demo) {
  root.render(<React.StrictMode><App Demo={Demo} /></React.StrictMode>)
}

const demos = import.meta.env.DEV && {
  'profile-management': () => import('./features/profile-management/Demo.jsx'),
  'my-activity': () => import('./features/my-activity/ActivityDemo.jsx'),
  reviews: () => import('./features/reviews/ReviewsDemo.jsx'),
  onboarding: () => import('./features/OnboardingDemo.jsx'),
}
const name = new URLSearchParams(location.search).get('demo')
if (demos && Object.hasOwn(demos, name)) demos[name]().then(module => render(module.default))
else render()

if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').catch(() => {})
  })
}
