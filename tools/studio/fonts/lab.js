const fonts = [
  ['Barlow','Barlow Semi Condensed','ExtraBold Italic · Original'],
  ['RacingSansOne','Racing Sans One','Regular'],
  ['ChakraPetch','Chakra Petch','Bold'],
  ['Anton','Anton','Regular'],
  ['Audiowide','Audiowide','Regular'],
  ['BlackOpsOne','Black Ops One','Regular'],
  ['SairaCondensed','Saira Condensed','Black'],
  ['Bungee','Bungee','Regular'],
  ['Michroma','Michroma','Regular'],
  ['ArchivoBlack','Archivo Black','Regular'],
  ['Goldman','Goldman','Bold'],
  ['Silkscreen','Silkscreen','Bold'],
  ['AlfaSlabOne','Alfa Slab One','Regular'],
  ['SpaceMono','Space Mono','Bold Italic'],
  ['Staatliches','Staatliches','Regular'],
  ['BowlbyOneSC','Bowlby One SC','Regular'],
  ["Tomorrow", "Tomorrow", "ExtraBold Italic", "Shortlist"],
  ["Changa", "Changa", "ExtraBold", "Shortlist"],
  ["Exo2", "Exo 2", "Black Italic", "Shortlist"],
  ["Kanit", "Kanit", "Black Italic", "Shortlist"],
  ["BigShoulders", "Big Shoulders Display", "Black", "Shortlist"],
  ["Unbounded", "Unbounded", "ExtraBold", "Shortlist"],
  ["Tourney", "Tourney", "Black Italic", "Shortlist"],
  ["Anybody", "Anybody", "ExtraBold Italic", "Shortlist"],
  ["AzeretMono", "Azeret Mono", "ExtraBold", "Shortlist"],
  ["Bricolage", "Bricolage Grotesque", "ExtraBold", "Shortlist"],
  ["Ostrich", "Ostrich Sans", "Black", "Independent"],
  ["Junction", "Junction", "Bold", "Independent"],
  ["ZeroProto", "0xProto", "Regular", "Independent"],
  ["Hack", "Hack", "Bold Italic", "Independent"],
  ["Doto", "Doto", "Black", "Arcade"],
  ["Handjet", "Handjet", "ExtraBold", "Arcade"],
  ["Jersey10", "Jersey 10", "Regular", "Arcade"],
  ["Monoton", "Monoton", "Regular", "Arcade"],
  ["Wallpoet", "Wallpoet", "Regular", "Arcade"],
  ["Zilla", "Zilla Slab Highlight", "Bold", "Arcade"],
  ["Pirata", "Pirata One", "Regular", "Arcade"],
  ["Tektur", "Tektur", "Black", "Technical"],
  ["Oxanium", "Oxanium", "ExtraBold", "Technical"],
  ["Gugi", "Gugi", "Regular", "Technical"],
  ["Iceland", "Iceland", "Regular", "Technical"],
  ["Kdam", "Kdam Thmor Pro", "Regular", "Technical"],
  ["NovaSquare", "Nova Square", "Regular", "Technical"],
  ["Sarpanch", "Sarpanch", "Black", "Technical"],
  ["Syncopate", "Syncopate", "Bold", "Technical"],
  ["Turret", "Turret Road", "ExtraBold", "Technical"],
  ["ZenDots", "Zen Dots", "Regular", "Technical"],
  ["FugazOne", "Fugaz One", "Regular", "Display"],
  ["Keania", "Keania One", "Regular", "Display"],
  ["Krona", "Krona One", "Regular", "Display"],
  ["Passion", "Passion One", "Bold", "Display"],
  ["Quantico", "Quantico", "Bold Italic", "Display"],
  ["Russo", "Russo One", "Regular", "Display"],
  ["Squada", "Squada One", "Regular", "Display"]
];
const $ = id => document.getElementById(id);
const icons = {
  heart:'M12 21 3 12C-3 5 6-1 12 6 18-1 27 5 21 12Z',
  prev:'m15 5-7 7 7 7', next:'m9 5 7 7-7 7',
  shuffle:'M3 6h3c5 0 7 12 12 12h3m-3-3 3 3-3 3M3 18h3q2 0 4-3m4-6q2-3 4-3h3m-3-3 3 3-3 3',
  expand:'M9 4H4v5m11-5h5v5M4 15v5h5m11-5v5h-5',
  close:'m5 5 14 14M19 5 5 19', tick:'m4 12 5 5 11-11'
};
function icon(key, fill=false) {
  return '<svg aria-hidden="true" viewBox="0 0 24 24" fill="'+(fill?'currentColor':'none')+'" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="'+icons[key]+'"/></svg>';
}
for(const id of ['prev','next','shuffle','expand','close']) $(id).insertAdjacentHTML('afterbegin',icon(id));
let saved = new Set();
try {
  const stored = JSON.parse(localStorage.getItem('vagrant-favorites') || '[]');
  saved = new Set(fonts.filter(f => stored.includes(f[0])).map(f => f[0]));
} catch {}
const views = {win:'Victory',loss:'Defeat',build:'Build'};
const params = new URLSearchParams(location.hash.slice(1));
let view = Object.hasOwn(views,params.get('screen')) ? params.get('screen') : 'win';
let index = fonts.findIndex(f=>f[0]===params.get('font'));
const sets = {
  New: row => !!row[3],
  All: () => true,
  Original: row => !row[3]
};
for(const group of new Set(fonts.map(row=>row[3]).filter(Boolean))){
  sets[group]=row=>row[3]===group;
}
const picker=$('collection');
for(const [key,match] of Object.entries(sets)){
  const count=fonts.filter(match).length;
  const label=key==='New'?'New fonts':key==='All'?'All fonts':key==='Original'?'Original set':key;
  picker.add(new Option(label+' · '+count,key));
}
const requested=params.get('set');
if(index<0) index=fonts.findIndex(sets.New);
picker.value=Object.hasOwn(sets,requested) && sets[requested](fonts[index])
  ? requested : fonts[index][3]?'New':'All';
