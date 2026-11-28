import React from 'react'
import { createRoot } from 'react-dom/client'
import './fonts.css'
import './styles.css'
import App from './App'

// Dropping a file anywhere but a shot card must not navigate the window.
window.addEventListener('dragover', e => e.preventDefault())
window.addEventListener('drop', e => e.preventDefault())

createRoot(document.getElementById('root')).render(<App cardSize="Medium" showAudio stripScale={14} />)
