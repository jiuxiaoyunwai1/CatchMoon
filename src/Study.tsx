import { useMemo, useState } from 'react'
import { ArrowUpRight, CalendarCheck2, CalendarDays, Check, ChevronDown, ChevronLeft, ChevronRight, Clock3, Ellipsis, ExternalLink, Maximize2, Minimize2, Pause, Pencil, Play, Plus, RotateCcw, SlidersHorizontal, X } from 'lucide-react'
import { clock, daysBetween, duration, fmt, freshTimer, local, modes, percent, shift, streak, subjects, sum, weekday, type Plan } from './model'
import { Meter, Nothing, PanelTitle, SubjectIcon, SubjectSelect, SubjectTag, useApp } from './ui'
import { Sketch } from './Sketch'
import Scenery from './Scenery'
import { TodayPlans } from './TodayPlans'
import { planTitle } from './plan-title'
import { Chart, LogList } from './Records'

function Countdown() {
  const { today, d, show } = useApp()
  const days = daysBetween(today, d.exam)
  const year = +d.exam.slice(0, 4) + 1
  return <section className="countdown">
    <Scenery />
    <div className="count-content">
      <button className="count-label" onClick={() => show({ kind: 'exam' })} aria-label="修改考试日期">
        {days > 0 ? `距离 ${year} 考研还有` : `${year} 考研初试`} <Pencil size={14} />
      </button>
      <div className={'days' + (days < 1 ? ' exam-day' : '')}>{days > 0 ? <><b>{days}</b>天</> : days === 0 ? '今日开考' : '已结束'}</div>
      <div className="exam-date"><CalendarDays size={16} /><span>{d.estimated && '预计'}<span className="long-label">初试日期：</span>{fmt(d.exam)}</span></div>
    </div>
  </section>
}

function WeekTrend({ values, bars = false }: { values: number[]; bars?: boolean }) {
  const high = Math.max(1, ...values)
  const points = values.map(n => 33 - n * 28 / high)
  let line = `M4 ${points[0]}`
  points.slice(1).forEach((y, i) => { line += `C${9 + i * 10} ${points[i]} ${9 + i * 10} ${y} ${14 + i * 10} ${y}` })
  return <svg className="week-trend" viewBox="0 0 68 38" role="img" aria-label={bars ? '近七天专注次数趋势' : '近七天学习时长趋势'}>
    {bars ? points.map((y, i) => <rect key={i} x={i * 10 + 1} y={y} width="6" height={35 - y} rx="3" fill="currentColor" opacity={i === 6 ? 1 : .35 + i * .05}/>) : <>
      <defs><linearGradient id="trend-fill" x1="0" x2="0" y1="0" y2="1"><stop stopColor="currentColor" stopOpacity=".23"/><stop offset="1" stopColor="currentColor" stopOpacity="0"/></linearGradient></defs>
      <path d={line + 'V38H4Z'} fill="url(#trend-fill)"/>
      <path d={line} fill="none" stroke="currentColor" strokeWidth="2.3" strokeLinecap="round"/>
      <circle cx="64" cy={points[6]} r="3" fill="currentColor"/>
    </>}
  </svg>
}

function Metrics({ plans }: { plans: Plan[] }) {
  const { d, today, checkDays, navigate, check } = useApp()
  const week = useMemo(() => {
    const days = Array.from({ length: 7 }, (_, i) => shift(today, i - 6))
    const totals = days.map(() => ({ minutes: 0, count: 0 }))
    for (const log of d.logs) {
      const index = days.indexOf(log.date)
      if (index < 0) continue
      totals[index].minutes += log.minutes
      if (log.focused) totals[index].count++
    }
    return totals
  }, [d.logs, today])
  const { minutes, count } = week[6]
  const done = plans.filter(p => p.done).length
  const pct = percent(done, plans.length)
  const checked = checkDays.includes(today)
  return <div className="metrics">
    <button className="card metric blue" onClick={() => navigate('stats')}>
      <i><Sketch name="hourglass" /></i><span>今日学习时长<strong>{Math.floor(minutes / 60)}<em>小时</em>{minutes % 60}<em>分钟</em></strong></span>
      <WeekTrend values={week.map(day => day.minutes)}/>
    </button>
    <button className="card metric green" onClick={() => navigate('plans')}>
      <i><Sketch name="check" /></i><span>今日计划完成<strong>{done}<em className="fraction">/ {plans.length}</em></strong></span>
      <svg className="plan-ring" viewBox="0 0 52 52" aria-hidden="true">
        <circle cx="26" cy="26" r="22" fill="none" stroke="var(--pale)" strokeWidth="5"/>
        {pct > 0 && <circle cx="26" cy="26" r="22" fill="none" stroke="currentColor" strokeWidth="5" strokeLinecap="round" pathLength="100" strokeDasharray={`${pct} 100`} transform="rotate(-90 26 26)"/>}
        <text x="26" y="30" textAnchor="middle" fontSize="12" fontWeight="650" fill="var(--label)">{pct}%</text>
      </svg>
    </button>
    <button className="card metric purple" onClick={() => navigate('focus')}>
      <i><Sketch name="tomato" /></i><span>专注番茄数<strong>{count}<em>个</em></strong></span>
      <WeekTrend values={week.map(day => day.count)} bars/>
    </button>
    <div className="card metric orange">
      <button onClick={() => navigate('calendar')}><i><Sketch name="flame" /></i><span>连续打卡<strong>{streak(checkDays, today)}<em>天</em></strong></span></button>
      <button className={'stamp' + (checked ? ' checked' : '')} onClick={() => checked ? navigate('calendar') : check(today)}>{checked ? <Check size={14}/> : <CalendarCheck2 size={14}/>}{checked ? '已打卡' : '打卡'}</button>
    </div>
  </div>
}

