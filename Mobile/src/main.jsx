import React from 'react'
import { createRoot } from 'react-dom/client'
import App from './App.jsx'
import './styles.css'
import './figma.css'

const root = createRoot(document.getElementById('root'))
if (import.meta.env.DEV && new URLSearchParams(location.search).get('demo') === 'profile-management') {
  import('./features/profile-management/Demo.jsx').then(({ default: Demo }) => {
    root.render(<React.StrictMode><Demo App={App} /></React.StrictMode>)
  })
} else {
  root.render(<React.StrictMode><App /></React.StrictMode>)
}

if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').catch(() => {})
  })
}
