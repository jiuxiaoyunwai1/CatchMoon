import { useEffect, useState, useSyncExternalStore } from 'react'
import { dayKey } from './model'

// 设备偏好独立于学习备份。空字符串表示未启用。
const timeKey = 'catchmoon.daily.time.v1'
const shownKey = 'catchmoon.daily.shown.v1'
const changed = 'catchmoon:daily-settings'
export const validTime = (value: string) => /^([01]\d|2[0-3]):[0-5]\d$/.test(value)

export interface DailyReminder {
  version: 1
  id: string
  kind: 'daily'
  date: string
  page: 'plans'
  title: string
  message: string
}

declare global {
  interface WindowEventMap {
    'catchmoon:reminder': CustomEvent<DailyReminder>
  }
}

function readTime() {
  try {
    const time = localStorage.getItem(timeKey) ?? ''
    return validTime(time) ? time : ''
  } catch { return '' }
}

function subscribe(refresh: () => void) {
  const sync = (e: StorageEvent) => { if (e.key === null || e.key === timeKey) refresh() }
  window.addEventListener('storage', sync)
  window.addEventListener(changed, refresh)
  return () => {
    window.removeEventListener('storage', sync)
    window.removeEventListener(changed, refresh)
  }
}

export function useDailyTime() {
  return useSyncExternalStore(subscribe, readTime)
}

export function saveDailyTime(time: string) {
  if (time && !validTime(time)) throw Error('无效时间')
  if (time) localStorage.setItem(timeKey, time)
  else localStorage.removeItem(timeKey)
  window.dispatchEvent(new Event(changed))
}

function atTime(now: Date, time: string) {
  const due = new Date(now)
  const [hours, minutes] = time.split(':').map(Number)
  due.setHours(hours, minutes, 0, 0)
  return due
}

export function useDailyReminder(exited: boolean) {
  const time = useDailyTime()
  const [banner, setBanner] = useState<DailyReminder | null>(null)
  useEffect(() => {
    setBanner(null)
    if (exited || !time) return
    let cancelled = false
    let timeout: number
    function deliver() {
      const now = new Date()
      if (cancelled || document.hidden || readTime() !== time || now < atTime(now, time)) return
      const date = dayKey(now)
      try {
        if (localStorage.getItem(shownKey) === date) return
        localStorage.setItem(shownKey, date)
      } catch { return }
      const detail: DailyReminder = {
        version: 1, kind: 'daily', id: 'daily-' + date, date, page: 'plans',
        title: '每日学习提醒', message: '到学习时间了，看看今天的计划吧。',
      }
      setBanner(detail)
      window.dispatchEvent(new CustomEvent('catchmoon:reminder', { detail }))
    }
    function schedule() {
      clearTimeout(timeout)
      if (cancelled || document.hidden) return
      const now = new Date()
      const due = atTime(now, time)
      setBanner(old => old?.date === dayKey(now) ? old : null)
      if (now >= due) {
        // 同源标签页争用时，在锁内再次校验日期和偏好。
        if (navigator.locks) void navigator.locks.request(shownKey, deliver).catch(deliver)
        else deliver()
        due.setHours(24, 0, 0, 0)
      }
      timeout = window.setTimeout(schedule, Math.max(1, due.getTime() - now.getTime()))
    }
    schedule()
    document.addEventListener('visibilitychange', schedule)
    window.addEventListener('pageshow', schedule)
    window.addEventListener('focus', schedule)
    return () => {
      cancelled = true
      clearTimeout(timeout)
      document.removeEventListener('visibilitychange', schedule)
      window.removeEventListener('pageshow', schedule)
      window.removeEventListener('focus', schedule)
    }
  }, [time, exited])
  return { time, banner, dismiss: () => setBanner(null) }
}

// Floating local time keeps the reminder at the same wall-clock hour in the calendar.
export function downloadCalendar(time: string) {
  if (!validTime(time)) return
  const now = new Date()
  const start = atTime(now, time)
  if (start <= now) start.setDate(start.getDate() + 1)
  const stamp = now.toISOString().replace(/[-:]/g, '').replace(/\.\d+Z$/, 'Z')
  const lines = [
    'BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//CatchMoon_Study//Study Reminder//ZH',
    'BEGIN:VEVENT', 'UID:daily-study@catchmoon.local', 'DTSTAMP:' + stamp,
    'DTSTART:' + dayKey(start).replace(/-/g, '') + 'T' + time.replace(':', '') + '00',
    'DURATION:PT25M', 'RRULE:FREQ=DAILY', 'SUMMARY:CatchMoon_Study · 每日学习',
    'TRANSP:TRANSPARENT', 'BEGIN:VALARM', 'ACTION:DISPLAY', 'TRIGGER:PT0S',
    'DESCRIPTION:到学习时间了，看看今天的计划吧。', 'END:VALARM', 'END:VEVENT', 'END:VCALENDAR', '',
  ]
  const url = URL.createObjectURL(new Blob([lines.join('\r\n')], { type: 'text/calendar;charset=utf-8' }))
  const link = document.createElement('a')
  link.href = url
  link.download = 'CatchMoon_Study-daily.ics'
  link.click()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}
