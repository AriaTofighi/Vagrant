// Compare uses the same catalogue and previews as the card editor.
/** @type {string[] | null} */
let trio = null
let levels = [1,1,1], source = 'automatic', drawFailed = false
// The build that simulated offers are drawn for. rules.py follows build.gd.
let sim = {weapon:'', class:'', build:{}, favour:''}
let recorded = {runs:0, picks:[], skipped:[]}, recordedError = '', sourceFilter = '', era = 'current'
let reviewing = false, levelFilter = '', order = 'low', selected = '', reviewRank = 1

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

// Offers seen before the card changed. They never count towards the current card.
function earlier(level = '', origin = '') {
  const rows = {}
  for (const pick of picksFrom(origin)) {
    for (const offer of pick.offered) {
      if (offer.revision === db.revisions[offer.id] || (level && offer.level !== Number(level))) continue
      const key = offer.id+' '+offer.name
      const row = rows[key] ||= {key, id:offer.id, name:offer.name, shown:0, picks:0, kept:false}
      row.shown++
      // The old text is only known for cards that match the old catalogue.
      if (offer.revision === db.legacy[offer.id]?.revision) row.kept = true
      if (offer.id === pick.picked) row.picks++
    }
  }
  return Object.values(rows)
}

function fate({id,name}) {
  if (!db.cards[id]) {
    const tier = Object.values(db.evolutions.data).some(p => p.tiers.some(t => t.name === name))
    return tier ? 'Now an evolution' : 'Removed'
  }
  return db.cards[id].name === name ? 'Changed since' : 'Now '+db.cards[id].name
}

// Draw the next offer for this build. An empty offer means nothing is left to take.
async function deal() {
  const result = await commit({...sim, catalogue:db.version, levels:db.levels.version}, '/offer')
  drawFailed = !result
  if (!result) return false
  trio = result.offer
  levels = trio.map(id => (sim.build[id]||0)+1)
  source = 'automatic'
  return true
}

function compareWith(id, n) {
  reviewing = false
  if (!trio || trio.length < 3) {
    trio = sorted().slice(0,3)
    levels = [1,1,1]
  }
  const slot = Math.max(0,trio.indexOf(id))
  trio[slot] = id
  levels[slot] = n
  source = 'manual'
}

function openCard(id,n) {
  card=id
  rank=n
  family=rarity=gun=query=''
  navigate('cards')
}

async function recordPreference(payload) {
  if (saving) return
  const prefs = db.preferences
  const result = await commit({...payload, version:prefs.version, catalogue:db.version})
  if (!result) return
  prefs.version = result.version
  prefs.pastReviews = result.pastReviews
  return result.entry
}

async function choose(id) {
  const entry = await recordPreference({...sim, kind:'pick', ids:trio, levels, picked:id, source})
  if (!entry) return
  db.preferences.picks.push(entry)
  // Hand-made comparisons leave the build alone.
  if (source === 'automatic') sim.build = {...sim.build, [id]:(sim.build[id]||0)+1}
  setStatus('Picked '+db.cards[id].name)
  await deal()
  comparison()
  if (window.matchMedia('(max-width:720px)').matches) app.scrollIntoView({block:'start'})
}

async function undoPick() {
  const entry = await recordPreference({kind:'undo'})
  if (!entry) return
  db.preferences.picks.pop()
  sim = {weapon:entry.weapon, class:entry.class, build:entry.build, favour:entry.favour}
  if (entry.offered.every(o => o.revision === db.revisions[o.id])) {
    trio = entry.offered.map(o=>o.id)
    levels = entry.offered.map(o=>o.level)
    source = entry.source
    reviewing = false
  } else await deal()
  setStatus('Pick undone')
  comparison()
}

function comparison() {
  if (!db.preferences) {
    app.innerHTML='<section class="comparison"><h2>Could not read .studio/preferences.json</h2><p>'+esc(db.preferenceError)+'</p></section>'
    return
  }
  if (!trio) {
    trio = []
    if (!sim.weapon) sim = {weapon:db.weapons[0], class:keys(db.classes)[0], build:{}, favour:''}
    deal().then(() => {if (page === 'compare') comparison()})
  }
  const picks = db.preferences.picks
  const last = picks.at(-1)
  const mine = recorded.picks.length
  app.innerHTML='<section class="comparison"><div class="compare-body">'+
    '<div class="row compare-heading"><h1>'+(reviewing?'Your preferences':'Which upgrade would you take?')+'</h1>'+
    '<button class="outline" id="toggleResults">'+(reviewing?'Back to picks':'View results')+'</button></div>'+
    '<div class="row compare-tools"><div id="filters"></div><div class="row"><span class="muted">'+picks.length+' simulated pick'+(picks.length===1?'':'s')+' · '+mine+' from '+recorded.runs+' recorded run'+(recorded.runs===1?'':'s')+'</span>'+
    (last?.build?'<button id="undoPick" class="outline">Undo last simulated pick</button>':'')+'</div></div>'+
    '<div id="round"></div></div></section>'
  $('toggleResults').onclick=()=>{reviewing=!reviewing; comparison(); if (reviewing) loadRecorded()}
  if (last?.build) $('undoPick').onclick=undoPick
  if (reviewing) results()
  else showTrio()
}

