import { useEffect, useState } from 'react'
import { api, type Job } from '../api'
import { toLocalInput } from '../format'
import NotesView from './NotesView'

// datetime-local gives "2026-12-07T08:00" in Amsterdam time; convert to an instant.
function amsterdamToIso(local: string): string {
  const asUtc = new Date(`${local}:00Z`)
  const offsetMinutes =
    (new Date(asUtc.toLocaleString('en-US', { timeZone: 'Europe/Amsterdam' })).getTime() -
      new Date(asUtc.toLocaleString('en-US', { timeZone: 'UTC' })).getTime()) /
    60000
  return new Date(asUtc.getTime() - offsetMinutes * 60000).toISOString()
}

export default function JobForm({ id, onDone }: { id: number | 'new'; onDone: () => void }) {
  const [title, setTitle] = useState('')
  const [startsAt, setStartsAt] = useState('')
  const [agreedEnd, setAgreedEnd] = useState('')
  const [notes, setNotes] = useState('')
  const [error, setError] = useState('')

  useEffect(() => {
    if (id === 'new') return
    api<Job>(`/jobs/${id}`).then((job) => {
      setTitle(job.title)
      setStartsAt(toLocalInput(job.startsAt))
      setAgreedEnd(toLocalInput(job.agreedEnd))
      setNotes(job.notes)
    })
  }, [id])

  async function submit(e: React.FormEvent) {
    e.preventDefault()
    try {
      await api<Job>(id === 'new' ? '/jobs' : `/jobs/${id}`, {
        method: id === 'new' ? 'POST' : 'PUT',
        body: JSON.stringify({
          title,
          startsAt: amsterdamToIso(startsAt),
          agreedEnd: amsterdamToIso(agreedEnd),
          notes,
        }),
      })
      onDone()
    } catch {
      setError('Opslaan mislukt. Controleer of het eind na de start ligt.')
    }
  }

  return (
    <form onSubmit={submit}>
      <h1>{id === 'new' ? 'Nieuwe opdracht' : 'Opdracht bewerken'}</h1>
      <label>
        Titel
        <input value={title} onChange={(e) => setTitle(e.target.value)} required />
      </label>
      <label>
        Start
        <input type="datetime-local" value={startsAt} onChange={(e) => setStartsAt(e.target.value)} required />
      </label>
      <label>
        Afgesproken eind
        <input type="datetime-local" value={agreedEnd} onChange={(e) => setAgreedEnd(e.target.value)} required />
      </label>
      <label>
        Opmerkingen
        <textarea value={notes} onChange={(e) => setNotes(e.target.value)} />
      </label>
      <NotesView notes={notes} />
      <button type="submit">Opslaan</button>
      <button type="button" onClick={onDone}>
        Annuleren
      </button>
      {error && <p role="alert">{error}</p>}
    </form>
  )
}
