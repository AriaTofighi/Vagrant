// Compare uses the same catalogue and previews as the card editor.
let trio = [], levels = [1,1,1], source = 'automatic', pool = ''
let recorded = {runs:0, picks:[], skipped:[]}, recordedError = '', sourceFilter = ''
let reviewing = false, levelFilter = '', order = 'low', selected = '', reviewRank = 1
const sharedFamilies = ['Shots','Speed','Tricks','Shock','Blasts']

// Picks from recorded runs arrive on their own. A finished run shows up on the next look.
async function loadRecorded() {
  try {
    const response = await fetch('/recorded')
    const data = await response.json()
    if (!response.ok) throw Error(data.error)
    const failed = recordedError
    recordedError = ''
    if (!failed && data.picks.length === recorded.picks.length && data.runs === recorded.runs && data.skipped.length === recorded.skipped.length) return
    recorded = data
  } catch (e) {
    if (recordedError) return
    recordedError = 'Could not load recorded picks. '+e.message
  }
  if (page === 'compare' && reviewing && !saving) comparison()
}
window.addEventListener('focus', () => {if (page === 'compare' && reviewing) loadRecorded()})

function picksFrom(origin) {
  return [...(origin === 'simulated' ? [] : recorded.picks), ...(origin === 'recorded' ? [] : db.preferences.picks)]
}

function tally(level = '', origin = '') {
  const rows = Object.fromEntries(sorted().map(id => [id, {id, shown:0, picks:0}]))
  for (const pick of picksFrom(origin)) {
    for (const offer of pick.offered) {
      if (offer.revision !== db.revisions[offer.id] || (level && offer.level !== Number(level))) continue
      const row = rows[offer.id]
      row.shown++
      if (offer.id === pick.picked) row.picks++
    }
  }
  return rows
}

function deal(skipping = false) {
  // Balance exposure across cards. Break ties at random and avoid back-to-back repeats.
  const stats = tally('1','simulated')
  const candidates = sorted().filter(id => {
    const c = db.cards[id]
    return c.weight > 0 && (!pool || sharedFamilies.includes(c.family) || c.family === pool)
  }).map(id => ({id, count:stats[id].shown, repeat:Number(trio.includes(id)), tie:Math.random()}))
  candidates.sort((a,b) => (skipping && a.repeat-b.repeat) || a.count-b.count || a.repeat-b.repeat || a.tie-b.tie)
  const next = []
  let weapon = ''
  for (const {id} of candidates) {
    const f = db.cards[id].family
    if (!sharedFamilies.includes(f)) {
      if (weapon && f !== weapon) continue
      weapon = f
    }
    next.push(id)
    if (next.length === 3) break
  }
  if (next.length !== 3) return false
  // Randomize positions so the least seen card isn't always first.
  for (let i=2; i>0; i--) {
    const j = Math.floor(Math.random()*(i+1))
    const temp = next[i]
    next[i] = next[j]
    next[j] = temp
  }
  trio = next
  levels = [1,1,1]
  source = 'automatic'
  return true
}

function compareWith(id, n) {
  reviewing = false
  if (!trio.length) trio = sorted().slice(0,3)
  const slot = Math.max(0,trio.indexOf(id))
  trio[slot] = id
  levels[slot] = n
  source = 'manual'
}

function openCard(id,n) {
  card=id
  rank=n
  family=query=''
  navigate('cards')
}

async function recordPreference(payload) {
  if (saving) return
  const prefs = db.preferences
  const result = await commit({...payload, version:prefs.version, catalogue:db.version})
  if (!result) return
  prefs.version = result.version
  return result.entry
}

async function choose(id) {
  const entry = await recordPreference({kind:'pick', ids:trio, levels, picked:id, source})
  if (!entry) return
  db.preferences.picks.push(entry)
  setStatus('Picked '+db.cards[id].name)
  if (!deal()) reviewing = true
  comparison()
  if (window.matchMedia('(max-width:720px)').matches) app.scrollIntoView({block:'start'})
}

async function undoPick() {
  const entry = await recordPreference({kind:'undo'})
  if (!entry) return
  db.preferences.picks.pop()
  if (entry.offered.every(o => o.revision === db.revisions[o.id])) {
    trio = entry.offered.map(o=>o.id)
    levels = entry.offered.map(o=>o.level)
    source = entry.source
    reviewing = false
  }
  setStatus('Pick undone')
  comparison()
}

