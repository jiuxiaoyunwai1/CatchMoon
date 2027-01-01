import { useEffect, useMemo, useRef, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { ArrowRight, BookPlus, CalendarDays, ChevronDown, ChevronsUpDown, CircleAlert, ClockPlus, Database, ListPlus, LogOut, Menu, Plus, Settings, Timer, X } from 'lucide-react'
import { AppContext, pages, type DataChange, type Page, type Popup } from './ui'
import { clock, dayKey, finishTimer, fmt, freshTimer, initial, modes, parseBackup, storageKey, weekday, type Plan } from './model'
import { emitTimerReminder, pendingReminders } from './reminders'
import { useDailyReminder } from './daily'
import Scenery from './Scenery'
import { planTitle } from './plan-title'
import { Overview, FocusPage, PlansPage, SubjectsPage } from './Study'
import { CalendarPage, MistakesPage, StatsPage } from './Records'
import { Dialog } from './Dialog'
import { Sketch } from './Sketch'
import './style.css'
import './plan-card.css'

const views = { overview: Overview, plans: PlansPage, subjects: SubjectsPage, focus: FocusPage, stats: StatsPage, calendar: CalendarPage, mistakes: MistakesPage }
function pageFromHash(): Page {
  const key = location.hash.slice(1) as Page
  return Object.hasOwn(pages, key) ? key : 'overview'
}
function readData() {
  let raw: string | null = null
  try {
    raw = localStorage.getItem(storageKey)
    return { data: raw === null ? initial() : parseBackup(raw), blocked: null }
  } catch {
    // 旧版本可能已保存重复编号。保留原文，避免示例数据覆盖原记录。
    return { data: initial(), blocked: { raw } }
  }
}
const first = readData()
const exitKey = storageKey + '.exited'

function App() {
  const [d, setData] = useState(first.data)
  const [blocked, setBlocked] = useState(first.blocked)
  const [writeFailed, setWriteFailed] = useState(false)
  const failed = !!blocked || writeFailed
  const [exited, setExited] = useState(() => {
    try { return sessionStorage.getItem(exitKey) === '1' } catch { return false }
  })
  const daily = useDailyReminder(exited)
  const [page, setPage] = useState(pageFromHash)
  const [viewKey, setViewKey] = useState(0)
  const [popup, show] = useState<Popup | null>(null)
  const [menu, setMenu] = useState(false)
  const [quick, setQuick] = useState(false)
  const [notice, setNotice] = useState('')
  const dismiss = useRef<number | undefined>(undefined)
  const [now, setNow] = useState(Date.now)
  const today = dayKey(new Date(now))
  const hour = new Date(now).getHours()
  const greeting = hour < 5 ? '夜深了' : hour < 12 ? '早上好' : hour < 14 ? '中午好' : hour < 18 ? '下午好' : '晚上好'
  const t = d.timer
  const active = !!t.end || t.remaining < d.lengths[t.mode] * 60000
  const linkedPlan = active && t.plan ? d.plans.find(plan => plan.id === t.plan) : undefined
  const checkDays = [...new Set([...d.checkins, ...d.examples])]
  const reminders = useMemo(() => pendingReminders(d, today), [d, today])
  const View = views[page]
  const PageIcon = pages[page][1]
  const update = (change: DataChange) => {
    // A validated, explicitly confirmed backup can replace unreadable storage.
    if (typeof change !== 'function' && change.version === 1) setBlocked(null)
    setData(current => ({ ...current, ...(typeof change === 'function' ? change(current) : change) }))
  }
  const toast = (message: string) => {
    clearTimeout(dismiss.current)
    setNotice(message)
    dismiss.current = window.setTimeout(() => setNotice(''), 3000)
  }
  function navigate(to: Page) {
    location.hash = to
    // A reminder should open today's view even if this page is filtered to a different date.
    if (page === to && popup?.kind === 'reminders') setViewKey(key => key + 1)
    setMenu(false); setQuick(false); show(null)
    window.scrollTo(0, 0)
  }
  function completeTimer() {
    setData(old => old.timer.end === t.end ? finishTimer(old) : old)
    toast(emitTimerReminder(t, d.lengths[t.mode]))
  }
  function exit() {
    const time = Date.now()
    if (t.end && t.end <= time) completeTimer()
    else if (t.end) update({ timer: { ...t, end: 0, remaining: Math.min(t.remaining, t.end - time) } })
    try { sessionStorage.setItem(exitKey, '1') } catch { /* Keep the tab usable without storage. */ }
    clearTimeout(dismiss.current)
    setNotice(''); show(null); setMenu(false); setQuick(false); setExited(true)
    window.scrollTo(0, 0)
  }
  function resume() {
    try { sessionStorage.removeItem(exitKey) } catch { /* Session storage is optional. */ }
    setNow(Date.now()); setExited(false)
  }
  function startPlan(p: Plan) {
    const launch = () => {
      const start = Date.now()
      const timer = freshTimer(d.lengths[0], 0, p.subject, p.id, p.title)
      setNow(start)
      update({ timer: { ...timer, end: start + timer.remaining } })
      navigate('focus')
    }
    if (t.plan === p.id && !t.mode && active) { navigate('focus'); return }
    if (active) show({ kind: 'confirm', title: '开始新的专注？', message: '这会结束当前计时，未完成的时间不会计入学习统计。', action: '开始专注', run: launch })
    else launch()
  }
  function check(day: string) {
    if (day > today) return
    if (checkDays.includes(day)) {
      show({ kind: 'confirm', title: '取消打卡？', message: `将移除 ${fmt(day)} 的打卡标记，学习记录会保留。`, action: '取消打卡', danger: true,
        run: () => {
          update(current => ({ checkins: current.checkins.filter(k => k !== day), examples: current.examples.filter(k => k !== day) }))
          toast('已取消打卡')
        } })
    } else { update({ checkins: [...d.checkins, day] }); toast(day === today ? '今日打卡成功，继续加油！' : '补卡成功') }
  }

  useEffect(() => {
    if (blocked) return
    try { localStorage.setItem(storageKey, JSON.stringify(d)); setWriteFailed(false) } catch { setWriteFailed(true) }
  }, [d, blocked])
  useEffect(() => {
    const hash = () => { setPage(pageFromHash()); setMenu(false); show(null); setQuick(false); window.scrollTo(0, 0) }
    const key = (e: KeyboardEvent) => { if (e.key === 'Escape') { setQuick(false); setMenu(false) } }
    const sync = (e: StorageEvent) => {
      if (e.key !== storageKey || e.newValue === null) return
      try {
        const latest = localStorage.getItem(storageKey)
        if (latest !== e.newValue) return
        const data = parseBackup(latest)
        setBlocked(null)
        setData(previous => JSON.stringify(previous) === latest ? previous : data)
      } catch { setBlocked({ raw: e.newValue }) }
    }
    window.addEventListener('hashchange', hash); window.addEventListener('keydown', key); window.addEventListener('storage', sync)
    return () => { window.removeEventListener('hashchange', hash); window.removeEventListener('keydown', key); window.removeEventListener('storage', sync) }
  }, [])
  useEffect(() => {
    document.documentElement.dataset.theme = d.dark ? 'dark' : 'light'
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', d.dark ? '#221e29' : '#fbf7f1')
  }, [d.dark])
  useEffect(() => {
    if (exited) return
    const tick = () => setNow(Date.now())
    tick()
    const interval = window.setInterval(tick, t.end ? 250 : 15000)
    window.addEventListener('focus', tick); document.addEventListener('visibilitychange', tick)
    return () => { clearInterval(interval); window.removeEventListener('focus', tick); document.removeEventListener('visibilitychange', tick) }
  }, [t.end, exited])
  useEffect(() => {
    if (exited) { document.title = '已退出 · CatchMoon Study'; return }
    document.title = (t.end ? clock(Math.max(0, t.end - now)) + ' · ' : '') + pages[page][0] + ' - CatchMoon Study'
    if (t.end && now >= t.end) completeTimer()
  }, [now, t, page, d.lengths, exited])

  if (exited) return <main className="exit-page">
    <section className="card exit-card">
      <div className="exit-art"><Scenery /></div>
      <h1>已退出 CatchMoon Study</h1>
      {failed ? <p role="alert" className="error">当前更改未保存，请返回并{blocked?.raw != null ? '导出原始数据' : '导出备份'}。</p> :
        <p>学习记录已保存在当前浏览器。<br/>可以关闭此页面，或随时回来继续学习。</p>}
      <button className="primary" onClick={resume} autoFocus>继续学习<ArrowRight size={17}/></button>
    </section>
  </main>

  return <AppContext.Provider value={{ d, today, now, checkDays, page, update, navigate, show, toast, startPlan, check, reminders, dailyTime: daily.time, exit, failed, rawBackup: blocked?.raw ?? null }}>
    {menu && <button aria-label="关闭导航" className="shade" onClick={() => setMenu(false)} />}
    <aside className={menu ? 'open' : ''}>
      <button className="brand" onClick={() => navigate('overview')} aria-label="CatchMoon Study 首页"><Sketch name="palette" /><strong>CatchMoon<small>Study</small></strong></button>
      <nav>{(Object.keys(pages) as Page[]).map(to => {
        const [label, Icon] = pages[to]
        return <button key={to} className={'nav-item' + (page === to ? ' selected' : '')} title={label} aria-label={label} aria-current={page === to ? 'page' : undefined} onClick={() => navigate(to)}>
          <Icon /><span>{label}</span>{to === 'focus' && active && <small>{clock(t.end ? Math.max(0, t.end - now) : t.remaining)}</small>}
        </button>
      })}</nav>
      <div className="side-bottom">
        {d.demo && <button className="nav-item demo" title="清除示例数据" aria-label="清除示例数据" onClick={() => show({ kind: 'clear' })}><Database /><span>清除示例数据</span></button>}
        <button className="nav-item" title="设置" aria-label="设置" onClick={() => show({ kind: 'settings' })}><Settings /><span>设置</span></button>
        <button className="profile" aria-label="个人设置" onClick={() => show({ kind: 'settings' })}><img src="/ena.webp" alt="" /><span><strong>{d.name}</strong><small>{+d.exam.slice(0, 4) + 1} 考研</small></span><ChevronsUpDown size={16}/></button>
      </div>
    </aside>
    <main><div className="wrap">
      <header>
        <button className="icon mobile-menu" aria-label="展开导航" onClick={() => setMenu(true)}><Menu /></button>
        <div className="page-heading">
          <h1>{page === 'overview' ? <><span>{greeting}，{d.name}</span><Sketch name="ribbon" /></> : <><PageIcon/>{pages[page][0]}</>}</h1>
          <button className="date-link" onClick={() => navigate('calendar')}><CalendarDays size={14} /><span>{fmt(today)}</span><span>{fmt(today, false)}</span>星期{weekday(today)}</button>
        </div>
        <div className="header-tools">
          <button className="icon theme" title={d.dark ? '浅色模式' : '深色模式'} aria-label={d.dark ? '浅色模式' : '深色模式'} onClick={() => update({ dark: !d.dark })}><Sketch name={d.dark ? 'sun' : 'moon'} /></button>
          <button className="icon bell" aria-label="学习提醒" title={`学习提醒（${reminders.length} 项）`} aria-haspopup="dialog" onClick={() => show({ kind: 'reminders' })}><Sketch name="bell" />{reminders.length > 0 && <i/>}</button>
          <div className="quick-menu">
            <button className="primary quick" aria-label="快速添加" aria-expanded={quick} onClick={() => setQuick(!quick)}><Plus size={19} /><span>快速添加</span><ChevronDown size={14}/></button>
            {quick && <><button className="dismiss" aria-label="收起菜单" onClick={() => setQuick(false)}/><div className="dropdown">
              <button onClick={() => { setQuick(false); show({ kind: 'plan' }) }}><ListPlus />添加计划</button>
              <button onClick={() => { setQuick(false); show({ kind: 'log' }) }}><ClockPlus />记录学习时长</button>
              <button onClick={() => { setQuick(false); show({ kind: 'mistake' }) }}><BookPlus />添加错题</button>
            </div></>}
          </div>
          <span className="divider" />
          <button className="exit-button" title="退出 CatchMoon Study" aria-haspopup="dialog" onClick={() => show({ kind: 'exit' })}><LogOut size={18}/>退出</button>
        </div>
      </header>
      {failed && <div role="alert" className="alert"><CircleAlert size={18}/>{blocked?.raw != null
        ? '本地数据校验失败，原始记录未覆盖。当前更改无法保存，请在设置中导出原始数据，修复后再导入。'
        : '本地存储不可用，当前更改无法保存，请先在设置中导出备份。'}</div>}
      {daily.banner && <div className="daily-banner">
        <Sketch name="bell" />
        <div role="status"><strong>{daily.banner.title}</strong><p>{daily.banner.message}</p></div>
        <button className="link" onClick={() => {
          daily.dismiss()
          if (page === 'plans') setViewKey(key => key + 1)
          navigate('plans')
        }}>查看今日计划</button>
        <button className="icon" aria-label="关闭每日提醒" onClick={daily.dismiss}><X /></button>
      </div>}
      {active && page !== 'focus' && page !== 'overview' && <button className="timer-strip" onClick={() => navigate('focus')}><Timer size={16}/>{modes[t.mode]}{t.end ? '中' : '已暂停'} · {clock(t.end ? Math.max(0, t.end - now) : t.remaining)}<span>{linkedPlan ? planTitle(linkedPlan) : t.label}</span></button>}
      <View key={viewKey} />
    </div></main>
    {popup && <Dialog key={popup.kind} popup={popup} />}
    {notice && <div className="toast" role="status">{notice}<button aria-label="关闭提示" onClick={() => setNotice('')}><X size={15}/></button></div>}
  </AppContext.Provider>
}

createRoot(document.getElementById('root')!).render(<App />)