function PlanList({ plans, full = false }: { plans: Plan[]; full?: boolean }) {
  const { d, update, startPlan, show } = useApp()
  if (!plans.length) return <Nothing>还没有计划，添加一个学习任务吧</Nothing>
  return <div className="tasks">{plans.map(p => {
    const label = planTitle(p)
    return <div className={'task' + (p.done ? ' complete' : '') + (p.links?.length ? ' has-links' : '')} key={p.id}>
      <button className="tick" role="checkbox" aria-checked={p.done} aria-label={label} onClick={() => update({ plans: d.plans.map(q => p.id === q.id ? { ...q, done: !q.done } : q) })}>
        <span>{p.done && <Check size={14} strokeWidth={3}/>}</span>
      </button>
      <div className="task-body">
        <button className="task-detail" onClick={() => show({ kind: 'plan', item: p })} title={label}><SubjectTag id={p.subject}/><span className="task-name">{label}</span></button>
        {!!p.links?.length && <div className="task-links">{p.links.map((link, i) => <a key={i} className="task-link" href={link.url} target="_blank" rel="noopener noreferrer" title={link.url}><ExternalLink size={12} /><span>{link.label}</span></a>)}</div>}
      </div>
      <span className="minutes"><Clock3 size={14}/>{p.minutes} 分钟</span>
      <button className="task-play" title="开始专注" aria-label={'专注：' + label} onClick={() => startPlan(p)}><Play size={11} fill="currentColor" /></button>
      {full && <button className="icon" aria-label={'编辑：' + label} onClick={() => show({ kind: 'plan', item: p })}><Ellipsis size={18} /></button>}
    </div>
  })}</div>
}

export function PlansPage() {
  const { d, today, show } = useApp()
  const [date, setDate] = useState(today)
  const [subject, setSubject] = useState(-1)
  const [filter, setFilter] = useState('全部')
  const plans = d.plans.filter(p => p.date === date)
  const start = shift(date, -(local(date).getDay() + 6) % 7)
  const done = plans.filter(p => p.done)
  const visible = plans.filter(p => (subject < 0 || subject === p.subject) && (filter === '全部' || p.done === (filter === '已完成')))
  return <div className="stack">
    <section className="card panel">
      <PanelTitle extra={<div className="row"><button className="secondary" onClick={() => setDate(today)}>今天</button><input aria-label="选择计划日期" type="date" min="1900-01-01" max="9998-12-31" value={date} onChange={e => e.target.value && e.target.validity.valid && setDate(e.target.value)} /></div>}>{fmt(date)} 星期{weekday(date)}</PanelTitle>
      <div className="week"><button aria-label="上一周" className="icon" disabled={shift(date, -7) < '1900-01-01'} onClick={() => setDate(shift(date, -7))}><ChevronLeft/></button>
        {Array.from({ length: 7 }, (_, i) => {
          const day = shift(start, i)
          return <button key={day} disabled={day < '1900-01-01' || day > '9998-12-31'} className={(day === date ? 'active' : '') + (day === today ? ' today' : '')} onClick={() => setDate(day)}>
            周{weekday(day)}<strong>{+day.slice(8)}</strong><i className={d.plans.some(p => p.date === day) ? 'dot' : ''}/>
          </button>
        })}<button aria-label="下一周" className="icon" disabled={shift(date, 7) > '9998-12-31'} onClick={() => setDate(shift(date, 7))}><ChevronRight/></button></div>
    </section>
    <section className="card panel plans-page">
      <PanelTitle count={`${done.length} / ${plans.length}`} extra={<button className="primary" onClick={() => show({ kind: 'plan', date })}><Plus size={17}/>添加计划</button>}>学习计划</PanelTitle>
      <div className="plan-info">预计学习 {duration(sum(plans.map(p => p.minutes)))} <span>完成 {percent(done.length, plans.length)}%</span></div>
      <Meter value={percent(done.length, plans.length)}/>
      <div className="toolbar"><div className="segments">{['全部', '待完成', '已完成'].map(s => <button key={s} className={s === filter ? 'active' : ''} onClick={() => setFilter(s)}>{s}</button>)}</div><SubjectSelect all value={subject} onChange={setSubject}/></div>
      <PlanList plans={visible} full />
    </section>
  </div>
}

