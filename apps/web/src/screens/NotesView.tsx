import DOMPurify from 'dompurify'

// Notes may contain simple formatting pasted from e-mail, so they are rendered as HTML after sanitising.
export default function NotesView({ notes }: { notes: string }) {
  if (!notes) return null
  return <div className="notes" dangerouslySetInnerHTML={{ __html: DOMPurify.sanitize(notes) }} />
}
