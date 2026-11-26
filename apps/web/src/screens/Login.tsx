import { useState } from 'react'
import { api, setToken } from '../api'

type LoginResult = { token: string; name: string }

export default function Login({ onLogin }: { onLogin: (name: string) => void }) {
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')

  async function submit(e: React.FormEvent) {
    e.preventDefault()
    try {
      const result = await api<LoginResult>('/auth/login', {
        method: 'POST',
        body: JSON.stringify({ email, password }),
      })
      setToken(result.token)
      onLogin(result.name)
    } catch {
      setError('Inloggen mislukt. Controleer e-mailadres en wachtwoord.')
    }
  }

  return (
    <form onSubmit={submit}>
      <h1>Inloggen</h1>
      <label>
        E-mailadres
        <input value={email} onChange={(e) => setEmail(e.target.value)} type="email" required />
      </label>
      <label>
        Wachtwoord
        <input value={password} onChange={(e) => setPassword(e.target.value)} type="password" required />
      </label>
      <button type="submit">Inloggen</button>
      {error && <p role="alert">{error}</p>}
    </form>
  )
}
