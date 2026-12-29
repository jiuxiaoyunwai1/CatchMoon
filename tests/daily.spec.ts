import { test, expect, type Page } from '@playwright/test'
import { readFile } from 'node:fs/promises'

const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true })
async function settings(page: Page) {
  await button(page, '学习提醒').click()
  await page.getByRole('button', { name: /每日学习提醒/ }).click()
}
async function setup(page: Page) {
  await page.clock.install({ time: new Date('2026-07-04T07:50:00') })
  await page.clock.pauseAt(new Date('2026-07-04T07:59:50'))
  await page.addInitScript(() => {
    window.addEventListener('catchmoon:reminder', event => {
      const list = JSON.parse(sessionStorage.getItem('events') ?? '[]')
      sessionStorage.setItem('events', JSON.stringify([...list, (event as CustomEvent).detail]))
    })
  })
  await page.goto('/')
}
const events = (page: Page) => page.evaluate(() => JSON.parse(sessionStorage.getItem('events') ?? '[]'))

test('默认关闭，允许单独导出本地日历，不包含学习数据', async ({ page }) => {
  await setup(page)
  await page.setViewportSize({ width: 320, height: 640 })
  await settings(page)
  await expect(page.getByRole('checkbox', { name: '开启每日站内提醒' })).not.toBeChecked()
  await expect(page.getByRole('dialog').evaluate(el => el.scrollWidth <= el.clientWidth)).resolves.toBe(true)
  await page.getByLabel('提醒时间（本机时间）').fill('07:30')
  const download = page.waitForEvent('download')
  await button(page, '导出日历提醒 (.ics)').click()
  const file = await download
  const ics = await readFile(await file.path(), 'utf8')
  expect(ics).toContain('DTSTART:20260705T073000\r\n')
  expect(ics).toContain('RRULE:FREQ=DAILY\r\n')
  expect(ics).toContain('TRIGGER:PT0S\r\n')
  expect(ics).not.toMatch(/小研同学|数据结构|数学二/)
  await button(page, '取消').click()
  await page.clock.fastForward(60000)
  expect(await events(page)).toEqual([])
})

test('按时触发、当天不重复、跨日再提醒，关闭后停止', async ({ page }) => {
  await setup(page)
  await settings(page)
  await page.getByLabel('开启每日站内提醒').check()
  await button(page, '保存').click()
  await page.clock.fastForward(9000)
  expect(await events(page)).toEqual([])
  await page.clock.fastForward(1000)
  await expect(page.locator('.daily-banner')).toBeVisible()
  expect(await events(page)).toEqual([{
    version: 1, kind: 'daily', id: 'daily-2026-07-04', date: '2026-07-04', page: 'plans',
    title: '每日学习提醒', message: '到学习时间了，看看今天的计划吧。',
  }])
  await button(page, '查看今日计划').click()
  await expect(page.locator('h1')).toHaveText('每日计划')
  await page.reload()
  await expect(page.locator('h1')).toHaveText('每日计划')
  await page.clock.fastForward(86400000)
  await expect(page.locator('.daily-banner')).toBeVisible()
  expect((await events(page)).map((e: {id: string}) => e.id)).toEqual(['daily-2026-07-04', 'daily-2026-07-05'])
  await settings(page)
  await page.getByLabel('开启每日站内提醒').uncheck()
  await button(page, '保存').click()
  await expect(page.locator('.daily-banner')).toHaveCount(0)
  await page.clock.fastForward(86400000)
  expect(await events(page)).toHaveLength(2)
})

test('退出后暂停，当天返回补提醒，同一浏览器不重复', async ({ page, context }) => {
  await setup(page)
  await settings(page)
  await page.getByLabel('开启每日站内提醒').check()
  await button(page, '保存').click()
  await button(page, '退出').click()
  await button(page, '确认退出').click()
  await page.clock.fastForward(60000)
  expect(await events(page)).toHaveLength(0)
  await button(page, '继续学习').click()
  await expect(page.locator('.daily-banner')).toBeVisible()
  const other = await context.newPage()
  await other.goto('/')
  await settings(other)
  await expect(other.getByLabel('开启每日站内提醒')).toBeChecked()
  await button(other, '取消').click()
  await expect(other.locator('.daily-banner')).toHaveCount(0)
  await settings(other)
  await other.getByLabel('开启每日站内提醒').uncheck()
  await button(other, '保存').click()
  await expect(page.locator('.daily-banner')).toHaveCount(0)
})

test('提醒设置写入失败时不提示成功', async ({page}) => {
  await setup(page)
  await settings(page)
  await page.evaluate(() => {
    Storage.prototype.setItem = () => { throw new DOMException('quota', 'QuotaExceededError') }
  })
  await page.getByLabel('开启每日站内提醒').check()
  await button(page, '保存').click()
  await expect(page.getByRole('alert')).toContainText('无法保存提醒')
})
