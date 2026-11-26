import { useEffect, useState } from 'react'
import { api, type Job } from '../api'
import { formatDateTime } from '../format'

export default function Jobs({ onOpen }: { onOpen: (id: number | 'new') => void }) {
  const [jobs, setJobs] = useState<Job[]>([])
  const [error, setError] = useState('')

  useEffect(() => {
    api<Job[]>('/jobs').then(setJobs).catch(() => setError('Opdrachten laden mislukt.'))
  }, [])

  return (
    <section>
      <h1>Opdrachten</h1>
      <button onClick={() => onOpen('new')}>Nieuwe opdracht</button>
      {error && <p role="alert">{error}</p>}
      <table>
        <thead>
          <tr>
            <th>Titel</th>
            <th>Start</th>
            <th>Afgesproken eind</th>
          </tr>
        </thead>
        <tbody>
          {jobs.map((job) => (
            <tr key={job.id}>
              <td>
                <button className="link" onClick={() => onOpen(job.id)}>
                  {job.title}
                </button>
              </td>
              <td>{formatDateTime(job.startsAt)}</td>
              <td>{formatDateTime(job.agreedEnd)}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </section>
  )
}
