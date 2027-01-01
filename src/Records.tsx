import { useState } from 'react'
import { Check, CheckCircle2, ChevronDown, ChevronLeft, ChevronRight, Clock3, Pencil, Plus, Search, Timer } from 'lucide-react'
import { dayKey, duration, fmt, local, percent, shift, streak, subjects, sum, weekday, type Log } from './model'
import { Meter, Nothing, PanelTitle, SubjectIcon, SubjectSelect, SubjectTag, useApp } from './ui'

export function Chart({ days, subject = -1 }: { days: number; subject?: number }) {
  const { today, d } = useApp()
  const [active, setActive] = useState(-1)
  const data = Array.from({ length: days }, (_, i) => {
    const date = shift(today, i + 1 - days)
    return { date, value: sum(d.logs.filter(l => l.date === date && (subject < 0 || l.subject === subject)).map(l => l.minutes)) }
  })
  const unit = Math.max(1, Math.ceil(Math.max(...data.map(p => p.value)) / 240))
  const id = 'area'
  const xy = data.map(({ value }, i) => ({ x: i * 600 / (days - 1), y: 160 - value / (unit * 1.5) }))
  let line = `M0 ${xy[0].y}`
  xy.slice(1).forEach(({ x, y }, i) => {
    const prev = xy[i], step = (x - prev.x) * .42
    line += `C${prev.x + step} ${prev.y} ${x - step} ${y} ${x} ${y}`
  })
  return <div className="chart" onMouseLeave={() => setActive(-1)}>
    {[0, 1, 2, 3, 4].map(i => <span key={i} className="grid-line" style={{ bottom: i * 25 + '%' }}><span>{i * unit}h</span></span>)}
    <svg viewBox="0 0 600 160" preserveAspectRatio="none" aria-hidden="true">
      <defs><linearGradient id={id} x2="0" y2="1"><stop stopColor="var(--brand)" stopOpacity=".28"/><stop offset="1" stopColor="var(--pencil)" stopOpacity=".02"/></linearGradient></defs>
      <path d={line + 'V160H0Z'} fill={`url(#${id})`}/>
      <path d={line} stroke="var(--brand)" vectorEffect="non-scaling-stroke" strokeWidth="2.75" fill="none"/>
    </svg>
    {data.map(({ date, value }, i) => {
      const show = days === 7 || i % 5 === 0 && i < days - 4 || i === days - 1
      return <button aria-label={fmt(date) + ' ' + duration(value)} key={i} className={'point' + (active === i ? ' active' : '')} onFocus={() => setActive(i)} onBlur={() => setActive(-1)} onMouseEnter={() => setActive(i)} onClick={() => setActive(i)} style={{ left: xy[i].x / 6 + '%', width: 100 / (days - 1) + '%' }}>
        {show && <span>{days === 7 ? '周' + weekday(date) : date.slice(5).replace('-', '/')}</span>}
        {(days === 7 || active === i) && <i style={{ top: xy[i].y / 1.6 + '%' }}>{active === i && <b style={{ transform: `translateX(${(i / (days - 1)) * -100}%)` }}>{fmt(date, false)} · {duration(value)}</b>}</i>}
      </button>
    })}
  </div>
}

export function LogList({ logs }: { logs: Log[] }) {
  const { show, today } = useApp()
  const [count, setCount] = useState(10)
  if (!logs.length) return <Nothing>暂无学习记录</Nothing>
  const sorted = [...logs].reverse().sort((a, b) => b.date.localeCompare(a.date))
  return <div className="log-list">{sorted.slice(0, count).map(l => <button key={l.id} className="log" onClick={() => show({ kind: 'log', item: l })}>
    <SubjectTag id={l.subject}/><span>{l.title}<small>{l.date === today ? '今天' : fmt(l.date)} · {l.focused ? '番茄专注' : l.id.startsWith('vf-time-') ? '刷词同步' : '手动记录'}</small></span>
    {l.focused ? <Timer size={15}/> : <Clock3 size={15}/>} {duration(l.minutes)}<Pencil size={14}/>
  </button>)}{sorted.length > count && <button className="link more" onClick={() => setCount(count + 20)}>更多记录 <ChevronDown size={15}/></button>}</div>
}