function showTrio() {
  const taken = keys(sim.build)
  $('filters').innerHTML='<select id="weapon" aria-label="Weapon">'+options(named(db.weapons),sim.weapon)+'</select>'+
    (keys(db.classes).length>1?'<select id="classPick" aria-label="Class">'+options(keys(db.classes).map(id=>[id,db.classes[id].name]),sim.class)+'</select>':'')+
    '<select id="favour" aria-label="Offer reward">'+options([['','Usual offer'],...db.rarities.slice(1).map(x=>[x,x==='Legendary'?x:x+' or better']),...db.families.map(x=>[x,'Mostly '+x])],sim.favour)+'</select>'+
    '<button class="outline" id="shuffle">Skip offer</button><button class="outline" id="newBuild">New build</button>'
  const redraw = async change => {
    const before = sim
    sim = {...sim, ...change}
    if (await deal()) setStatus('')
    else sim = before
    comparison()
  }
  // A run keeps its weapon and class, so changing either starts again.
  $('weapon').onchange=()=>redraw({weapon:$('weapon').value, build:{}})
  if ($('classPick')) $('classPick').onchange=()=>redraw({class:$('classPick').value, build:{}})
  $('favour').onchange=()=>redraw({favour:$('favour').value})
  $('shuffle').onclick=()=>redraw({})
  $('newBuild').onclick=()=>redraw({build:{}})
  const total = Object.values(sim.build).reduce((a,b)=>a+b,0)
  const summary = '<p class="helper build">'+(total?'<b>Build after '+total+' pick'+(total===1?'':'s')+'</b> '+taken.map(id=>esc(db.cards[id]?.name||id)+(sim.build[id]>1?' '+sim.build[id]:'')).join(', '):'<b>New build</b> Offers follow the same rules as a run, with everything unlocked.')+
    (source==='manual'?' You set these cards yourself, so picking one leaves the build as it is.':'')+'</p>'
  if (!trio?.length) {
    $('round').innerHTML=summary+(saving?'':'<p>'+(drawFailed?'Could not draw an offer.':'No upgrades left to offer this build. Start a new build to continue.')+'</p>')
    return
  }
  const choices = sorted().map(id=>[id,db.cards[id].name])
  $('round').innerHTML=summary+'<div class="columns">'+trio.map((id,i)=>{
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

// Opinions about a card as it was before it changed.
function pastDecisions(id) {
  const review=db.preferences.reviews[id]
  const past=[...(db.preferences.pastReviews||[]).filter(r=>r.id===id), ...(review && review.revision!==db.revisions[id]?[review]:[])]
  return past.length?' Your decision on an earlier version: '+esc(past.map(r=>r.decision).join(', '))+'.':''
}

function earlierResults(rows, notes) {
  const warn=notes.map(n=>'<p class="notice">'+esc(n)+'</p>').join('')
  if (!rows.length) {
    $('round').innerHTML=warn+'<p>No offers from earlier versions here.</p>'
    return
  }
  if (!rows.some(r=>r.key===selected)) selected=rows[0].key
  $('round').innerHTML='<p class="muted">These offers used other versions of the cards and other offer rules, so do not compare them with the current rates. Names are the ones shown at the time.</p>'+warn+
    '<div class="results"><div class="ranking"><table><thead><tr><th>Upgrade</th><th>Picked</th><th>Offered</th><th>Pick rate</th><th>Today</th></tr></thead><tbody>'+
    rows.map(row=>'<tr><td><button data-key="'+esc(row.key)+'">'+esc(row.name)+'</button></td><td>'+row.picks+'</td><td>'+row.shown+'</td>'+
      '<td>'+rateMeter(row)+'</td><td>'+esc(fate(row))+'</td></tr>').join('')+'</tbody></table></div><section id="review"></section></div>'
  const show=()=>{
    const row=rows.find(r=>r.key===selected), was=db.legacy[row.id]?.card
    buttons('.ranking button').forEach(b=>{
      b.closest('tr').classList.toggle('current',b.dataset.key===selected)
      b.setAttribute('aria-pressed',String(b.dataset.key===selected))
    })
    const n=row.kept?Math.min(Number(levelFilter)||1,was.levels):1
    $('review').innerHTML='<div class="row"><small>From an earlier version</small><small>'+esc(fate(row))+'</small></div>'+
      (row.kept?preview(row.id,was,n):'<h3>'+esc(row.name)+'</h3><p class="helper">Studio has no copy of the text this version used.</p>')+
      '<p class="helper">Picked '+row.picks+' of '+row.shown+' offers.'+pastDecisions(row.id)+'</p>'+
      (db.cards[row.id]?'<button class="outline" id="editCard">Open the current card</button>':'')
    if (db.cards[row.id]) $('editCard').onclick=()=>openCard(row.id,1)
  }
  buttons('.ranking button').forEach(b=>b.onclick=()=>{selected=b.dataset.key; show()})
  show()
}

function rateMeter({shown,picks}) {
  return shown?'<span class="rate"><meter min="0" max="'+shown+'" value="'+picks+'"></meter>'+Math.round(100*picks/shown)+'%</span>':'—'
}

function results() {
  const top = Math.max(3,...Object.values(db.cards).map(c=>c.levels))
  $('filters').innerHTML='<select id="era" aria-label="Version of the cards">'+options([['current','Current cards'],['earlier','Earlier versions']],era)+'</select><select id="sourceFilter" aria-label="Count picks from">'+
    options([['','All picks'],['recorded','My runs'],['simulated','Simulated']],sourceFilter)+'</select>'+
    '<select id="levelFilter" aria-label="Count offers by level">'+
    options([['','All levels'],...Array.from({length:top},(_,i)=>[String(i+1),'Level '+(i+1)])],levelFilter)+'</select>'+
    '<select id="order" aria-label="Sort results">'+options([['low','Lowest pick rate'],['high','Highest pick rate'],['name','Name']],order)+'</select>'
  $('era').onchange=()=>{era=$('era').value; selected=''; results()}
  $('sourceFilter').onchange=()=>{sourceFilter=$('sourceFilter').value; results()}
  $('levelFilter').onchange=()=>{levelFilter=$('levelFilter').value; selected=''; results()}
  $('order').onchange=()=>{order=$('order').value; results()}
  const byRate=(a,b)=>{
    if (!a.shown || !b.shown) return b.shown-a.shown
    const diff=a.picks/a.shown-b.picks/b.shown
    return (order==='low'?diff:-diff) || b.shown-a.shown
  }
  const old=earlier(levelFilter,sourceFilter)
  const notes=[recordedError, recorded.skipped.length ? 'Could not read '+recorded.skipped.join(', ')+'.' : ''].filter(Boolean)
  if (era==='earlier') return earlierResults(old.sort(order==='name'?(a,b)=>a.name.localeCompare(b.name):byRate),notes)
  const rows=Object.values(tally(levelFilter,sourceFilter)).filter(row=>{
    const c=db.cards[row.id]
    return (c.weight>0 || row.shown || decision(row.id)) && c.levels>=Number(levelFilter)
  })
  if (order!=='name') rows.sort(byRate)
  if (!rows.length) {
    $('round').innerHTML='<p>No upgrades at this level.</p>'
    return
  }
  if (!rows.some(r=>r.id===selected)) {
    selected=rows.find(r=>!decision(r.id))?.id || rows[0].id
    reviewRank=Number(levelFilter)||1
  }
  const split={recorded:tally(levelFilter,'recorded'), simulated:tally(levelFilter,'simulated')}
  const left=old.reduce((sum,row)=>sum+row.shown,0)
  const reviewed=rows.filter(r=>decision(r.id)).length
  $('round').innerHTML='<p class="muted">Each rate uses the current version of that card. A few offers may give a misleading rate.'+
    (left?' '+left+' offer'+(left===1?' is':'s are')+' from earlier versions and not counted. Choose Earlier versions to see them.':'')+'</p>'+
    notes.map(n=>'<p class="notice">'+esc(n)+'</p>').join('')+
    '<div class="results"><div class="ranking"><table><thead><tr><th>Upgrade</th><th>Picked</th><th>Offered</th><th>Pick rate</th><th>Decision</th></tr></thead><tbody>'+
    rows.map(({id,shown,picks})=>{
      return '<tr class="'+(id===selected?'current':'')+'"><td><button data-id="'+esc(id)+'">'+esc(db.cards[id].name)+'</button></td>'+
        '<td>'+picks+'</td><td>'+shown+'</td><td>'+rateMeter({shown,picks})+'</td>'+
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
      preview(id,c,reviewRank)+'<p class="helper">Picked in your runs: '+split.recorded[id].picks+' of '+split.recorded[id].shown+' offers. Simulated: '+split.simulated[id].picks+' of '+split.simulated[id].shown+'.'+pastDecisions(id)+'</p><h3>What should we do with this card?</h3><div class="decisions">'+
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