picker.onchange=()=>{
  onlySaved=false;
  bag=[];
  select(pool()[0]);
};
let onlySaved = false, comparing = false, bag = [];
const path = i => fonts[i][0]+'-'+view+'.webp';
const choices = fonts.map(([key,title,style],i)=>{
  const b = document.createElement('button');
  b.className='choice';
  b.innerHTML='<img src="'+key+'.png" alt="" width="82" height="36"><span>'+title+'<span class="sub">'+style+'</span></span><i></i>';
  b.onclick=()=>{select(i); if(matchMedia('(max-width:850px)').matches) window.scrollTo(0,0)};
  $('list').append(b);
  return b;
});
function pool(){
  return fonts.map((_,i)=>i).filter(i=>onlySaved ? saved.has(fonts[i][0]) : sets[picker.value](fonts[i]));
}
function compare(on){
  comparing=on;
  const i=on?0:index;
  $('shot').src=path(i);
  $('shot').alt=views[view]+' in '+fonts[i][1];
  $('tag').hidden=i!==0;
  $('compare').classList.toggle('active',on);
}
function select(i){
  index=i;
  compare(false);
  const [key,title,style]=fonts[index];
  const liked=saved.has(key);
  $('name').textContent=title;
  $('detail').textContent=style;
  $('favorite').innerHTML=icon('heart',liked);
  $('favorite').setAttribute('aria-pressed',liked);
  $('favorite').setAttribute('aria-label',liked?'Remove favorite':'Save favorite');
  $('saved').innerHTML=icon('heart',onlySaved)+'Saved '+saved.size;
  $('saved').setAttribute('aria-pressed',onlySaved);
  $('saved').disabled=!saved.size;
  picker.hidden=onlySaved;
  $('savedTitle').hidden=!onlySaved;
  $('compare').disabled=!index;
  document.querySelectorAll('[data-view]').forEach(b=>b.setAttribute('aria-pressed',view===b.dataset.view));
  const available=pool();
  for (const id of ['prev','next','shuffle']) $(id).disabled=available.length<2;
  choices.forEach((b,n)=>{
    b.style.display=available.includes(n)?'':'none';
    b.setAttribute('aria-pressed',i===n);
    b.querySelector('i').innerHTML=i===n?icon('tick'):saved.has(fonts[n][0])?icon('heart',true):'';
  });
  const list=$('list'), r=choices[i].getBoundingClientRect(), box=list.getBoundingClientRect();
  if(r.top<box.top || r.bottom>box.bottom) list.scrollTop+=r.top-box.top-8;
  try { history.replaceState(null,'','#font='+key+'&screen='+view+'&set='+picker.value); } catch {}
  new Image().src=path(0);
  new Image().src=path(available[(available.indexOf(i)+1)%available.length]);
}
document.querySelectorAll('[data-view]').forEach(b=>b.onclick=()=>{view=b.dataset.view;select(index)});
$('favorite').onclick=()=>{
  const key=fonts[index][0];
  if(saved.has(key)) saved.delete(key); else saved.add(key);
  try {localStorage.setItem('vagrant-favorites',JSON.stringify([...saved]))} catch {}
  if(!saved.size) onlySaved=false;
  bag=[];
  select(pool().includes(index)?index:pool()[0]);
};
$('saved').onclick=()=>{
  onlySaved=!onlySaved;
  bag=[];
  select(pool().includes(index)?index:pool()[0]);
};
function step(d){
  const p=pool();
  select(p[(p.indexOf(index)+d+p.length)%p.length]);
}
$('next').onclick=()=>step(1);
$('prev').onclick=()=>step(-1);
$('shuffle').onclick=()=>{
  bag=bag.filter(i=>i!==index);
  if(!bag.length) bag=pool().filter(i=>i!==index);
  select(bag.splice(Math.floor(Math.random()*bag.length),1)[0]);
};
const hold=$('compare');
hold.onpointerdown=e=>{hold.setPointerCapture(e.pointerId);compare(true)};
hold.onlostpointercapture=hold.onpointercancel=window.onblur=()=>{if(comparing)compare(false)};
hold.oncontextmenu=e=>e.preventDefault();
hold.onkeydown=e=>{if([' ','Enter'].includes(e.key))compare(true)};
hold.onkeyup=hold.onblur=()=>{if(comparing)compare(false)};
const dialog=document.querySelector('dialog');
$('enlarge').onclick=()=>{
  $('zoomLabel').textContent=fonts[index][1]+' · '+views[view];
  $('zoom').src=path(index);
  $('zoom').alt=$('shot').alt;
  dialog.showModal();
  const pan=$('pan');
  pan.scrollLeft=(pan.scrollWidth-pan.clientWidth)/2;
  pan.scrollTop=(pan.scrollHeight-pan.clientHeight)/2;
};
$('close').onclick=()=>dialog.close();
window.onkeydown=e=>{
  if(dialog.open || e.altKey || e.metaKey || e.ctrlKey) return;
  if(e.key==='ArrowRight') step(1);
  if(e.key==='ArrowLeft') step(-1);
};
select(index);
