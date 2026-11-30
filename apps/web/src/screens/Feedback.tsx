import { useState } from 'react'
import { api } from '../api'

type State = { kind: 'idle' } | { kind: 'sent'; id: number } | { kind: 'fallback' } | { kind: 'error'; text: string }

export default function Feedback() {
  const [subject, setSubject] = useState('')
  const [text, setText] = useState('')
  const [state, setState] = useState<State>({ kind: 'idle' })

  async function submit(e: React.FormEvent) {
    e.preventDefault()
    try {
      const result = await api<{ id: number }>('/feedback', { method: 'POST', body: JSON.stringify({ subject, text }) })
      setState({ kind: 'sent', id: result.id })
      setSubject('')
      setText('')
    } catch (error) {
      const status = Number(/\((\d+)\)/.exec(String(error))?.[1])
      if (status === 502 || status === 503) setState({ kind: 'fallback' })
      else if (status === 429) setState({ kind: 'error', text: 'Je hebt het maximum van tien meldingen per uur bereikt.' })
      else setState({ kind: 'error', text: 'Versturen is mislukt. Controleer het onderwerp en de tekst.' })
    }
  }

  return (
    <form onSubmit={submit}>
      <h1>Melding doen</h1>
      <p>Werkt er iets niet zoals je verwacht? Beschrijf wat je deed en wat er gebeurde.</p>
      <label>
        Onderwerp
        <input value={subject} onChange={(e) => setSubject(e.target.value)} maxLength={120} required />
      </label>
      <label>
        Wat gaat er mis?
        <textarea value={text} onChange={(e) => setText(e.target.value)} maxLength={2000} rows={6} required />
      </label>
      <button type="submit">Versturen</button>
      {state.kind === 'sent' && <p role="status">Bedankt. Je melding is vastgelegd onder nummer {state.id}.</p>}
      {state.kind === 'error' && <p role="alert">{state.text}</p>}
      {state.kind === 'fallback' && (
        <p role="alert">
          De applicatie kan de melding nu niet zelf vastleggen. Start in Azure DevOps de pipeline noordlijn-feedback en
          vul daar je onderwerp en tekst in.
        </p>
      )}
    </form>
  )
}
