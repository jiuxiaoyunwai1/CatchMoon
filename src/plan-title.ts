import type { Plan } from './model'

const normalized = (text: string) => text.normalize('NFKC').replace(/\s/g, '').toLowerCase()

// Only elide a trailing group if its entire contents are already in the links.
// Match from the end so that e.g. （上） and parentheses inside link labels survive.
export function planTitle(plan: Plan) {
  const title = plan.title.trim()
  if (!plan.links?.length || !/[）)]$/.test(title)) return title
  let depth = 0
  for (let i = title.length - 1; i > 0; i--) {
    if (/[）)]/.test(title[i])) depth++
    if (!/[（(]/.test(title[i]) || --depth !== 0) continue
    const labels = plan.links.map(link => normalized(link.label))
    const group = normalized(title.slice(i + 1, -1))
    const parts = group.split(/[/、,]/)
    if (parts.every(part => labels.includes(part)) || group === labels.join('')) {
      return title.slice(0, i).trimEnd() || title
    }
    break
  }
  return title
}

export function planHeading(plan: Plan) {
  const text = planTitle(plan)
  const match = text.match(/^[\[【]([^\]】]+)[\]】]\s*(.+)$/u)
  if (!match) return { title: text, course: '' }
  const course = match[1].replace(/^(408|数二|数学二|英二|英语二|政治)\s*·\s*/, '')
  return { title: match[2], course }
}
