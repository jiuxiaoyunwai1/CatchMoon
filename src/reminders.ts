import { duration, sum, type Data, type Timer } from './model'

interface Reminder {
  id: string
  title: string
  message: string
}

export interface StudyReminder extends Reminder {
  kind: 'plans' | 'checkin' | 'review'
  page: 'plans' | 'calendar' | 'mistakes'
}

export interface TimerReminder extends Reminder {
  kind: 'focus' | 'break'
  page: 'focus'
  endedAt: number
}

// 站内待办按当前数据生成，完成任务后无需另外清理提醒。
export function pendingReminders(d: Data, today: string): StudyReminder[] {
  const items: StudyReminder[] = []
  const plans = d.plans.filter(p => p.date === today && !p.done)
  const reviews = d.mistakes.filter(m => !m.mastered).length
  if (plans.length) items.push({
    id: `plans-${today}`, kind: 'plans', title: '今日计划', page: 'plans',
    message: `还有 ${plans.length} 项待完成，预计需要 ${duration(sum(plans.map(p => p.minutes)))}`,
  })
  if (!d.checkins.includes(today) && !d.examples.includes(today)) items.push({
    id: `checkin-${today}`, kind: 'checkin', title: '今日打卡', page: 'calendar',
    message: '今天还没打卡，学完后记得记录一下',
  })
  if (reviews) items.push({
    id: 'review', kind: 'review', title: '错题复习', page: 'mistakes',
    message: `错题本中有 ${reviews} 道题待复习`,
  })
  return items
}

declare global {
  interface WindowEventMap {
    'yantu:reminder': CustomEvent<TimerReminder>
  }
}

/**
 * 页面处理计时结束时触发，endedAt 为计时截止的毫秒时间戳。
 * 接入方式：window.addEventListener('yantu:reminder', ({ detail }) => …)
 * 多个标签页可能收到同一事件，外部通知通道可用 detail.id 去重。
 */
export function emitTimerReminder(timer: Timer, minutes: number) {
  const detail: TimerReminder = {
    id: `timer-${timer.end}`, endedAt: timer.end, page: 'focus',
    kind: timer.mode ? 'break' : 'focus', title: timer.mode ? '休息结束' : '专注完成',
    message: timer.mode ? '休息结束，可以开始下一次专注了' : `专注完成，已记录 ${minutes} 分钟！`,
  }
  window.dispatchEvent(new CustomEvent('yantu:reminder', { detail }))
  return detail.message
}
