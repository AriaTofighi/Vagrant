// Evolution paths, the class parts they belong to, and experience and offer settings.
let path = '', tierShown = 0

// Each entry is one record in evolutions.gd or classes.gd.
function records() {
  const slots = [...new Set(Object.values(db.evolutions.data).map(p=>p.slot))]
  const paths = slots.flatMap(slot => keys(db.evolutions.data).filter(id=>db.evolutions.data[id].slot===slot)
    .map(id=>({key:'evolution:'+id, kind:'evolution', id, slot, name:db.evolutions.data[id].owner, group:slot+' evolutions'})))
  const parts = keys(db.parts.data).map(id=>({key:'part:'+id, kind:'part', id, name:db.parts.data[id].name,
    slot:paths.find(p=>p.name===db.parts.data[id].name)?.slot||'', group:'Class abilities'}))
  return [...paths, ...parts]
}
const store = kind => kind==='part' ? db.parts : db.evolutions

function evolutions() {
  const all=records()
  if(!all.some(r=>r.key===path)) path=all[0].key
  app.innerHTML='<aside><div><div class="row"><h2>Evolutions</h2><small>'+keys(db.evolutions.data).length+' paths</small></div></div><div id="list"></div></aside><section class="workspace" id="editor"></section>'
  let group=''
  $('list').innerHTML=all.map(r=>{
    const heading=r.group===group?'':'<h3>'+esc(r.group)+'</h3>'
    group=r.group
    return heading+'<button data-key="'+esc(r.key)+'" class="'+(r.key===path?'active':'')+'">'+glyph(r.id,23)+'<span>'+esc(r.name)+'</span></button>'
  }).join('')
  buttons('#list button').forEach(b=>b.onclick=()=>{
    if(path===b.dataset.key||!leave()) return
    path=b.dataset.key;tierShown=0;evolutions()
  })
  editPath(all.find(r=>r.key===path))
}

function editPath(record) {
  draft=structuredClone(store(record.kind).data[record.id])
  const steps=record.kind==='part'?[draft]:draft.tiers
  const users=keys(db.classes).filter(id=>[db.classes[id].exploit,db.classes[id].movement,db.classes[id].passive].includes(record.id))
  const owner=record.kind==='part'||record.slot!=='Weapon'?'Class: '+users.map(id=>db.classes[id].name).join(', '):'Any class with this weapon'
  $('editor').innerHTML='<div class="titlebar"><span class="muted">'+esc(record.group)+' / '+esc(record.id)+'</span><span class="muted">'+esc(owner)+'</span></div>'+
    '<div class="controls"><form id="fields"><h1>'+esc(record.name)+'</h1>'+steps.map((step,i)=>'<div class="tier" data-tier="'+i+'">'+
      (record.kind==='part'?'':'<h2>Tier '+(i+1)+'</h2><label>Name<input required maxlength="36" data-field="name" value="'+esc(step.name)+'"></label>')+
      '<label>Text<textarea rows="3" required maxlength="260" data-field="text">'+esc(step.text)+'</textarea></label>'+
      '<div class="fields">'+keys(step.stats).map(k=>'<label>'+esc(human(k))+(step.text.includes('{'+k+'}')?'':' · not in the text')+numeric(k,step.stats[k],0,'',db.pathLimits,human(k))+'</label>').join('')+'</div>'+
      '<p class="helper">Available fields include '+keys(step.stats).map(k=>'{'+esc(k)+'}').join(', ')+'.</p></div>').join('')+
    (record.kind==='part'?'<p class="helper">Evolution paths use this name to find the ability, so change it in the source.</p>':'<p class="helper">Tiers are taken in order, and each keeps what came before.</p>')+'</form>'+
    '<section class="preview"><div class="row"><h3>Preview</h3><div class="switch" id="ranks"></div></div><div id="sample"></div><p class="helper">Restart the local game after saving to load changes.</p></section></div>'
  const show=()=>{
    const step=steps[tierShown]
    $('sample').innerHTML=preview(record.id,{...step,bonus:'',levels:1,family:record.slot,rarity:record.kind==='part'?'Base':'Tier '+(tierShown+1),
      stats:Object.fromEntries(keys(step.stats).map(k=>[k,[step.stats[k]]]))},1)
    $('ranks').innerHTML=steps.length>1?rankButtons({levels:steps.length},tierShown+1,'Tier'):''
    buttons('#ranks button').forEach(b=>b.onclick=()=>{tierShown=Number(b.textContent)-1;show()})
  }
  $('fields').onsubmit=e=>{e.preventDefault();save()}
  $('fields').oninput=e=>{
    const el=e.target
    if(!(el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement)) return
    tierShown=Number(el.closest('.tier').getAttribute('data-tier'))
    const step=steps[tierShown]
    if(el.dataset.field) step[el.dataset.field]=el.value
    else if(el instanceof HTMLInputElement) step.stats[el.dataset.stat]=el.value===''?'…':el.valueAsNumber
    changed(JSON.stringify(draft)!==JSON.stringify(store(record.kind).data[record.id]))
    show()
  }
  show()
}

// --- Levels ---------------------------------------------------------------