export function StatsPage() {
  const { d, today, show } = useApp()
  const [days, setDays] = useState(7)
  const [subject, setSubject] = useState(-1)
  const range = d.logs.filter(l => l.date <= today && l.date >= shift(today, 1 - days))
  const logs = range.filter(l => subject < 0 || l.subject === subject)
  const minutes = sum(logs.map(l => l.minutes))
  return <div className="stack">
    <div className="toolbar"><div className="segments">{[7, 30].map(n => <button key={n} onClick={() => setDays(n)} className={days === n ? 'active' : ''}>近 {n} 天</button>)}</div>
      <SubjectSelect all value={subject} onChange={setSubject}/><button className="primary end" onClick={() => show({ kind: 'log' })}><Plus size={17}/>记录学习时长</button></div>
    <section className="card panel stats-chart"><div className="summary-numbers">
      <div>累计学习<strong>{duration(minutes)}</strong></div><div>日均学习<strong>{duration(Math.round(minutes / days))}</strong></div><div>完成番茄<strong>{logs.filter(l => l.focused).length} 个</strong></div>
    </div><Chart days={days} subject={subject}/></section>
    <div className="equal-grid">
      <section className="card panel distribution"><PanelTitle>全科学习占比</PanelTitle>{subjects.map((s, i) => {
        const time = sum(range.filter(l => l.subject === i).map(l => l.minutes))
        const ratio = percent(time, sum(range.map(l => l.minutes)))
        return <div key={i} className={s.color}><div className="subject-row"><SubjectIcon id={i}/>{s.name}<span>{duration(time)}</span><strong>{ratio}%</strong></div><Meter value={ratio}/></div>
      })}</section>
      <section className="card panel"><PanelTitle count={String(logs.length)}>学习记录</PanelTitle><LogList logs={logs}/></section>
    </div>
  </div>
}

export function CalendarPage() {
  const { today, d, check, checkDays, show } = useApp()
  const [date, setDate] = useState(today)
  const month = date.slice(0, 7)
  const first = month + '-01'
  const start = shift(first, -(local(first).getDay() + 6) % 7)
  const offsetMonth = (n: number) => {
    const day = local(first)
    day.setMonth(day.getMonth() + n)
    if (day.getFullYear() >= 1900 && day.getFullYear() < 9999) setDate(dayKey(day))
  }
  const checked = checkDays.includes(date)
  const logs = d.logs.filter(l => l.date === date)
  const plans = d.plans.filter(p => p.date === date)
  return <div className="stack">
    <section className="card panel summary-numbers">
      <div>连续打卡<strong>{streak(checkDays, today)} 天</strong></div><div>本月打卡<strong>{checkDays.filter(k => k.startsWith(month)).length} 天</strong></div><div>累计打卡<strong>{checkDays.length} 天</strong></div>
    </section>
    <div className="dashboard-grid calendar-page">
      <section className="card panel"><PanelTitle extra={<div className="row"><button className="icon" aria-label="上个月" onClick={() => offsetMonth(-1)}><ChevronLeft/></button><button className="secondary" onClick={() => setDate(today)}>今天</button><button className="icon" aria-label="下个月" onClick={() => offsetMonth(1)}><ChevronRight/></button></div>}>{month.slice(0, 4)}年{+month.slice(5)}月</PanelTitle>
        <div className="calendar">{Array.from('一二三四五六日', w => <span key={w}>周{w}</span>)}
          {Array.from({ length: 42 }, (_, i) => {
            const key = shift(start, i)
            const marked = checkDays.includes(key)
            return <button key={key} aria-label={key + (marked ? ' 已打卡' : '')} aria-pressed={date === key} className={[date === key && 'active', !key.startsWith(month) && 'outside', key === today && 'today', marked && 'marked'].filter(Boolean).join(' ')} onClick={() => setDate(key)}>{+key.slice(8)}<small>{marked ? <Check size={14} strokeWidth={3}/> : key === today ? '今天' : ''}</small></button>
          })}
        </div>
      </section>
      <section className="card panel daily-report">
        <PanelTitle>{fmt(date, false)} 星期{weekday(date)}</PanelTitle>
        <div className="plan-info">学习时长 <strong>{duration(sum(logs.map(l => l.minutes)))}</strong></div>
        <div className="plan-info">完成计划 <strong>{plans.filter(p => p.done).length} / {plans.length}</strong></div>
        <button className={checked ? 'secondary' : 'primary'} disabled={date > today} onClick={() => check(date)}>{checked ? <><CheckCircle2 size={17}/>已打卡 · 取消打卡</> : date === today ? '今日打卡' : date < today ? '补打卡' : '还未到这一天'}</button>
        <PanelTitle extra={date <= today && <button className="link" onClick={() => show({ kind: 'log', date })}><Plus size={16}/>添加记录</button>}>学习记录</PanelTitle>
        <LogList logs={logs}/>
      </section>
    </div>
  </div>
}

