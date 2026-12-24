// The server accepts one document or a single catalogue entry per save.
/**
 * @typedef {{save: HTMLButtonElement, source: HTMLTextAreaElement, fields: HTMLFormElement,
 * search: HTMLInputElement, filter: HTMLSelectElement, levelFilter: HTMLSelectElement,
 * pool: HTMLSelectElement, sourceFilter: HTMLSelectElement, order: HTMLSelectElement}} Controls
 */
/**
 * @template {string} K
 * @param {K} id
 * @returns {K extends keyof Controls ? Controls[K] : HTMLElement}
 */
function $(id) {
  return /** @type {K extends keyof Controls ? Controls[K] : HTMLElement} */ (document.getElementById(id))
}
/** @param {ParentNode} [parent] */
function buttons(selector, parent = document) {
  return /** @type {NodeListOf<HTMLButtonElement>} */ (parent.querySelectorAll(selector))
}
const app = $('app')
const esc = s => String(s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
const options = (items, current) => items.map(([id,label]) =>
  '<option value="'+esc(id)+'" '+(current === id ? 'selected' : '')+'>'+esc(label)+'</option>').join('')
const keys = Object.keys
let db, page = 'design', card = 'no_fixed_address', rank = 1
let mode = 'Read', draft, dirty = false, saving = false, family = '', query = '', searchDocs = ''
const words = text => (text.trim().match(/\S+/g)||[]).length.toLocaleString()
const sorted = () => keys(db.cards).sort((a,b)=>db.cards[a].name.localeCompare(db.cards[b].name))
function setStatus(text, error=false) {
  $('status').textContent = text
  $('status').className = error ? 'error' : ''
}
function changed(flag) {
  dirty = flag
  $('save').disabled = !dirty || saving
  $('undo').hidden = !dirty
  setStatus(dirty ? 'Unsaved changes' : '')
}
function leave() {
  if (saving || (dirty && !confirm('Discard unsaved changes?'))) return false
  changed(false)
  return true
}
window.addEventListener('beforeunload', e => {
  if (dirty || saving) { e.preventDefault(); e.returnValue = true }
})
async function commit(payload) {
  saving = true
  const controls = [...document.querySelectorAll('button,input,textarea,select')].filter(
    el => (el instanceof HTMLButtonElement || el instanceof HTMLInputElement ||
      el instanceof HTMLTextAreaElement || el instanceof HTMLSelectElement) && !el.disabled)
  for (const el of controls) el.setAttribute('disabled','')
  setStatus('Saving…')
  try {
    const response = await fetch('/save',{method:'POST',headers:{'Content-Type':'application/json','X-Studio':db.token},body:JSON.stringify(payload)})
    const data = await response.json()
    if(!response.ok) throw Error(data.error || 'Save failed.')
    return data
  } catch(e) {
    setStatus(e.message, true)
  } finally {
    saving = false
    for (const el of controls) el.removeAttribute('disabled')
  }
}
async function save() {
  if(!dirty || saving) return
  if(page==='design') {
    const result = await commit({kind:'doc',version:db.design.version,text:draft})
    if(!result) return
    db.design={version:result.version,text:draft}
  } else {
    if(!$('fields').reportValidity()) return
    const result = await commit({kind:'card',id:card,version:db.version,card:draft})
    if(!result) return
    db.version=result.version
    db.revisions[card]=result.revision
    db.cards[card]=structuredClone(draft)
    listCards()
  }
  changed(false)
  setStatus(page==='design' ? 'Saved' : 'Saved · Restart game to apply')
}
$('save').onclick=save
$('undo').onclick=()=>{if(leave()) render()}
document.addEventListener('keydown', e => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase()==='s') {e.preventDefault(); save()}
})
function navigate(to) {
  if(!leave()) return
  page=to
  render()
}
buttons('nav button').forEach(b=>b.onclick=()=>{if(page!==b.dataset.page)navigate(b.dataset.page)})
function render() {
  buttons('nav button').forEach(b=>b.classList.toggle('active',b.dataset.page===page))
  $('save').hidden=page==='compare'
  if(page==='design') design()
  else if(page==='cards') upgrades()
  else comparison()
}
function inline(s) {
  // Never insert document HTML. Only absolute web links and simple spans are rendered.
  const re = /\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)|\x60([^\x60]+)\x60|\*\*(.+?)\*\*|\*([^*]+)\*/g
  let out='', i=0
  for (const m of s.matchAll(re)) {
    out+=esc(s.slice(i,m.index))
    out+=m[1] ? '<a rel="noopener noreferrer" target="_blank" href="'+esc(m[2])+'">'+esc(m[1])+'</a>' :
      m[3] ? '<code>'+esc(m[3])+'</code>' : m[4] ? '<strong>'+esc(m[4])+'</strong>' : '<em>'+esc(m[5])+'</em>'
    i=m.index+m[0].length
  }
  return out+esc(s.slice(i))
}
function markdown(text) {
  const lines=text.split('\n'), toc=[]
  let html='', i=0
  const cells=line=>line.trim().replace(/^\||\|$/g,'').split('|').map(x=>inline(x.trim()))
  while(i<lines.length) {
    const line=lines[i++], heading=line.match(/^(#{1,6})\s+(.+)/)
    if (!line.trim()) continue
    if (heading) {
      const tag='h'+heading[1].length, id='sec'+i
      html+='<'+tag+' id="'+id+'">'+inline(heading[2])+'</'+tag+'>'
      if(heading[1].length<=3) toc.push({id,label:heading[2],line:i-1})
    } else if(/^ *\|/.test(line) && /^\s*\|[\s:|-]+\|/.test(lines[i]||'')) {
      html+='<table><thead><tr><th>'+cells(line).join('</th><th>')+'</th></tr></thead><tbody>'
      i++
      while(/^\s*\|/.test(lines[i]||'')) html+='<tr><td>'+cells(lines[i++]).join('</td><td>')+'</td></tr>'
      html+='</tbody></table>'
    } else if(/^>/.test(line)) {
      const items=[line.slice(1)]
      while(lines[i]?.startsWith('>')) items.push(lines[i++].slice(1))
      html+='<blockquote>'+items.map(inline).join('<br>')+'</blockquote>'
    } else if(/^\s*([-*]|\d+\.)\s+/.test(line)) {
      const ordered=/^\s*\d+\./.test(line), tag=ordered?'ol':'ul'
      const marker=ordered?/^\s*\d+\.\s+/:/^\s*[-*]\s+/
      html+='<'+tag+'>'
      i--
      while(marker.test(lines[i]||'')) {
        const item=lines[i++].replace(marker,'').replace(/^\[ \] /,'☐ ').replace(/^\[x\] /i,'☑ ')
        html+='<li>'+inline(item)+'</li>'
      }
      html+='</'+tag+'>'
    } else if(/^\x60{3}/.test(line)) {
      const block=[]
      while(i<lines.length && !/^\x60{3}/.test(lines[i])) block.push(lines[i++])
      i++
      html+='<pre>'+esc(block.join('\n'))+'</pre>'
    } else if(/^---+$/.test(line)) html+='<hr>'
    else html+='<p>'+inline(line)+'</p>'
  }
  return {html,toc}
}
function design() {
  draft=db.design.text
  app.innerHTML='<aside><div><div class="row"><h2>Contents</h2></div><input type="search" id="search" placeholder="Find a section or answer" aria-label="Find a section or answer"></div><div id="list"></div></aside>'+
    '<section class="workspace"><div class="titlebar"><span class="muted">DESIGN.md · <span id="words"></span></span><div class="switch" id="modes"></div></div><section class="paper" id="paper"></section></section>'
  $('search').value=searchDocs
  $('search').oninput=()=>{searchDocs=$('search').value;previewDoc()}
  showPaper()
}
function showPaper() {
  const paper=$('paper')
  const pos=$('source')?.selectionStart||0
  $('modes').innerHTML=['Read','Edit','Split'].map(v=>'<button class="'+(mode===v?'active':'')+'">'+v+'</button>').join('')
  $('modes').querySelectorAll('button').forEach(b=>b.onclick=()=>{mode=b.textContent;showPaper()})
  paper.className='paper '+mode.toLowerCase()
  paper.innerHTML=(mode!=='Read'?'<textarea id="source" aria-label="Markdown source"></textarea>':'')+(mode!=='Edit'?'<article id="doc"></article>':'')
  if($('source')) {
    $('source').value=draft
    $('source').setSelectionRange(pos,pos)
    $('source').oninput=()=>{draft=$('source').value;changed(draft!==db.design.text);previewDoc()}
    if(mode==='Split')$('source').onscroll=()=>{
      const a=$('source'),b=$('doc')
      b.scrollTop=(b.scrollHeight-b.clientHeight)*a.scrollTop/Math.max(1,a.scrollHeight-a.clientHeight)
    }
  }
  previewDoc()
}
function previewDoc() {
  $('words').textContent=words(draft)+' words'
  const {html,toc}=markdown(draft)
  if($('doc'))$('doc').innerHTML=html
  const lines=draft.split('\n'), term=searchDocs.trim().toLowerCase()
  $('list').innerHTML=toc.map((x,i)=>{
    const match=lines.slice(x.line,toc[i+1]?.line).join('\n').toLowerCase().includes(term)
    return '<button '+(match?'':'hidden')+'>'+esc(x.label)+'</button>'
  }).join('')
  const links=[...$('list').querySelectorAll('button')]
  if(!links.some(b=>!b.hidden)) $('list').insertAdjacentHTML('beforeend','<p class="helper">No matching sections.</p>')
  links.forEach((b,i)=>b.onclick=()=>{
    if($('doc')) $(toc[i].id).scrollIntoView({block:'start'})
    if($('source')) {
      const el=$('source'), offset=draft.split('\n').slice(0,toc[i].line).join('\n').length
      el.focus();el.setSelectionRange(offset,offset)
      el.scrollTop=el.scrollHeight*offset/Math.max(1,draft.length)
    }
    links.forEach(x=>x.classList.toggle('active',x===b))
  })
  if($('doc'))$('doc').onscroll=()=>{
    let sel=0
    toc.forEach((x,i)=>{if($(x.id).getBoundingClientRect().top<=$('doc').getBoundingClientRect().top+50) sel=i})
    links.forEach((x,i)=>x.classList.toggle('active',i===sel))
  }
}
const colors={Speed:'#27f5fa',Tricks:'#c08cff',Blasts:'#ff8b3d',Shots:'#fff4d6',Shock:'#6f9dff',Salvage:'#ffbc32'}
function glyph(id,size) {
  const svg=(db.icons[id]||[]).map(stroke=>{
    const faint=stroke[0]==='~', [kind,...v]=stroke.slice(faint?1:0)
    let shape=''
    if(kind==='p')shape='<polygon fill="currentColor" points="'+v.join(' ')+'"/>'
    if(kind==='l')shape='<polyline stroke-width="'+v[0]+'" points="'+v.slice(1).join(' ')+'"/>'
    if(kind==='c'||kind==='o')shape='<circle cx="'+v[0]+'" cy="'+v[1]+'" r="'+v[2]+'" '+(kind==='c'?'fill="currentColor"':'stroke-width="'+v[3]+'"')+'/>'
    if(kind==='a'){
      const pt=a=>(v[0]+v[2]*Math.cos(a*Math.PI/180))+' '+(v[1]+v[2]*Math.sin(a*Math.PI/180))
      shape='<path stroke-width="'+v[5]+'" d="M '+pt(v[3])+' A '+v[2]+' '+v[2]+' 0 '+(Math.abs(v[4]-v[3])>180?1:0)+' '+(v[4]>v[3]?1:0)+' '+pt(v[4])+'"/>'
    }
    return faint?'<g opacity=".45">'+shape+'</g>':shape
  }).join('')
  return '<svg aria-hidden="true" width="'+size+'" height="'+size+'" viewBox="-1.12 -1.12 2.24 2.24" fill="none" stroke="currentColor" stroke-width=".01" stroke-linecap="round" stroke-linejoin="round">'+svg+'</svg>'
}
function preview(id,c,n) {
  const fill=(s,bonus=false)=>esc(s).replace(/\{(\w+)\}(%?)/g,(_,k,unit)=>{
    const values=c.stats[k]
    if(!Array.isArray(values)) return '{'+esc(k)+'}'+unit
    const now=esc(values[Math.min(n,values.length)-1])+unit
    const old=esc(values[Math.min(n-1,values.length)-1])+unit
    if(bonus||old===now) return now
    return (n>1?'<s>'+old+'</s> ':'')+'<strong>'+now+'</strong>'
  })
  const color=colors[c.family]||'#7de38d'
  return '<div class="game"><div class="row"><span style="color:'+color+'">'+esc(c.family)+'</span><span>'+esc(c.rarity===c.family||c.rarity==="Common"?"":c.rarity)+'</span></div><div style="color:'+color+'">'+glyph(id,77)+'</div><h2>'+esc(c.name)+'</h2><p>'+fill(c.text)+'</p>'+
    (c.bonus&&n===c.levels?'<p class="bonus">'+fill(c.bonus,true)+'</p>':'')+'<footer>'+(c.levels>1?'Level '+n+' / '+c.levels:'')+'</footer></div>'
}
function rankButtons(c,n) {
  return Array.from({length:c.levels},(_,i)=>'<button class="'+(i+1===n?'active':'')+'" aria-label="Level '+(i+1)+'">'+(i+1)+'</button>').join('')
}
function upgrades() {
  app.innerHTML='<aside><div><div class="row"><h2>Upgrades</h2><small id="count"></small></div><input type="search" id="search" aria-label="Search upgrades" placeholder="Find a card or effect"><select id="filter" aria-label="Filter upgrades"></select></div><div id="list"></div></aside><section class="workspace" id="editor"></section>'
  const families=[...new Set(Object.values(db.cards).map(c=>c.family))]
  $('filter').innerHTML=options([['','All families'],['Evolution','Evolutions'],...families.map(f=>[f,f])],family)
  $('search').value=query
  $('search').oninput=()=>{query=$('search').value;listCards()}
  $('filter').onchange=()=>{family=$('filter').value;listCards()}
  listCards()
  editCard()
  $('list').querySelector('.active')?.scrollIntoView({block:'nearest'})
}
function listCards() {
  const found=sorted().filter(id=>{
    const c=db.cards[id]
    return (!family||c.family===family||c.rarity===family) && [c.name,c.text,c.bonus,c.family,c.rarity].join(' ').toLowerCase().includes(query.toLowerCase())
  })
  $('count').textContent=found.length+' items'
  $('list').innerHTML=found.map(id=>{
    const c=db.cards[id]
    return '<button data-id="'+id+'" class="'+(id===card?'active':'')+'">'+glyph(id,23)+'<span>'+esc(c.name)+'<small>'+esc(c.family)+(c.family===c.rarity?'':' · '+esc(c.rarity))+'</small></span></button>'
  }).join('')||'<p class="helper">No matching cards.</p>'
  $('list').querySelectorAll('button').forEach(b=>b.onclick=()=>{
    if(card===b.dataset.id||!leave())return
    card=b.dataset.id;rank=1;listCards();editCard()
  })
}
const labels={cadence:'Shot interval ×',power:'Damage ×',interval:'Darts per volley',cooldown:'Cooldown (s)',duration:'Duration (s)',radius:'Radius (m)',impulse:'Launch (m/s)',range_m:'Range (m)',refund_seconds:'Time returned (s)',weight:'Offer weight (%)',guard_pct:'Damage reduction (%)'}
function human(key) {
  const text=key.replace('_pct',' (%)').replaceAll('_',' ')
  return labels[key]||text[0].toUpperCase()+text.slice(1)
}
function numeric(key,n,i=0,cls='') {
  const [min,max,step]=db.limits[key]||db.limits.default
  return '<input class="'+cls+'" required type="number" aria-label="'+human(key)+' '+(i+1)+'" data-stat="'+key+'" data-index="'+i+'" min="'+min+'" max="'+max+'" step="'+step+'" value="'+n+'">'
}
function editCard() {
  draft=structuredClone(db.cards[card])
  const c=draft, weighted='weight' in c
  const stats=keys(c.stats).map(k=>{
    const values=c.stats[k].slice()
    if(values.length===2 && c.levels===3) values.push(values[1])
    return '<div class="row"><span>'+human(k)+'</span>'+values.map((n,i)=>numeric(k,n,i,values.length===1?'single':'')).join('')+'</div>'
  }).join('')
  $('editor').innerHTML='<div class="titlebar"><span class="muted">'+esc(c.family)+' / '+esc(card)+'</span><button class="outline" id="compare">Compare with…</button></div>'+
    '<div class="controls"><form id="fields"><h1>Card settings</h1><label>Name<input required maxlength="36" data-field="name" value="'+esc(c.name)+'"></label>'+
    (weighted?'<div class="fields"><label>Rarity<select data-field="rarity">'+options(['Common','Rare','Legendary'].map(x=>[x,x]),c.rarity)+'</select></label><label>Offer weight (%)'+numeric('weight',c.weight)+'</label></div><p class="helper">100 uses the usual draw weight for this rarity. Set 0 to remove this card from draws.</p>':'')+
    '<div class="stats"><h2>Balance</h2>'+(c.levels>1?'<div class="row"><small></small><small>Level 1</small><small>Level 2</small><small>Level 3</small></div>':'')+stats+
    (c.levels>1?'<p class="helper">Full-width fields apply to all levels that use the effect.</p>':'')+'</div>'+
    '<label>Card text<textarea rows="4" required maxlength="260" data-field="text">'+esc(c.text)+'</textarea></label>'+
    (c.bonus?'<label>Final level bonus<textarea maxlength="150" required data-field="bonus">'+esc(c.bonus)+'</textarea></label>':'')+
    '<p class="helper">Keep the values in braces. Available fields include '+keys(c.stats).map(k=>'{'+k+'}').join(', ')+'.</p></form>'+
    '<section class="preview"><div class="row"><h3>Preview</h3><div class="switch" id="ranks"></div></div><div id="sample"></div><p class="helper">Restart the local game after saving to load changes.</p></section></div>'
  $('fields').onsubmit=e=>{e.preventDefault();save()}
  $('fields').oninput=e=>{
    const el=e.target
    if(!(el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement || el instanceof HTMLSelectElement)) return
    const {stat,field,index}=el.dataset
    if(field)draft[field]=el.value
    else if(el instanceof HTMLInputElement && stat==='weight')draft.weight=el.valueAsNumber
    else if(el instanceof HTMLInputElement && stat) {
      const row=draft.stats[stat]
      if(row.length===2)row.push(row[1])
      row[index]=el.value===''?'…':el.valueAsNumber
      if(db.cards[card].stats[stat].length===2 && row[2]===row[1])row.pop()
    }
    changed(JSON.stringify(draft)!==JSON.stringify(db.cards[card]))
    renderPreview()
  }
  $('compare').onclick=()=>{
    if(!leave())return
    compareWith(card,rank)
    page='compare';render()
  }
  renderPreview()
}
function renderPreview() {
  $('sample').innerHTML=preview(card,draft,rank)
  $('ranks').innerHTML=rankButtons(draft,rank)
  $('ranks').querySelectorAll('button').forEach(b=>b.onclick=()=>{rank=Number(b.textContent);renderPreview()})
}
async function start() {
  try {
    const result=await fetch('/api')
    db=await result.json()
    if(!result.ok)throw Error(db.error)
    app.removeAttribute('aria-busy')
    render()
    loadRecorded()
  } catch(e) {app.textContent='Could not open the workspace. '+e.message}
}
window.addEventListener('DOMContentLoaded',start)