const settings = {
  max_level:['Highest level',''], first_step:['Experience for level 2',''], step_growth:['Extra experience for each later level',''],
  agent_share:['Agent share','The part of a Space\'s experience that its Agent pays. 0.2 is 20%. The last Agent pays none.'],
  effect_growth:['Effect growth per level','How much stronger Exploits, blasts and shocks get. 0.04 is 4%.'],
  owned_pull:['Owned upgrade weight ×','How many times as often an owned upgrade comes up.'],
  tag_pull:['Weight for each shared tag','Added for each tag the build already has, up to 3. 0.2 is 20%.'],
}

function levelSettings() {
  draft=structuredClone(db.levels.data)
  const numbers=list=>list.split(',').map(x=>x.trim()).filter(Boolean).map(Number)
  const weights=field=>'<div class="fields three">'+keys(draft[field]).map(k=>'<label>'+esc(k)+' <span data-share="'+field+':'+esc(k)+'"></span>'+
    numeric(field,draft[field][k],0,'',db.levelLimits,k).replace('data-stat','data-key="'+esc(k)+'" data-stat')+'</label>').join('')+'</div>'
  app.innerHTML='<section class="workspace wide"><div class="controls"><form id="fields"><h1>Levels and offers</h1>'+
    '<div class="stats"><h2>Experience</h2><div class="fields">'+keys(settings).map(k=>'<label>'+esc(settings[k][0])+numeric(k,draft[k],0,'',db.levelLimits,settings[k][0])+(settings[k][1]?'<small>'+esc(settings[k][1])+'</small>':'')+'</label>').join('')+'</div>'+
    '<label>Levels that give an evolution point<input required data-list="points_at" value="'+esc(draft.points_at.join(', '))+'"></label></div>'+
    '<div class="stats"><h2>Rarity weights</h2>'+weights('rarity')+'</div>'+
    '<div class="stats"><h2>Family weights</h2>'+weights('family')+'<p class="helper">Each card rolls its rarity, then its family, then the upgrade. The shares are for builds that can still take every kind.</p></div>'+
    '<div class="stats"><h2>Target levels</h2>'+keys(draft.plans).map(k=>'<label>'+esc(k[0].toUpperCase()+k.slice(1))+' · '+esc(draft.plans[k].spaces.join(', '))+'<input required data-plan="'+esc(k)+'" value="'+esc(draft.plans[k].targets.join(', '))+'"></label>').join('')+
    '<p class="helper">The level each Space ends at, in order. The number of Spaces and their names need source edits.</p></div></form>'+
    '<section class="preview"><h3>What this pays</h3><div id="sample"></div><p class="helper">Restart the local game after saving to load changes.</p></section></div></section>'
  const show=()=>{
    const d=draft
    for(const field of ['rarity','family']) for(const k of keys(d[field])) {
      const total=Object.values(d[field]).reduce((a,b)=>a+(b||0),0)
      document.querySelector('[data-share="'+field+':'+k+'"]').textContent=total?Math.round(1000*(d[field][k]||0)/total)/10+'%':''
    }
    // The same sums as levels.gd.
    const needed=level=>{
      const before=Math.min(Math.max(level,1),d.max_level)-1
      return d.first_step*before+d.step_growth*before*(before-1)/2
    }
    const count=n=>Number.isFinite(n)?n.toLocaleString():'—'
    $('sample').innerHTML=keys(d.plans).map(k=>{
      const {spaces,targets}=d.plans[k]
      return '<h3>'+esc(k[0].toUpperCase()+k.slice(1))+'</h3><table><thead><tr><th>Space</th><th>Level</th><th>Experience</th><th>Agent pays</th><th>Points</th></tr></thead><tbody>'+
        spaces.map((space,i)=>{
          const pays=needed(targets[i])-(i?needed(targets[i-1]):0)
          return '<tr><td>'+esc(space)+'</td><td>'+count(targets[i])+'</td><td>'+count(pays)+'</td><td>'+count(i===spaces.length-1?0:Math.round(pays*d.agent_share))+'</td><td>'+d.points_at.filter(at=>at<=targets[i]).length+'</td></tr>'
        }).join('')+'</tbody></table>'
    }).join('')
  }
  $('fields').onsubmit=e=>{e.preventDefault();save()}
  $('fields').oninput=e=>{
    const el=e.target
    if(!(el instanceof HTMLInputElement)) return
    const {stat,key,list,plan}=el.dataset
    if(list) draft[list]=numbers(el.value)
    else if(plan) draft.plans[plan].targets=numbers(el.value)
    else if(key) draft[stat][key]=el.valueAsNumber
    else draft[stat]=el.valueAsNumber
    changed(JSON.stringify(draft)!==JSON.stringify(db.levels.data))
    show()
  }
  show()
}

async function saveProgress() {
  if(page==='levels') {
    const result=await commit({kind:'levels',version:db.levels.version,record:draft})
    if(result) db.levels={version:result.version,data:structuredClone(draft)}
    return result
  }
  const record=records().find(r=>r.key===path), target=store(record.kind)
  const result=await commit({kind:record.kind,id:record.id,version:target.version,record:draft})
  if(!result) return
  target.version=result.version
  target.data[record.id]=structuredClone(draft)
  return result
}
