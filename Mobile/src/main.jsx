import React from 'react'
import { createRoot } from 'react-dom/client'
import App from './App.jsx'
import './styles.css'
import './figma.css'

const root = createRoot(document.getElementById('root'))
if (import.meta.env.DEV && new URLSearchParams(window.location.search).get('demo') === 'reviews') {
  import('./features/reviews/ReviewsDemo.jsx').then(({ default: ReviewsDemo }) => {
    root.render(<React.StrictMode><App ReviewsDemo={ReviewsDemo} /></React.StrictMode>)
  })
} else {
  root.render(<React.StrictMode><App /></React.StrictMode>)
}

if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').catch(() => {})
  })
}
