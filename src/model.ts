export const subjects = [
  { name: '数学二', short: '数学二', color: 'blue', topics: ['高等数学', '线性代数'], target: [12, 6] },
  { name: '英语二', short: '英语二', color: 'purple', topics: ['词汇', '阅读理解', '完形填空', '翻译与写作'], target: [30, 20, 10, 10] },
  { name: '政治', short: '政治', color: 'orange', topics: ['马克思主义基本原理', '毛泽东思想和中国特色社会主义理论体系概论', '中国近现代史纲要', '思想道德与法治', '习近平新时代中国特色社会主义思想概论', '形势与政策'], target: [8, 8, 10, 6, 8, 5] },
  { name: '计算机 408', short: '408', color: 'green', topics: ['数据结构', '计算机组成原理', '操作系统', '计算机网络'], target: [8, 7, 6, 6] },
]
export const modes = ['专注', '短休息', '长休息']
export const pad = (n: number) => String(n).padStart(2, '0')
export const dayKey = (d = new Date()) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
export const local = (date: string) => new Date(date + 'T12:00:00')
export function shift(date: string, days: number) {
  const d = local(date)
  d.setDate(d.getDate() + days)
  return dayKey(d)
}
export const daysBetween = (start: string, end: string) => (Date.parse(end) - Date.parse(start)) / 86400000
export const weekday = (date: string) => '日一二三四五六'[local(date).getDay()]
export const fmt = (date: string, year = true) => `${year ? date.slice(0, 4) + '年' : ''}${+date.slice(5, 7)}月${+date.slice(8)}日`
export const clock = (ms: number) => `${pad(Math.floor(Math.ceil(ms / 1000) / 60))}:${pad(Math.ceil(ms / 1000) % 60)}`
export const duration = (m: number) => (m >= 60 ? Math.floor(m / 60) + '小时' : '') + (m % 60 || !m ? m % 60 + '分钟' : '')
export const uid = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 10)
export const sum = (ns: number[]) => ns.reduce((a, b) => a + b, 0)
export const percent = (n: number, total: number) => total ? Math.round(n / total * 100) : 0
export function streak(days: string[], today: string) {
  const set = new Set(days)
  let day = set.has(today) ? today : shift(today, -1)
  let n = 0
  while (set.has(day)) { n++; day = shift(day, -1) }
  return n
}

interface Entry { id: string; subject: number; date: string; title: string; sample?: boolean }
export interface PlanLink { label: string; url: string }
export interface Plan extends Entry { minutes: number; done: boolean; links?: PlanLink[] }
export interface Log extends Entry { minutes: number; focused: boolean }
export interface Mistake extends Entry { reason: string; solution: string; mastered: boolean }
export interface Topic { total: number; done: number; sample?: boolean }
export interface Timer { mode: number; remaining: number; end: number; subject: number; plan: string; label: string }
export interface Data {
  version: 1; name: string; exam: string; dark: boolean; estimated: boolean
  plans: Plan[]; logs: Log[]; mistakes: Mistake[]; topics: Topic[][]; checkins: string[]; examples: string[]
  lengths: number[]; timer: Timer; demo: boolean
}
export function validLinkUrl(url: unknown): url is string {
  if (typeof url !== 'string' || url.length < 8 || url.length > 2048 || /[\s\x00-\x1f\x7f]/.test(url)) return false
  try {
    const parsed = new URL(url)
    return (parsed.protocol === 'https:' || parsed.protocol === 'http:') && !!parsed.hostname
  } catch { return false }
}
export const storageKey = 'yantu.22408.v1'
export const freshTimer = (minutes: number, mode = 0, subject = 0, plan = '', label = ''): Timer =>
  ({ mode, subject, plan, label, remaining: minutes * 60000, end: 0 })

export function finishTimer(d: Data): Data {
  const t = d.timer
  const next = t.mode ? 0 : 1
  const timer = freshTimer(d.lengths[next], next, t.subject, t.plan, t.label)
  if (t.mode) return { ...d, timer }
  const log = { id: 'focus-' + t.end, date: dayKey(new Date(t.end)), minutes: d.lengths[t.mode], title: t.label || '番茄专注', subject: t.subject, focused: true }
  return { ...d, timer, logs: [...d.logs.filter(l => l.id !== log.id), log] }
}

function examDate(today: string) {
  for (let year = +today.slice(0, 4); ; year++) {
    const first = `${year}-12-15`
    const thirdSat = shift(first, 6 - local(first).getDay())
    if (thirdSat >= today) return thirdSat
  }
}