function comparison() {
  if (!db.preferences) {
    app.innerHTML='<section class="comparison"><h2>Could not read .studio/preferences.json</h2><p>'+esc(db.preferenceError)+'</p></section>'
    return
  }
  if (!trio.length && !deal()) {
    trio=sorted().slice(0,3)
    source='manual'
  }
  const picks = db.preferences.picks
  const last = picks.at(-1)
  const mine = recorded.picks.length
  app.innerHTML='<section class="comparison"><div class="compare-body">'+
    '<div class="row compare-heading"><h1>'+(reviewing?'Your preferences':'Which upgrade would you take?')+'</h1>'+
    '<button class="outline" id="toggleResults">'+(reviewing?'Back to picks':'View results')+'</button></div>'+
    '<div class="row compare-tools"><div id="filters"></div><div class="row"><span class="muted">'+picks.length+' simulated pick'+(picks.length===1?'':'s')+' · '+mine+' from '+recorded.runs+' recorded run'+(recorded.runs===1?'':'s')+'</span>'+
    (last?'<button id="undoPick" class="outline">Undo last simulated pick</button>':'')+'</div></div>'+
    '<div id="round"></div></div></section>'
  $('toggleResults').onclick=()=>{reviewing=!reviewing; comparison(); if (reviewing) loadRecorded()}
  if (last) $('undoPick').onclick=undoPick
  if (reviewing) results()
  else showTrio()
}

function showTrio() {
  const weapons = [...new Set(sorted().map(id=>db.cards[id]).filter(c=>c.rarity==='Evolution').map(c=>c.family))]
  const pools = [['','All weapons'],['shared','Shared only'],...weapons.map(w=>[w,w+' + shared'])]
  $('filters').innerHTML='<select id="pool" aria-label="Upgrades for new trios">'+options(pools,pool)+'</select>'+
    '<button class="outline" id="shuffle">Skip trio</button>'
  const shuffle = () => {
    const oldPool = pool
    pool = $('pool').value
    if (!deal(pool === oldPool)) {
      $('pool').value = pool = oldPool
      setStatus('Enable at least three compatible upgrades to draw a trio.',true)
      return
    }
    setStatus('')
    comparison()
  }
  $('pool').onchange = shuffle
  $('shuffle').onclick = shuffle
  const choices = sorted().map(id=>[id,db.cards[id].name])
  $('round').innerHTML='<div class="columns">'+trio.map((id,i)=>{
    const c=db.cards[id], n=levels[i]
    const available=choices.filter(([key])=>key===id || !trio.includes(key))
    return '<div><div class="row"><select aria-label="Card '+(i+1)+'">'+options(available,id)+'</select><div class="switch">'+rankButtons(c,n)+'</div></div>'+
      '<div class="offer">'+preview(id,c,n)+'<button class="pick" aria-label="Pick '+esc(c.name)+'">Pick '+esc(c.name)+'</button></div>'+
      '<div class="comparison-stats">'+keys(c.stats).map(k=>'<div class="row"><span>'+human(k)+'</span><b>'+esc(c.stats[k][Math.min(n,c.stats[k].length)-1])+'</b></div>').join('')+'</div>'+
      '<button class="outline edit">Edit '+esc(c.name)+'</button></div>'
  }).join('')+'</div>'
  document.querySelectorAll('.columns>div').forEach((column,i)=>{
    const select=column.querySelector('select')
    select.onchange=()=>{trio[i]=select.value; levels[i]=1; source='manual'; showTrio()}
    buttons('.switch button',column).forEach(b=>b.onclick=()=>{levels[i]=Number(b.textContent); source='manual'; showTrio()})
    buttons('.edit',column)[0].onclick=()=>openCard(trio[i],levels[i])
    buttons('.pick',column)[0].onclick=e=>{if (e.detail<2) choose(trio[i])}
  })
}

function decision(id) {
  const review = db.preferences.reviews[id]
  return review?.revision === db.revisions[id] ? review.decision : ''
}

