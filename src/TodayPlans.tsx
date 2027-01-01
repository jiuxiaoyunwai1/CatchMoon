import { useId, useState } from 'react'
import { Check, ChevronDown, ExternalLink, Pencil, Play } from 'lucide-react'
import { subjects, type Plan } from './model'
import { planHeading, planTitle } from './plan-title'
import { Nothing, useApp } from './ui'

const artwork = ['math', 'english', 'politics', 'computer']

function TodayPlan({ plan, featured, pair }: {plan: Plan; featured: boolean; pair: boolean}) {
  const { d, update, startPlan, show } = useApp()
  const [open, setOpen] = useState(pair)
  const panel = useId()
  const subject = subjects[plan.subject]
  const { course, title } = planHeading(plan)
  const links = plan.links ?? []
  const label = planTitle(plan)
  const resourceLabel = links.every(link => /P\s*\d/i.test(link.label) && !/洛谷|题库/.test(link.label))
    ? links.length + ' 节课' : links.length + ' 个链接'
  const edit = () => show({ kind: 'plan', item: plan })
  const tick = <button className="tick" role="checkbox" aria-checked={plan.done} aria-label={label}
    onClick={() => update({ plans: d.plans.map(p => p.id === plan.id ? { ...p, done: !p.done } : p) })}>
    <span>{plan.done && <Check size={14} strokeWidth={3}/>}</span>
  </button>
  const start = <button className="plan-start" aria-label={'专注：' + label} onClick={() => startPlan(plan)}>
    <Play size={13} fill="currentColor" />专注 · {plan.minutes} 分钟
  </button>
  const toggle = { 'aria-controls': panel, 'aria-expanded': open, onClick: () => setOpen(!open) }
  const details = <div className="plan-resources" id={panel} hidden={!open}>
    {links.map((link, i) => <a className="task-link" key={i} href={link.url} target="_blank" rel="noopener noreferrer">
      <ExternalLink size={13}/><span>{link.label}</span>
    </a>)}
    {!featured && <div className="compact-tools">{start}
      <button className="plan-edit" onClick={edit}><Pencil size={14}/>编辑计划</button>
    </div>}
  </div>
  return <div className={'task day-plan ' + subject.color + (featured ? ' featured' : ' compact') + (plan.done ? ' complete' : '')}>
    {featured ? <>
      <div className="plan-kicker">{tick}<span>{course || '当前计划'}</span><strong>{subject.short}</strong></div>
      <div className="plan-summary">
        <img src={'/icons/plan-' + artwork[plan.subject] + '.svg'} className="plan-art" alt="" />
        <button className="plan-heading" title="编辑计划" onClick={edit}>{title}</button>
        <div className="plan-actions">{start}
          {!!links.length && <button className="plan-fold" {...toggle}>{resourceLabel}<ChevronDown size={15}/></button>}
        </div>
      </div>
    </> : <div className="plan-row">{tick}
      <button {...toggle} className="plan-expand">
        <span>{course && course + ' · '}{title}</span><small>{plan.minutes} 分钟</small><ChevronDown size={15}/>
      </button>
    </div>}
    {details}
  </div>
}

export function TodayPlans({ plans }: {plans: Plan[]}) {
  const { d } = useApp()
  if (!plans.length) return <Nothing>还没有计划，添加一个学习任务吧</Nothing>
  const pair = plans.length === 2
  const current = plans.find(p => !p.done && p.id === d.timer.plan) ?? plans.find(p => !p.done)
  const rest = plans.filter(p => p !== current)
  if (plans.length > 5) rest.sort((a, b) => Number(a.done) - Number(b.done))
  const visible = pair ? plans : current ? [current, ...rest] : rest
  return <div className="tasks">{visible.slice(0, 5).map(plan =>
    <TodayPlan key={plan.id + (pair ? ':pair' : current === plan ? ':card' : ':row')} plan={plan} featured={pair || current === plan} pair={pair} />
  )}</div>
}