export function MistakesPage() {
  const { d, show, update } = useApp()
  const [query, setQuery] = useState('')
  const [filter, setFilter] = useState('全部')
  const [subject, setSubject] = useState(-1)
  const [open, setOpen] = useState('')
  const visible = d.mistakes.filter(m => (subject < 0 || m.subject === subject) && (filter === '全部' || (filter === '已掌握') === m.mastered) &&
    [m.title, m.solution, m.reason].join(' ').toLowerCase().includes(query.trim().toLowerCase()))
  return <div className="stack">
    <div className="toolbar"><div className="segments">{['全部', '待复习', '已掌握'].map(s => <button key={s} className={filter === s ? 'active' : ''} onClick={() => setFilter(s)}>{s}</button>)}</div>
      <SubjectSelect all value={subject} onChange={setSubject}/><button className="primary end" onClick={() => show({ kind: 'mistake' })}><Plus size={17}/>添加错题</button></div>
    <div className="card panel mistakes">
      <PanelTitle count={String(visible.length)} extra={<label className="search"><Search size={17}/><input aria-label="搜索错题" type="search" placeholder="搜索题目、错因或解析" value={query} onChange={e => setQuery(e.target.value)}/></label>}>错题列表</PanelTitle>
      {!visible.length && <Nothing>{query || subject !== -1 || filter !== '全部' ? '没有找到符合条件的错题' : '还没有错题，记录一道开始复习吧'}</Nothing>}
      {visible.map(m => <article key={m.id}>
        <button className="question" aria-expanded={m.id === open} onClick={() => setOpen(open === m.id ? '' : m.id)}><SubjectTag id={m.subject}/><strong>{m.title}</strong><small>{fmt(m.date)}</small><span className={'status ' + (m.mastered ? 'green' : 'orange')}>{m.mastered ? '已掌握' : '待复习'}</span><ChevronDown size={18}/></button>
        {open === m.id && <div className="solution">
          <h3>题目</h3><p>{m.title}</p><h3>错因分析</h3><p>{m.reason || '暂未填写'}</p><h3>正确解法与笔记</h3><p>{m.solution || '暂未填写'}</p>
          <div className="row"><button className="secondary" onClick={() => show({ kind: 'mistake', item: m })}><Pencil size={15}/>编辑错题</button>
            <button className="primary" onClick={() => update({ mistakes: d.mistakes.map(item => item.id === m.id ? { ...m, mastered: !m.mastered } : item) })}><Check size={16}/>{m.mastered ? '标为待复习' : '标为已掌握'}</button></div>
        </div>}
      </article>)}
    </div>
  </div>
}
