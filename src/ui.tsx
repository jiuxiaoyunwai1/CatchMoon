import { createContext, useContext, type ReactNode } from 'react'
import { icon } from './Sketch'
import { BookOpenText, ChevronRight, CodeXml, Inbox, Landmark, Languages, Radical } from 'lucide-react'
import { subjects, type Data, type Log, type Mistake, type Plan } from './model'
import type { StudyReminder } from './reminders'

export const pages = {
  overview: ['学习概览', icon('home')], plans: ['每日计划', icon('plans')], subjects: ['科目进度', icon('books')],
  focus: ['番茄钟', icon('alarm')], stats: ['学习统计', icon('stats')], calendar: ['打卡日历', icon('calendar')], mistakes: ['错题本', icon('notebook')],
} as const
export type Page = keyof typeof pages
export type DataChange = Partial<Data> | ((current: Data) => Partial<Data>)
export type Popup =
  | { kind: 'plan'; item?: Plan; date?: string }
  | { kind: 'log'; item?: Log; date?: string }
  | { kind: 'mistake'; item?: Mistake }
  | { kind: 'topic'; subject: number; index: number }
  | { kind: 'exam' | 'settings' | 'timer' | 'clear' | 'reminders' | 'daily' | 'exit' }
  | { kind: 'confirm'; title: string; message: string; run: () => void; action?: string; danger?: boolean }

interface AppState {
  d: Data; today: string; now: number; page: Page; update: (change: DataChange) => void
  show: (popup: Popup | null) => void; toast: (message: string) => void; navigate: (page: Page) => void
  startPlan: (plan: Plan) => void; check: (day: string) => void; checkDays: string[]
  reminders: StudyReminder[]; dailyTime: string; exit: () => void; failed: boolean; rawBackup: string | null
}
export const AppContext = createContext<AppState>(null!)
export const useApp = () => useContext(AppContext)
export function SubjectTag({ id }: { id: number }) {
  const s = subjects[id]
  return <span className={'tag ' + s.color}>{s.short}</span>
}
export function SubjectIcon({ id }: { id: number }) {
  const Icon = [Radical, Languages, Landmark, CodeXml][id] ?? BookOpenText
  return <span className={'subject-icon ' + subjects[id].color}><Icon size={20} /></span>
}
export function SubjectSelect({ value, all, name = 'subject', onChange }: { value: number; all?: boolean; name?: string; onChange?: (n: number) => void }) {
  return <select aria-label="科目" name={name} {...(onChange ? { value, onChange: e => onChange(+e.target.value) } : { defaultValue: value })}>
    {all && <option value={-1}>全部科目</option>}
    {subjects.map((s, i) => <option key={i} value={i}>{s.name}</option>)}
  </select>
}
export function PanelTitle({ children, extra, page, count }: { children: ReactNode; extra?: ReactNode; page?: Page; count?: string }) {
  const { navigate } = useApp()
  return <div className="panel-title"><h2>{children}{count && <small>{count}</small>}</h2>
    {extra || (page && <button className="link" onClick={() => navigate(page)}>查看全部 <ChevronRight size={15} /></button>)}
  </div>
}
export function Nothing({ children }: { children: ReactNode }) {
  return <div className="nothing"><Inbox size={36} strokeWidth={1.5} />{children}</div>
}
export function Meter({ value }: { value: number }) {
  return <div className="meter" role="progressbar" aria-valuenow={value} aria-label="完成进度"><div style={{ width: value + '%' }} /></div>
}