export function initial(today = dayKey()): Data {
  const plans: Plan[] = [
    ['高数强化 · 定积分的应用', 0, 90], ['背诵核心词汇 100 个', 1, 30], ['数据结构 · 二叉树与遍历', 3, 60], ['精读英语二真题阅读 2 篇', 1, 45], ['马原 · 唯物辩证法', 2, 30],
  ].map(([title, subject, minutes], i) => ({ id: uid(), date: today, title: String(title), subject: +subject, minutes: +minutes, done: i < 2, sample: true }))
  const logs: Log[] = []
  const add = (date: string, subject: number, minutes: number, focused: boolean, title: string) => logs.push({ date, subject, minutes, focused, title, id: uid(), sample: true })
  const examples: string[] = []
  ;[240, 330, 200, 410, 295, 450, 320, 380, 275, 395, 440, 310, 365].forEach((minutes, i) => {
    const date = shift(today, i - 13)
    if (i >= 6 || i === 2 || i === 3) examples.push(date)
    for (let s = 0; s < 4; s++) add(date, s, Math.floor(minutes / 4) + (s ? 0 : minutes % 4), false, subjects[s].topics[0] + '复习')
  })
  for (let i = 0; i < 6; i++) add(today, i < 3 ? 0 : 3, 25, true, plans[i < 3 ? 0 : 2].title)
  add(today, 1, 30, false, plans[1].title)
  add(today, 0, 30, false, '整理高数错题')
  const completed = [[8, 4], [18, 12, 4, 5], [6, 4, 3, 1, 2, 0], [7, 4, 1, 1]]
  return {
    version: 1, name: '小研同学', exam: examDate(today), estimated: true, dark: false, plans, logs, examples,
    checkins: [], demo: true, lengths: [25, 5, 15], timer: freshTimer(25),
    topics: subjects.map((s, i) => s.target.map((total, j) => ({ total, done: completed[i][j], sample: true }))),
    mistakes: [
      { id: uid(), date: today, title: '如何根据先序和中序序列确定二叉树？', subject: 3, reason: '划分左右子树时，先序序列的分界点计算错误。', solution: '先序首元素是根。在中序中定位根节点，左侧元素个数就是左子树的大小，再据此划分先序序列并递归处理。', mastered: false, sample: true },
      { id: uid(), date: shift(today, -1), title: '定积分换元后忘记调整积分限', subject: 0, reason: '沿用原变量的上下限。', solution: '写出新变量与原变量的关系，同步换算两个端点，再进行积分。', mastered: false, sample: true },
      { id: uid(), date: shift(today, -3), title: '阅读理解中混淆作者观点与引用观点', subject: 1, reason: '忽略转折词。', solution: '标记引述范围，重点看转折后的评价。', mastered: true, sample: true },
    ],
  }
}

export function clearSamples(d: Data): Data {
  const plans = d.plans.filter(p => !p.sample)
  return {
    ...d, demo: false, examples: [], plans, logs: d.logs.filter(l => !l.sample), mistakes: d.mistakes.filter(m => !m.sample),
    topics: d.topics.map(group => group.map(t => t.sample ? { done: 0, total: t.total } : t)),
    timer: plans.some(p => p.id === d.timer.plan) ? d.timer : { ...d.timer, plan: '', label: '' },
  }
}

export class DuplicateIdError extends Error {}

function checkUniqueIds(entries: Entry[], label: string) {
  const seen = new Set<string>()
  for (const { id } of entries) {
    if (seen.has(id)) throw new DuplicateIdError(`${label}中存在重复编号`)
    seen.add(id)
  }
}

export function parseBackup(text: string): Data {
  const d: Data = JSON.parse(text)
  const str = (s: unknown, len = 5000) => typeof s === 'string' && s.length <= len
  const num = (n: number, min = 0, max = 1440) => Number.isSafeInteger(n) && n >= min && n <= max
  const bool = (v: unknown) => typeof v === 'boolean'
  const date = (s: string) => str(s, 10) && /^\d{4}-\d{2}-\d{2}$/.test(s) && s >= '1900-01-01' && s <= '9998-12-31' && dayKey(local(s)) === s
  const list = (a: unknown[]) => Array.isArray(a) && a.length <= 50000
  const sample = (v?: boolean) => v === undefined || bool(v)
  const entry = (e: Entry) => str(e.id, 80) && !!e.id && num(e.subject, 0, 3) && date(e.date) && str(e.title) && sample(e.sample)
  const links = (v?: PlanLink[]) => v === undefined || (Array.isArray(v) && v.length <= 20 && v.every(item => !!item && str(item.label, 80) && !!item.label.trim() && validLinkUrl(item.url)))
  const t = d.timer
  if (d.version !== 1 || !str(d.name, 16) || !date(d.exam) || ![d.estimated, d.dark, d.demo].every(bool) ||
    ![d.logs, d.plans, d.mistakes, d.examples, d.checkins, d.topics, d.lengths].every(list) ||
    !d.plans.every(p => entry(p) && num(p.minutes, 1) && bool(p.done) && links(p.links)) ||
    !d.logs.every(l => entry(l) && num(l.minutes, 1) && bool(l.focused)) ||
    !d.mistakes.every(m => entry(m) && str(m.reason) && str(m.solution) && bool(m.mastered)) ||
    ![...d.examples, ...d.checkins].every(date) || d.topics.length !== 4 || !d.topics.every((g, i) => list(g) && g.length === subjects[i].topics.length && g.every(p => num(p.total, 1, 9999) && num(p.done, 0, p.total) && sample(p.sample))) ||
    d.lengths.length !== 3 || !d.lengths.every(m => num(m, 1, 180)) || !num(t.mode, 0, 2) || !num(t.subject, 0, 3) ||
    !num(t.remaining, 0, d.lengths[t.mode] * 60000) || !num(t.end, 0, Date.now() + 181 * 60000) || !str(t.plan, 80) || !str(t.label)) throw Error('无效备份')
  checkUniqueIds(d.plans, '计划')
  checkUniqueIds(d.logs, '学习记录')
  checkUniqueIds(d.mistakes, '错题')
  return d
}
