import { useEffect, useState } from 'react'
import { api, type PlanningDay } from '../api'
import { formatDateTime, weekStart } from '../format'

function shift(start: string, days: number): string {
  const d = new Date(`${start}T00:00:00Z`)
  d.setUTCDate(d.getUTCDate() + days)
  return d.toISOString().slice(0, 10)
}

export default function Week() {
  const [start, setStart] = useState(weekStart(new Date()))
  const [days, setDays] = useState<PlanningDay[]>([])

  useEffect(() => {
    api<PlanningDay[]>(`/planning/week?start=${start}`).then(setDays)
  }, [start])

  return (
    <section>
      <h1>Weekplanning</h1>
      <button onClick={() => setStart(shift(start, -7))}>Vorige week</button>
      <span> Week vanaf {start} </span>
      <button onClick={() => setStart(shift(start, 7))}>Volgende week</button>
      {days.length === 0 && <p>Geen opdrachten in deze week.</p>}
      {days.map((day) => (
        <div key={day.date}>
          <h2>{day.date}</h2>
          <ul>
            {day.jobs.map((job) => (
              <li key={job.id}>
                {job.title} ({formatDateTime(job.startsAt)} tot {formatDateTime(job.agreedEnd)})
              </li>
            ))}
          </ul>
        </div>
      ))}
    </section>
  )
}
