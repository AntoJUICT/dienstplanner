import { useState } from 'react'
import Feedback from './screens/Feedback'
import Invoices from './screens/Invoices'
import JobForm from './screens/JobForm'
import Jobs from './screens/Jobs'
import Login from './screens/Login'
import Week from './screens/Week'

type Screen = 'jobs' | 'week' | 'invoices' | 'feedback'

export default function App() {
  const [user, setUser] = useState<string | null>(null)
  const [screen, setScreen] = useState<Screen>('jobs')
  const [editing, setEditing] = useState<number | 'new' | null>(null)

  if (!user) return <Login onLogin={setUser} />

  return (
    <main>
      <nav>
        <strong>Dienstplanner</strong>
        <button onClick={() => { setEditing(null); setScreen('jobs') }}>Opdrachten</button>
        <button onClick={() => { setEditing(null); setScreen('week') }}>Weekplanning</button>
        <button onClick={() => { setEditing(null); setScreen('invoices') }}>Facturen</button>
        <button onClick={() => { setEditing(null); setScreen('feedback') }}>Melding doen</button>
        <span>Ingelogd als {user}</span>
      </nav>
      {editing !== null ? (
        <JobForm id={editing} onDone={() => setEditing(null)} />
      ) : screen === 'jobs' ? (
        <Jobs onOpen={setEditing} />
      ) : screen === 'week' ? (
        <Week />
      ) : screen === 'feedback' ? (
        <Feedback />
      ) : (
        <Invoices />
      )}
    </main>
  )
}
