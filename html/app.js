// The diver's panel. 'panel' draws it from what the server says; 'live' only updates the sonar, the air and the progress bar.
const root = document.getElementById('panel')
let live = {}

function h(tag, cls, ...kids) {
  const el = document.createElement(tag)
  if (cls) el.className = cls
  el.append(...kids)
  return el
}
const money = (n) => '$' + Number(n || 0).toLocaleString('en-US')
const row = (label, value) => h('div', 'mrow', h('span', '', label), h('b', '', value))

function draw(d) {
  const t = d.text
  const parts = [h('h1', '', t.title), h('div', 'status', t.status)]
  live = {}
  if (d.need) {
    live.sonar = row(t.sonar, '')
    live.air = row(t.air, '')
    live.fill = h('i', '')
    live.bar = h('div', 'bar', live.fill)
    live.sonar.hidden = live.air.hidden = live.bar.hidden = true
    parts.push(row(t.found, d.found + ' / ' + d.need), row(t.load, money(d.load)), live.sonar, live.air, live.bar)
  }
  parts.push(h('div', 'foot', row(t.done, String(d.done)), row(t.total, money(d.total))))
  root.className = ['right', 'left', 'top-left', 'top'].includes(d.position) ? d.position : 'right'
  root.replaceChildren(...parts)
}

function update(d) {
  if (!live.sonar) return
  live.sonar.hidden = !d.sonar
  live.sonar.lastChild.textContent = d.sonar || ''
  live.air.hidden = d.air === undefined
  live.air.lastChild.textContent = d.air === undefined ? '' : (d.low ? '! ' : '') + d.air + ' s'
  live.air.lastChild.className = d.low ? 'low' : ''
  live.bar.hidden = d.progress === undefined
  live.fill.style.width = Math.round((d.progress || 0) * 100) + '%'
}

window.addEventListener('message', ({ data }) => {
  if (data.action === 'hide') root.hidden = true
  if (data.action === 'panel') { draw(data); root.hidden = false }
  if (data.action === 'live') update(data)
})
