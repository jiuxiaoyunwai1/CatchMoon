import { test, expect } from '@playwright/test'
import { initial, storageKey, shift, dayKey, type Plan } from '../src/model'
import { planTitle } from '../src/plan-title'

const today = dayKey()
const example: Plan = {
  id: 'p1', date: today, title: '[C 语言] 指针传参与多返回值（黑马 P86 / 黑马 P116 / 黑马 P117）',
  done: false, minutes: 145, subject: 3,
  links: [86,116,117,118].map(n => ({ label: '黑马 P' + n, url: 'https://example.com/' + n }))
}
const sample = {...initial(today), exam:shift(today,352), plans:[example,
  ...['[数二·高数] 定积分的应用', '[英语二·阅读] 长难句', '[政治·马原] 唯物辩证法'].map((title,subject) =>
    ({title, subject, id:'demo'+subject, date:today, minutes:60, done:false}))]}

test('仅省略链接中已有的课次，保留学习提示及无链接的原文', () => {
  expect(planTitle(example)).toBe('[C 语言] 指针传参与多返回值')
  expect(planTitle({...example, title:'指针（上）（黑马P86/黑马P116/黑马P117）'})).toBe('指针（上）')
  expect(planTitle({...example, title:'指针（黑马P86 / 选做20m）'})).toBe('指针（黑马P86 / 选做20m）')
  expect(planTitle({...example, links:[]})).toBe(example.title)
  expect(planTitle({...example, title:'答疑（P3（前半））',links:[{label:'P3（前半）',url:'https://example.org'}]})).toBe('答疑')
})

test.beforeEach(async ({page}) => {
  await page.addInitScript(({key, data})=>localStorage.setItem(key, JSON.stringify(data)), {key:storageKey, data:sample})
  await page.goto('/')
})
test('倒计时等高、科目靠右、课次展开，六种尺寸下按钮与图标不重叠', async ({page}) => {
  await expect(page.locator('.days b')).toHaveText('352')
  await expect(page.locator('.days b')).toHaveCSS('font-variant-numeric', /lining-nums/)
  const card = page.locator('.day-plan.featured')
  await expect(card.locator('.plan-kicker strong')).toHaveText('408')
  await expect(card.locator('.plan-heading')).toHaveText('指针传参与多返回值')
  await expect(card.locator('.plan-resources')).toBeHidden()
  await card.getByRole('button',{name:'4 节课'}).click()
  await expect(card.locator('.task-link')).toHaveText(example.links!.map(l=>l.label))
  expect(await card.locator('a').evaluateAll(links=>links.map(a=>a.href))).toEqual(example.links!.map(l=>l.url))
  for (const [width,height] of [[1280,800],[1194,834],[834,1194],[597,834],[390,844],[320,740]]) {
    await page.setViewportSize({width,height})
    const ok = await card.evaluate(el => {
      const rect = (s:string)=>el.querySelector(s)!.getBoundingClientRect()
      const art=rect('.plan-art'), heading=rect('.plan-heading'), button=rect('.plan-fold')
      return rect('.plan-kicker strong').right > art.left && heading.right<=art.left &&
        (art.bottom<=button.top || art.left>=button.right) && el.scrollWidth<=el.clientWidth+1 &&
        document.documentElement.scrollWidth<=innerWidth
    })
    expect(ok, String(width)).toBe(true)
  }
  await card.locator('.plan-heading').click()
  await expect(page.getByLabel('计划名称')).toHaveValue(example.title)
  await expect(page.locator('textarea[name=links]')).toHaveValue(/黑马 P118/)
  await page.keyboard.press('Escape')
  expect(await page.evaluate(k=>JSON.parse(localStorage.getItem(k)!).plans,storageKey)).toEqual(sample.plans)
})
test('完成后自动切到下一科，四种主题和插图独立可用', async ({page}) => {
  const colors = new Set()
  for (const name of ['computer','math','english','politics']) {
    const card=page.locator('.featured')
    await expect(card).toHaveCount(1)
    const icon=card.locator('.plan-art')
    await expect(icon).toHaveAttribute('src','/icons/plan-'+name+'.svg')
    await icon.evaluate((i: HTMLImageElement)=>i.decode())
    colors.add(await card.locator('.plan-start').evaluate(b=>getComputedStyle(b).backgroundColor))
    await card.getByRole('checkbox').click()
  }
  expect(colors.size).toBe(4)
  await expect(page.locator('.day-plan.complete')).toHaveCount(4)
  await page.locator('.compact .tick').first().click()
  await expect(page.locator('.featured')).toHaveCount(1)
})
test('收起的任务支持编辑和开始专注，返回首页优先显示计时中的计划', async ({page}) => {
  const row = page.locator('.compact').first()
  await row.locator('.plan-expand').click()
  await expect(row.locator('.plan-edit')).toBeVisible()
  await row.locator('.plan-start').click()
  await expect(page.locator('.focus-page')).toBeVisible()
  await page.getByRole('button',{name:'返回概览'}).click()
  await expect(page.locator('.featured .plan-heading')).toHaveText('定积分的应用')
  await page.getByRole('button',{name:'每日计划',exact:true}).click()
  const task=page.locator('.plans-page .task').first()
  await expect(task.locator('.task-name')).toHaveText('[C 语言] 指针传参与多返回值')
  await expect(task.locator('.task-link')).toHaveCount(4)
  const aligned = await task.evaluate(el => {
    const r=(s:string)=>el.querySelector(s)!.getBoundingClientRect()
    return r('.task-name').right<r('.tag').left && Math.abs(r('.task-link').left-r('.task-name').left)<1 &&
      Math.abs(r('.minutes').right-r('.tag').right)<1 && r('.tag').bottom<=r('.minutes').top
  })
  expect(aligned).toBe(true)
})

test('两项任务默认展示两张卡及所有链接，刷词只计入英语一次', async ({page}) => {
  const data = {...sample, plans: [example, {id:'vf-plan-'+today, date:today, subject:1, minutes:25, done:false,
    title:'[高频词汇] 每日抽词 · 50 词', links:[{label:'开始刷词',url:'https://example.org/words'}]}],
    logs:[{id:'vf-time-'+today,date:today,subject:1,title:'高频词汇 · 刷词练习',focused:false,minutes:12}]}
  await page.evaluate(({key,data}) => {
    const newValue=JSON.stringify(data)
    localStorage.setItem(key,newValue)
    window.dispatchEvent(new StorageEvent('storage',{key,newValue}))
  },{key:storageKey,data})
  const cards=page.locator('.day-plan.featured')
  await expect(cards).toHaveCount(2)
  await expect(cards.locator('.task-link:visible')).toHaveCount(5)
  await expect(cards.last().locator('.plan-kicker strong')).toHaveText('英语二')
  await cards.first().locator('.plan-fold').click()
  await expect(cards.locator('.task-link:visible')).toHaveCount(1)
  await cards.first().locator('.tick').click()
  await expect(cards).toHaveCount(2)
  await page.locator('nav button[aria-label="科目进度"]').click()
  await expect(page.locator('.subject-panel.purple .plan-info')).toContainText('累计 12分钟')
  await expect(page.locator('.vocab-time')).toHaveText('刷词同步 · 12分钟')
  await page.locator('nav button[aria-label="学习统计"]').click()
  await expect(page.locator('.log-list .log')).toContainText('刷词同步')
  await expect(page.locator('.summary-numbers strong').first()).toHaveText('12分钟')
})
