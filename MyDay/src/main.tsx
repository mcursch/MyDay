import { applyTheme, currentTheme } from "./theme";
import React from 'react'
import ReactDOM from 'react-dom/client'
import App from './App'

applyTheme(currentTheme());
ReactDOM.createRoot(document.getElementById('root') as HTMLElement).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>,
)
