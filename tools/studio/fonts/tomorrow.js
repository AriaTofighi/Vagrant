const screens=[
 ['menu','Menu','Main menu','The custom Tomorrow wordmark keeps the gold doorway in the second A. Menu items use SemiBold with tighter spacing.'],
 ['solo','Solo','Run setup','ExtraBold Italic for the page title, SemiBold for choices and Medium for smaller labels.'],
 ['hud','HUD','Gameplay','Bold Italic for health and ammunition. The wave announcement uses ExtraBold Italic.'],
 ['upgrade','Upgrades','Upgrade cards','ExtraBold Italic for names and Medium for descriptions. Card titles use 28 instead of 32 to keep the level on the same line.'],
 ['win','Victory','Victory','Compare the grade and heading in ExtraBold Italic, stats in Bold Italic and actions in SemiBold.'],
 ['loss','Defeat','Defeat','The same type hierarchy on a shorter results screen without the rank badge.'],
 ['build','Build','Build summary','Medium for the upgrade list and SemiBold for the actions.']
];
const el=id=>document.getElementById(id);
let current=Math.max(0,screens.findIndex(s=>s[0]===location.hash.slice(1))), modern=true;
const stage=el('stage'), img=el('preview');
function zoom(on){
 stage.classList.toggle('zoom',on);
 el('zoomButton').textContent=on?'Fit':'Zoom in';
 stage.scrollLeft=(stage.scrollWidth-stage.clientWidth)/2;
 stage.scrollTop=(stage.scrollHeight-stage.clientHeight)/2;
}
function render(){
 const [key,label,title,note]=screens[current];
 const url=variant=>'tour-'+variant+'-'+key+'.webp';
 img.src=url(modern?'tomorrow':'game');
 img.alt=title+' · '+(modern?'Tomorrow':'original');
 new Image().src=url(modern?'game':'tomorrow');
 el('after').setAttribute('aria-pressed',modern);
 el('before').setAttribute('aria-pressed',!modern);
 tabs.forEach((button,i)=>button.setAttribute('aria-pressed',i===current));
 el('caption').textContent=(current+1)+' / '+screens.length+' · '+title;
 el('info').textContent=modern?note:'Current in-game typography and layout. Choose Tomorrow to compare.';
 try{history.replaceState(null,'','#'+key)}catch{}
}
function go(i){current=(i+screens.length)%screens.length;zoom(false);render()}
const tabs=screens.map((s,i)=>{
 const button=document.createElement('button');
 button.textContent=s[1];button.onclick=()=>go(i);
 document.querySelector('.screens').append(button);
 return button;
});
el('after').onclick=()=>{modern=true;render()};
el('before').onclick=()=>{modern=false;render()};
el('zoomButton').onclick=img.onclick=()=>zoom(!stage.classList.contains('zoom'));
el('back').onclick=()=>go(current-1);
el('forward').onclick=()=>go(current+1);
window.onkeydown=e=>{
 if(e.key==='ArrowRight')go(current+1);
 if(e.key==='ArrowLeft')go(current-1);
 if(e.key==='Escape')zoom(false);
};
render();