function results() {
  $('filters').innerHTML='<select id="sourceFilter" aria-label="Count picks from">'+
    options([['','All picks'],['recorded','My runs'],['simulated','Simulated']],sourceFilter)+'</select>'+
    '<select id="levelFilter" aria-label="Count offers by level">'+
    options([['','All levels'],['1','Level 1'],['2','Level 2'],['3','Level 3']],levelFilter)+'</select>'+
    '<select id="order" aria-label="Sort results">'+options([['low','Lowest pick rate'],['high','Highest pick rate'],['name','Name']],order)+'</select>'
  $('sourceFilter').onchange=()=>{sourceFilter=$('sourceFilter').value; results()}
  $('levelFilter').onchange=()=>{levelFilter=$('levelFilter').value; selected=''; results()}
  $('order').onchange=()=>{order=$('order').value; results()}
  const rows=Object.values(tally(levelFilter,sourceFilter)).filter(row=>{
    const c=db.cards[row.id]
    return (c.weight>0 || row.shown || decision(row.id)) && c.levels>=Number(levelFilter)
  })
  if (order!=='name') rows.sort((a,b)=>{
    if (!a.shown || !b.shown) return b.shown-a.shown
    const diff=a.picks/a.shown-b.picks/b.shown
    return (order==='low'?diff:-diff) || b.shown-a.shown
  })
  if (!rows.length) {
    $('round').innerHTML='<p>No upgrades at this level.</p>'
    return
  }
  if (!rows.some(r=>r.id===selected)) {
    selected=rows.find(r=>!decision(r.id))?.id || rows[0].id
    reviewRank=Number(levelFilter)||1
  }
  const split={recorded:tally(levelFilter,'recorded'), simulated:tally(levelFilter,'simulated')}
  const notes=[recordedError, recorded.skipped.length ? 'Could not read '+recorded.skipped.join(', ')+'.' : ''].filter(Boolean)
  const reviewed=rows.filter(r=>decision(r.id)).length
  $('round').innerHTML='<p class="muted">Each rate uses the current version of that card. A few offers may give a misleading rate.</p>'+
    notes.map(n=>'<p class="notice">'+esc(n)+'</p>').join('')+
    '<div class="results"><div class="ranking"><table><thead><tr><th>Upgrade</th><th>Picked</th><th>Offered</th><th>Pick rate</th><th>Decision</th></tr></thead><tbody>'+
    rows.map(({id,shown,picks})=>{
      const rate=shown?Math.round(100*picks/shown):0
      return '<tr class="'+(id===selected?'current':'')+'"><td><button data-id="'+esc(id)+'">'+esc(db.cards[id].name)+'</button></td>'+
        '<td>'+picks+'</td><td>'+shown+'</td><td>'+(shown?'<span class="rate"><meter min="0" max="'+shown+'" value="'+picks+'"></meter>'+rate+'%</span>':'—')+'</td>'+
        '<td>'+esc(decision(id)||'—')+'</td></tr>'
    }).join('')+'</tbody></table></div><section id="review"></section></div>'
  buttons('.ranking button').forEach(b=>b.onclick=()=>{
    selected=b.dataset.id
    reviewRank=Number(levelFilter)||1
    renderReview()
    $('review').scrollIntoView({block:'nearest'})
  })
  function renderReview() {
    const id=selected, c=db.cards[id], current=decision(id)
    buttons('.ranking button').forEach(b=>{
      b.closest('tr').classList.toggle('current',b.dataset.id===id)
      b.setAttribute('aria-pressed',String(b.dataset.id===id))
    })
    $('review').innerHTML='<div class="row"><small>'+reviewed+' of '+rows.length+' reviewed</small><div class="switch">'+rankButtons(c,reviewRank)+'</div></div>'+
      preview(id,c,reviewRank)+'<p class="helper">Picked in your runs: '+split.recorded[id].picks+' of '+split.recorded[id].shown+' offers. Simulated: '+split.simulated[id].picks+' of '+split.simulated[id].shown+'.</p><h3>What should we do with this card?</h3><div class="decisions">'+
      ['Keep','Rework','Remove'].map(v=>'<button class="outline" aria-pressed="'+(current===v)+'">'+v+'</button>').join('')+'</div>'+
      '<p class="helper">Decisions only save your opinion. They leave the game unchanged.</p>'+
      '<div class="row"><button class="outline" id="editCard">Edit card</button>'+(current?'<button id="clearDecision">Clear decision</button>':'')+'</div>'
    buttons('#review .switch button').forEach(b=>b.onclick=()=>{reviewRank=Number(b.textContent); renderReview()})
    $('editCard').onclick=()=>openCard(id,reviewRank)
    buttons('.decisions button').forEach(b=>b.onclick=()=>saveReview(b.textContent))
    if (current) $('clearDecision').onclick=()=>saveReview('')
    async function saveReview(value) {
      const entry=await recordPreference({kind:'review',id,decision:value})
      if (!entry) return
      if (value) {
        db.preferences.reviews[id]=entry
        const next=rows.find(r=>!decision(r.id))
        if (next) {
          selected=next.id
          reviewRank=Number(levelFilter)||1
        }
      } else delete db.preferences.reviews[id]
      setStatus(value ? value+' · '+c.name : 'Decision cleared')
      results()
    }
  }
  renderReview()
}