function progress(group: { total: number; done: number }[]) {
  const total = sum(group.map(t => t.total)), done = sum(group.map(t => t.done))
  return { total, done, pct: percent(done, total) }
}

function SubjectSummary() {
  const { d, navigate } = useApp()
  return <section className="card panel subject-summary">
    <PanelTitle page="subjects"><Sketch name="books" />四科进度</PanelTitle>
    {subjects.map((s, i) => <button className={'subject-row ' + s.color} key={i} onClick={() => navigate('subjects')}>
      <SubjectIcon id={i}/><span>{s.name}</span><Meter value={progress(d.topics[i]).pct}/><strong>{progress(d.topics[i]).pct}%</strong>
    </button>)}
  </section>
}

export function SubjectsPage() {
  const { d, show } = useApp()
  const vocabMinutes = sum(d.logs.filter(l => l.subject === 1 && l.id.startsWith('vf-time-')).map(l => l.minutes))
  return <div className="equal-grid">{subjects.map((s, i) => {
    const { total, done, pct } = progress(d.topics[i])
    return <section key={i} className={'card panel subject-panel ' + s.color}>
      <PanelTitle extra={<b className="subject-percent">{pct}%</b>}><SubjectIcon id={i} />{s.name}</PanelTitle>
      <Meter value={pct}/><div className="plan-info">已完成 {done} / {total} 单元 <span>累计 {duration(sum(d.logs.filter(l => l.subject === i).map(l => l.minutes)))}</span></div>
      {d.topics[i].map((p, j) => <button key={j} className="topic" onClick={() => show({ kind: 'topic', subject: i, index: j })}>
        <span>{s.topics[j]}{i === 1 && j === 0 && vocabMinutes > 0 && <span className="vocab-time">刷词同步 · {duration(vocabMinutes)}</span>}</span><small>{p.done} / {p.total}</small><Pencil size={15}/>
      </button>)}
    </section>
  })}</div>
}

