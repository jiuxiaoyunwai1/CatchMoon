import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { ChevronRight, CircleCheckBig, Download, LogOut, Trash2, Upload, X } from 'lucide-react'
import { downloadCalendar, saveDailyTime, validTime } from './daily'
import { Sketch } from './Sketch'
import { clearSamples, DuplicateIdError, freshTimer, modes, parseBackup, subjects, uid, validLinkUrl, type PlanLink } from './model'
import { pages, SubjectSelect, useApp, type DataChange, type Popup } from './ui'

function Field({ title, children }: { title: string; children: ReactNode }) {
  return <label className="field"><span>{title}</span>{children}</label>
}
const labels = { plan: '计划', log: '学习记录', mistake: '错题' }
const reminderColors = { plans: 'blue', checkin: 'orange', review: 'purple' }

export function Dialog({ popup: p }: { popup: Popup }) {
  const { d, show, update, toast, today, reminders, dailyTime, navigate, exit, failed, rawBackup } = useApp()
  const [time, setTime] = useState(dailyTime || '08:00')
  const ref = useRef<HTMLDialogElement>(null)
  const input = useRef<HTMLInputElement>(null)
  const [error, setError] = useState('')
  const close = () => show(null)
  const save = (change: DataChange, message = '已保存') => { update(change); close(); toast(message) }
  useEffect(() => {
    const el = ref.current!
    el.showModal()
    const overflow = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    return () => { el.close(); document.body.style.overflow = overflow }
  }, [])

  function remove() {
    if (!('item' in p) || !p.item) return
    const { kind, item: { id } } = p
    const run = () => {
      // 确认期间计时可能已结束，或其他标签页已暂停、更新记录。
      update(current => {
        if (kind === 'log') return { logs: current.logs.filter(l => l.id !== id) }
        if (kind === 'mistake') return { mistakes: current.mistakes.filter(m => m.id !== id) }
        const { timer } = current
        return {
          plans: current.plans.filter(q => q.id !== id),
          timer: timer.plan === id ? { ...timer, plan: '', label: '' } : timer,
        }
      })
      toast('已删除')
    }
    show({ kind: 'confirm', title: `删除${labels[kind]}？`, message: '删除后将无法恢复。', action: '删除', danger: true, run })
  }
  function exportData() {
    const url = URL.createObjectURL(new Blob([rawBackup ?? JSON.stringify(d, null, 2)], { type: 'application/json' }))
    const a = document.createElement('a')
    a.href = url; a.download = `CatchMoon-${rawBackup === null ? '' : '原始数据-'}${today}.json`; a.click()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  }
  async function importData(file?: File) {
    if (!file) return
    try {
      if (file.size > 10 * 1024 * 1024) throw Error()
      const data = parseBackup(await file.text())
      show({ kind: 'confirm', title: '恢复备份？', message: `备份中有 ${data.plans.length} 个计划、${data.logs.length} 条学习记录、${data.mistakes.length} 道错题。恢复后会覆盖本机现有数据。`, action: '确认恢复', danger: true, run: () => save(data, '备份已恢复') })
    } catch (err) {
      setError(err instanceof DuplicateIdError ? `无法读取备份：${err.message}。本机数据未更改。` : '无法读取备份，请选择 CatchMoon Study 导出的有效 JSON 文件（10 MB 以内）。')
    }
    if (input.current) input.current.value = ''
  }
  function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    const f = new FormData(e.currentTarget)
    const get = (k: string) => String(f.get(k) ?? '').trim()
    if (p.kind === 'daily') {
      const enabled = f.has('daily')
      if (enabled && !validTime(time)) return setError('请选择提醒时间')
      try { saveDailyTime(enabled ? time : '') }
      catch { return setError('无法保存提醒，请检查浏览器的本地存储权限和可用空间。') }
      close()
      toast(enabled ? `已开启每天 ${time} 的站内提醒` : '已关闭每日站内提醒')
      return
    }
    if (p.kind === 'exit') return exit()
    if (p.kind === 'confirm') { close(); p.run(); return }
    if (p.kind === 'clear') { save(clearSamples, '已清除示例数据'); return }
    if (p.kind === 'settings' || p.kind === 'exam') {
      const name = p.kind === 'settings' ? get('name') : d.name
      if (!name) return setError('请输入昵称')
      save({ name, exam: get('exam'), estimated: get('exam') === d.exam && d.estimated })
    }
    if (p.kind === 'timer') {
      const lengths = modes.map((_, i) => +get('minutes' + i))
      const t = d.timer
      if (t.end || t.remaining < d.lengths[t.mode] * 60000) return setError('请先完成或重置当前计时。')
      save({ lengths, timer: freshTimer(lengths[t.mode], t.mode, t.plan ? t.subject : +get('subject'), t.plan, t.label) })
    }
    if (p.kind === 'topic') {
      const done = +get('done'), total = +get('total')
      if (done > total) return setError('已完成单元不能超过总单元数')
      save({ topics: d.topics.map((g, i) => i !== p.subject ? g : g.map((t, j) => j === p.index ? { done, total } : t)) })
    }
    if (p.kind === 'plan' || p.kind === 'mistake' || p.kind === 'log') {
      const entry = { id: p.item?.id ?? uid(), subject: +get('subject'), title: get('title'), date: get('date') }
      if (!entry.title) return setError('请填写内容，不能只输入空格')
      if (p.kind === 'plan') {
        const rawLinks = get('links')
        const parsedLinks: PlanLink[] = []
        if (rawLinks) {
          for (const line of rawLinks.split(/\r?\n/).map(s => s.trim()).filter(Boolean)) {
            const match = line.match(/^(.*?)\s+(https?:\/\/\S+)$/)
            const url = match ? match[2] : line
            if (!validLinkUrl(url)) return setError(`链接格式无效：${line}`)
            const label = (match ? match[1].trim() : '') || new URL(url).hostname.replace(/^www\./, '')
            parsedLinks.push({ label: label.slice(0, 80), url })
          }
          if (parsedLinks.length > 20) return setError('每项计划最多添加 20 个链接')
        }
        const plan = { ...entry, done: p.item?.done ?? false, minutes: +get('minutes'), ...(parsedLinks.length ? { links: parsedLinks } : {}) }
        save({ plans: p.item ? d.plans.map(q => q.id === plan.id ? plan : q) : [plan, ...d.plans],
          ...(d.timer.plan === plan.id ? { timer: { ...d.timer, label: plan.title, subject: plan.subject } } : {}) }, p.item ? '计划已更新' : '计划已添加')
      }
      if (p.kind === 'log') {
        const log = { ...entry, minutes: +get('minutes'), focused: p.item?.focused ?? false }
        save({ logs: p.item ? d.logs.map(l => l.id === log.id ? log : l) : [...d.logs, log] }, '学习时长已记录')
      }
      if (p.kind === 'mistake') {
        const mistake = { ...entry, reason: get('reason'), solution: get('solution'), mastered: p.item?.mastered ?? false }
        save({ mistakes: p.item ? d.mistakes.map(m => m.id === mistake.id ? mistake : m) : [mistake, ...d.mistakes] }, '错题已保存')
      }
    }
  }

  let title = '', action = '保存', content: ReactNode, danger = false
  if (p.kind === 'plan' || p.kind === 'mistake' || p.kind === 'log') {
    title = (p.item ? '编辑' : '添加') + labels[p.kind]
    content = <>
      {p.kind === 'mistake' ? <Field title="题目"><textarea autoFocus name="title" required maxLength={5000} rows={3} placeholder="输入题目或需要复习的知识点" defaultValue={p.item?.title}/></Field> :
        <Field title={p.kind === 'plan' ? '计划名称' : '学习内容'}><input autoFocus name="title" required maxLength={100} placeholder="例如：复习二叉树的遍历" defaultValue={p.item?.title}/></Field>}
      <div className="field-row"><Field title="科目"><SubjectSelect value={p.item?.subject ?? 0}/></Field>
        <Field title="日期"><input type="date" name="date" min="1900-01-01" max={p.kind === 'plan' ? '9998-12-31' : today} required defaultValue={p.item?.date ?? ('date' in p && p.date || today)}/></Field></div>
      {p.kind === 'mistake' ? <>
        <Field title="错因分析"><textarea name="reason" rows={2} maxLength={5000} placeholder="哪些地方容易出错？" defaultValue={p.item?.reason}/></Field>
        <Field title="正确解法与笔记"><textarea name="solution" rows={4} maxLength={5000} placeholder="记录解题思路和关键步骤" defaultValue={p.item?.solution}/></Field>
      </> : <><Field title={(p.kind === 'plan' ? '预计' : '实际') + '时长（分钟）'}><input type="number" name="minutes" min={1} max={1440} required defaultValue={p.item?.minutes ?? 30}/></Field>
        {p.kind === 'plan' && <>
          <Field title="关联网址（可选，每行“名称 网址”或直接填网址）">
            <textarea name="links" rows={2} maxLength={4000} placeholder={'例如：王道数据结构 https://www.bilibili.com/video/...'} defaultValue={p.item?.links?.map(l => `${l.label} ${l.url}`).join('\n') ?? ''}/>
          </Field>
          <p className="muted">完成计划仅更新任务状态。实际时长可用番茄钟计时，或在学习统计中手动记录。</p>
        </>}</>}
    </>
  } else if (p.kind === 'topic') {
    const t = d.topics[p.subject][p.index]
    title = '更新科目进度'
    content = <><p>{subjects[p.subject].name} · {subjects[p.subject].topics[p.index]}</p>
      <div className="field-row"><Field title="已完成单元"><input type="number" min={0} max={9999} required name="done" defaultValue={t.done}/></Field>
        <Field title="总单元数"><input type="number" min={1} max={9999} required name="total" defaultValue={t.total}/></Field></div>
      <p className="muted">可按章节、课程或习题组划分单元。科目进度按各部分已完成单元之和计算。</p></>
  } else if (p.kind === 'settings' || p.kind === 'exam') {
    title = p.kind === 'exam' ? '修改考试日期' : '个人设置'
    content = <>
      {p.kind === 'settings' && <Field title="昵称"><input required name="name" maxLength={16} defaultValue={d.name}/></Field>}
      <Field title="初试日期"><input type="date" min="1900-01-01" max="9998-12-31" required name="exam" defaultValue={d.exam}/></Field>
      <p className="muted">默认日期按 12 月第三个周六预估，请根据官方公告调整。考研年份按初试的次年显示。</p>
      {p.kind === 'settings' && <div className="backup"><h3>本地数据</h3><p className="muted">{rawBackup === null
        ? '记录只保存在当前浏览器。更换设备或清理浏览器数据前，请先导出备份。'
        : '本地数据未通过校验。请先导出原始数据留存，再导入修复后的文件或有效备份。'}</p>
        <div className="row"><button type="button" className="secondary" onClick={exportData}><Download size={16}/>{rawBackup === null ? '导出备份' : '导出原始数据'}</button><button type="button" className="secondary" onClick={() => input.current?.click()}><Upload size={16}/>导入备份</button></div>
        <input ref={input} hidden type="file" accept=".json,application/json" onChange={e => importData(e.target.files?.[0])}/>
        {d.demo && <button className="link" type="button" onClick={() => show({ kind: 'clear' })}>清除示例数据</button>}</div>}
    </>
  } else if (p.kind === 'timer') {
    title = '计时设置'
    content = <>{modes.map((m, i) => <Field key={i} title={m + '时长（分钟）'}><input type="number" name={'minutes' + i} min={1} max={180} required defaultValue={d.lengths[i]}/></Field>)}
      {d.timer.plan ? <p className="muted">当前关联计划：{d.timer.label}，科目随计划设置。</p> : <Field title="专注科目"><SubjectSelect value={d.timer.subject}/></Field>}
      {(d.timer.end > 0 || d.timer.remaining < d.lengths[d.timer.mode] * 60000) && <p className="muted">计时尚未结束，请先完成或重置后再修改。</p>}
    </>
  } else if (p.kind === 'reminders') {
    title = '学习提醒'
    content = <>
      <button type="button" className="daily-settings" onClick={() => show({ kind: 'daily' })}>
        <Sketch name="alarm" /><strong>每日学习提醒</strong><span>{dailyTime || '未开启'}</span><ChevronRight size={16}/>
      </button>
      {reminders.length ? <div className="reminders">{reminders.map(item => {
        const Icon = pages[item.page][1]
        return <button type="button" key={item.id} onClick={() => navigate(item.page)}>
          <span className={'subject-icon ' + reminderColors[item.kind]}><Icon /></span>
          <span><strong>{item.title}</strong><small>{item.message}</small></span><ChevronRight size={17}/>
        </button>
      })}</div> : <div className="nothing"><CircleCheckBig size={34}/>今天的学习事项都完成了</div>}
      <p className="muted">专注和休息结束时会在页面内提示。</p>
    </>
  } else if (p.kind === 'daily') {
    title = '每日学习提醒'
    content = <>
      <label className="daily-toggle"><input name="daily" type="checkbox" defaultChecked={!!dailyTime}/>开启每日站内提醒</label>
      <Field title="提醒时间（本机时间）"><input type="time" value={time} onChange={e => setTime(e.target.value)}/></Field>
      <p className="muted">每天提醒一次。错过时间后，当天打开或返回页面会补提醒。设置仅保存在当前浏览器。</p>
      <div className="backup">
        <h3>关掉网页后也想收到提醒？</h3>
        <p className="muted">把日历文件导入手机或电脑日历，确认已启用提醒。日历会按上面的时间每天提醒，之后需在日历中单独修改或取消。</p>
        <button type="button" className="secondary" disabled={!validTime(time)} onClick={() => downloadCalendar(time)}><Download size={16}/>导出日历提醒 (.ics)</button>
      </div>
    </>
  } else if (p.kind === 'exit') {
    title = '退出 CatchMoon Study？'; action = '确认退出'
    content = <>
      {d.timer.end > 0 && <p>当前{modes[d.timer.mode]}计时将暂停，回来后可以继续。</p>}
      {!failed && <p>学习记录会保留在当前浏览器中。</p>}
      {failed && <p role="alert" className="error">当前更改尚未保存，请先取消并在设置中{rawBackup === null ? '导出备份' : '导出原始数据'}。</p>}
    </>
  } else if (p.kind === 'clear') {
    title = '清除示例数据？'; danger = true; action = '确认清除'
    content = <p>将删除示例计划、学习记录、打卡、错题和示例进度。你新增的记录、在表单中编辑并保存的内容及个人设置都会保留。清除后无法撤销。</p>
  } else if (p.kind === 'confirm') {
    title = p.title; danger = !!p.danger; action = p.action || '确定'; content = <p>{p.message}</p>
  }
  return <dialog ref={ref} aria-labelledby="popup-title" onCancel={close} onClick={e => { if (e.target === ref.current) close() }}>
    <form onSubmit={submit}>
      <div className="panel-title"><h2 id="popup-title">{title}</h2><button className="icon" type="button" aria-label="关闭弹窗" onClick={close}><X size={20}/></button></div>
      {content}{error && <div className="error" role="alert">{error}</div>}
      {p.kind !== 'reminders' && <div className="form-actions">{'item' in p && p.item && <button className="delete" type="button" onClick={remove}><Trash2 size={15}/>删除</button>}
        <button type="button" className="secondary" onClick={close}>取消</button><button className={'primary' + (danger ? ' danger' : '')} type="submit">{p.kind === 'exit' && <LogOut size={16}/>}{action}</button>
      </div>}
    </form>
  </dialog>
}