function Pomodoro({ full = false }: { full?: boolean }) {
  const { d, now, navigate, show, today, update } = useApp()
  const t = d.timer
  const remaining = t.end ? Math.max(0, t.end - now) : t.remaining
  const total = d.lengths[t.mode] * 60000
  const active = !!t.end || t.remaining !== total
  const fraction = remaining / total
  const reset = (mode: number) => {
    const run = () => update({ timer: freshTimer(d.lengths[mode], mode, t.subject, t.plan, t.label) })
    if (active) show({ kind: 'confirm', title: '重置计时？', message: '当前未完成的时间不会计入学习统计。', action: '重置', run })
    else run()
  }
  function toggle() {
    const time = Date.now()
    if (t.end && time >= t.end) return
    update({ timer: t.end ? { ...t, end: 0, remaining: t.end - time } : { ...t, end: time + t.remaining } })
  }
  const activePlan = d.plans.find(p => p.id === t.plan)
  return <section className={'card panel pomodoro' + (full ? ' full' : '')}>
    <PanelTitle extra={<div className="timer-tools">
      <button className="icon" aria-label="计时设置" title="计时设置" onClick={() => show({ kind: 'timer' })}><SlidersHorizontal /></button>
      <button className="icon" aria-label={full ? '返回概览' : '展开番茄钟'} title={full ? '返回概览' : '展开番茄钟'} onClick={() => navigate(full ? 'overview' : 'focus')}>{full ? <Minimize2/> : <Maximize2/>}</button>
    </div>}><Sketch name="alarm" />{full ? '专注空间' : '番茄钟'}</PanelTitle>
    <div className="segments mode-switch">{modes.map((m, i) => <button className={i === t.mode ? 'active' : ''} key={m} onClick={() => i !== t.mode && reset(i)}>{m}</button>)}</div>
    <div className="dial">
      {full && <img className="companion" src="/ena.webp" alt="" />}
      <svg viewBox="0 0 200 200" aria-hidden="true">
        <defs><linearGradient id="timer-color" x2=".9" y2=".65"><stop stopColor="var(--pencil)"/><stop offset="1" stopColor="var(--brand)"/></linearGradient></defs>
        <circle cx="100" cy="100" r="93" stroke="var(--track)" strokeWidth="9" fill="none"/>
        <circle cx="100" cy="100" r="93" fill="none" stroke="url(#timer-color)" strokeWidth="9" strokeLinecap="round" pathLength="100" strokeDasharray={`${fraction * 100} 100`} transform="rotate(-90 100 100)" />
        {Array.from({ length: 60 }, (_, i) => <path key={i} d={i % 5 ? 'M100 19v2' : 'M100 18v5'} transform={`rotate(${i * 6} 100 100)`} stroke="var(--tick)" strokeWidth="1.2" strokeLinecap="round"/>)}
        <circle cx="100" cy="7" r="4.6" fill="white" stroke="var(--brand)" strokeWidth="2.4" transform={`rotate(${fraction * 360} 100 100)`}/>
      </svg>
      <strong>{clock(remaining)}</strong>
      {!full && !active && !t.mode && !activePlan ? <label className="dial-subject">
        {subjects[t.subject].name}<ChevronDown size={13}/>
        <SubjectSelect value={t.subject} onChange={subject => update({ timer: { ...t, subject } })}/>
      </label> : <span>{t.end ? modes[t.mode] + '中' : active ? '已暂停' : t.mode ? modes[t.mode] : '专注时间'}</span>}
    </div>
    {(full || activePlan || active) && !t.mode && <div className="focus-target">
      {activePlan ? <><SubjectTag id={t.subject}/><span>{planTitle(activePlan)}</span>{!active && <button className="icon" aria-label="解除计划关联" onClick={() => update({ timer: { ...t, plan: '', label: '' } })}><X size={16}/></button>}</> : <><span>专注科目</span>{active ? <SubjectTag id={t.subject}/> : <SubjectSelect value={t.subject} onChange={subject => update({ timer: { ...t, subject } })}/>}</>}
    </div>}
    <div className="timer-actions"><button className="primary" onClick={toggle}>{t.end ? <Pause size={17} fill="currentColor"/> : <Play size={16} fill="currentColor"/>}{t.end ? '暂停' : active ? '继续' : '开始'}{t.mode ? '休息' : '专注'}</button><button className="reset" aria-label="重置计时" title="重置计时" onClick={() => reset(t.mode)}><RotateCcw size={18}/></button></div>
    {full && <p className="muted">今日完成 {d.logs.filter(l => l.date === today && l.focused).length} 个番茄 · 每完成一次专注自动记录时长</p>}
  </section>
}

export function FocusPage() {
  const { d, today, navigate } = useApp()
  const plans = d.plans.filter(p => p.date === today && !p.done)
  return <div className="equal-grid focus-page"><Pomodoro full/><div className="stack">
    <section className="card panel"><PanelTitle extra={<button className="link" onClick={() => navigate('plans')}>管理计划<ArrowUpRight size={16}/></button>}>待完成计划</PanelTitle><PlanList plans={plans}/></section>
    <section className="card panel"><PanelTitle>今日专注记录</PanelTitle><LogList logs={d.logs.filter(l => l.date === today && l.focused)}/></section>
  </div></div>
}

export function Overview() {
  const { d, today, show } = useApp()
  const plans = d.plans.filter(p => p.date === today)
  return <div className="stack overview">
    <Countdown />
    <Metrics plans={plans}/>
    <div className="dashboard-grid">
      <section className="card panel today-plans">
        <PanelTitle page="plans" count={`${plans.filter(p => p.done).length}/${plans.length}`}><Sketch name="plans" />今日计划</PanelTitle>
        <TodayPlans plans={plans}/>
        <button className="add-plan" onClick={() => show({ kind: 'plan' })}><Plus size={17}/>添加计划</button>
      </section>
      <Pomodoro/>
      <section className="card panel summary-chart"><PanelTitle page="stats"><Sketch name="stats" />近 7 天学习时长</PanelTitle><Chart days={7} /></section>
      <SubjectSummary/>
    </div>
  </div>
}
