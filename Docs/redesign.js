const removed=new Set()
const rules=[
 {from:'voice pen',to:'VoicePen',hits:42,days:0},
 {from:'swift ui',to:'SwiftUI',hits:17,days:1},
 {from:'web kit',to:'WebKit',hits:3,days:96}
]
const models=[
 {name:'Whisper',seconds:5.82},
 {name:'GigaAM',seconds:3.2},
 {name:'Nemotron',seconds:4.7}
]
let ready=0,loading=-1,notice,buffer='',selection=''
const pose=n=>'<i aria-hidden="true" class="pose" style="background-position:'+n%3*50+'% '+(n>2?100:0)+'%"></i>'
const emptyArt=(n,msg)=>'<div class="empty">'+pose(n)+msg+'</div>'
const stampFor=i=>'Dec '+(i<2?25:24)+', 2026 · '+times[i]+' MSK'
const firstMatch=()=>texts.findIndex((t,i)=>(view!==2||!removed.has(i))&&t.toLowerCase().includes(query.trim().toLowerCase()))
const escapeText=value=>String(value).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const trend=(a,b)=>b?(a>b?'+':'')+Math.round(100*(a/b-1))+'%':'—'
function notify(msg,check=false){
 clearTimeout(notice)
 const el=$('toast')
 el.innerHTML=(check?'<svg viewBox="0 0 12 12"><path d="M0 5h2v2h2v2h1V7h2V5h2V3h3v2h-1v2H9v2H7v2H3V9H1V7H0z"/></svg>　':'')+escapeText(msg)
 el.hidden=false
 notice=setTimeout(()=>el.hidden=true,2300)
}
function sheet(title,body){
 const d=document.createElement('dialog')
 d.className='skin dialog'+(light?' light':'')
 d.lang='en'
 d.setAttribute('aria-label',title)
 d.innerHTML='<div class="row"><h2>'+title+'</h2><button aria-label="Close" title="Close (Esc)">✕</button></div>'+body
 document.body.append(d)
 d.onclose=()=>d.remove()
 d.querySelector('button').onclick=()=>d.close()
 d.showModal()
 return d
}
function picker(quick){
 const choices=quick?texts.flatMap((t,i)=>removed.has(i)?[]:[[t,(i<2?'Today ':'Yesterday ')+times[i],()=>insert(t),stampFor(i)]]):[
  ['Quick History','⌃⇧H',()=>picker(true)],
  ...['Activity','Meetings','Dictations','Settings','Dictionary','Models'].map((name,i)=>[name,['⌘1','⌘2','⌘3','⌘,','',''][i],()=>selectView(i)]),
  ...groups.map(([group])=>['Settings · '+group,'',()=>{selectView(3);$('prefSearch').value=group;$('prefSearch').oninput()}]),
  ...models.map((m,i)=>['Load '+m.name,'Models',()=>{selectView(5);loadModel(i)}]),
  ['Add to Dictionary','',()=>addRule('')],
  ['Share activity','PNG',()=>{selectView(0);shareImage()}],
  ['About VoicePen','',about],
  [recording?'Show meeting recording':'Record meeting',recording?'':'⌘R',()=>{surface(false);if(recording){expanded=true;showBeacon()}else $('rec').click()}]
 ]
 const d=sheet(quick?'Quick History':'Commands','<input type="search" aria-label="Filter" placeholder="'+(quick?'Search recent dictations':'Search commands and settings')+'"><div class="results"></div><footer>↑ ↓　Navigate　　 ↵　'+(quick?'Insert　　 ⌘C　Copy':'Run')+'　　 Esc　Close</footer>')
 const input=d.querySelector('input'),list=d.querySelector('.results')
 let active=0,items=[]
 function choose(i){
  if(!items[i])return
  d.close()
  items[i][2]()
  if(!document.querySelector('dialog[open]'))$('stage').scrollIntoView({block:'nearest'})
 }
 function highlight(i){
  if(!items.length)return
  active=(i+items.length)%items.length
  Array.from(list.children).forEach((el,j)=>el.classList.toggle('active',j===active))
  list.children[active].scrollIntoView({block:'nearest'})
  input.setAttribute('aria-activedescendant','option-'+active)
 }
 input.oninput=()=>{
  items=choices.filter(([title])=>title.toLowerCase().includes(input.value.toLowerCase().trim()))
  list.innerHTML=items.map(([t,h,,stamp])=>'<button title="'+(stamp||h)+'">'+escapeText(t)+'<kbd>'+h+'</kbd></button>').join('')||emptyArt(quick&&!choices.length?0:2,quick&&!choices.length?'No dictations yet':'No matches')
  Array.from(list.children).forEach((b,i)=>{b.id='option-'+i;b.onclick=()=>choose(i);b.onmouseenter=()=>highlight(i)})
  highlight(0)
 }
 d.onkeydown=e=>{
  if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();highlight(active+(e.key==='ArrowDown'?1:-1))}
  if(e.key==='Enter'&&e.target===input){e.preventDefault();choose(active)}
  if(quick&&(e.metaKey||e.ctrlKey)&&e.code==='KeyC'&&items[active]){e.preventDefault();d.close();copyText(items[active][0])}
 }
 input.oninput()
 input.focus()
}
function insert(t){
 surface(true)
 const field=$('target')
 field.focus()
 field.setRangeText(t,field.selectionStart,field.selectionEnd,'end')
 field.scrollIntoView({block:'nearest'})
 notify('Inserted in Editor',true)
}
function copyText(t){
 buffer=t
 $('pasteDemo').hidden=false
 notify('Copied to demo clipboard',true)
}
function takeActions(i){
 return '<div class="actions" data-index="'+i+'"><button title="Copy (⌘C)">Copy</button><button title="Insert Again">Insert Again</button><button title="Delete (⌫)">Delete</button></div>'
}
function removeTake(i){
 const d=sheet('Delete dictation?','<p>'+escapeText(texts[i])+'</p><div class="row"><button class="soft">Cancel</button><button class="danger">Delete</button></div>')
 d.querySelector('.soft').onclick=()=>d.close()
 d.querySelector('.danger').onclick=()=>{
  d.close()
  removed.add(i)
  if(entry===i)entry=firstMatch()
  library=true;details=false;render()
 }
}
function dictionaryView(){
 return '<main class="demoPage"><div class="row"><h2>Replacement rules</h2><button id="newRule" class="soft">+ Add rule</button></div><p>Counts include previews and repeated processing. Rules inactive for 90 days are highlighted.</p><div id="ruleList"></div><h2 style="margin-top:24px">Try a phrase</h2><div class="huddle"><input class="field" aria-label="Phrase" id="phrase" value="voice pen and swift ui in voice pen"><button id="tryRule" class="primary">Apply</button></div><output id="result" aria-live="polite"></output></main>'
}
function listRules(){
 $('ruleList').innerHTML=rules.map(r=>'<div class="line"><span>'+escapeText(r.from)+'</span><b>'+escapeText(r.to)+'</b><span>'+r.hits+' replacements</span><small class="'+(r.days>=90?'stale':'')+'" title="'+(r.days==null?'No data':new Date(Date.UTC(2026,11,25-r.days)).toLocaleDateString('en-US',{timeZone:'UTC'}))+'">'+(r.days==null?'No data':r.days?r.days+'d ago':'Today')+'</small></div>').join('')||emptyArt(1,'Add your first rule')
}
function addRule(term){
 const d=sheet('Add to Dictionary','<form><label>Recognized as<input required maxlength="100" name="from"></label><label>Replace with<input required maxlength="100" name="to"></label><div class="row"><small>Saved in this demo only</small><button class="primary">Save rule</button></div></form>')
 const form=d.querySelector('form'),{from,to}=form.elements
 from.value=term
 ;(term?to:from).focus()
 form.onsubmit=e=>{
  e.preventDefault()
  const a=from.value.trim(),b=to.value.trim()
  if(!a||!b||a===b){form.querySelector('small').textContent='Enter two different spellings.';return}
  const index=rules.findIndex(r=>r.from.toLowerCase()===a.toLowerCase())
  if(index>=0){form.querySelector('small').textContent='This rule already exists.';return}
  rules.unshift({from:a,to:b,hits:0,days:null})
  d.close();selectView(4);$('phrase').value=a;notify('Rule added',true)
 }
}
function tryRules(){
 let t=$('phrase').value,count=0
 for(const rule of rules){
  const literal=Array.from(rule.from,c=>'\\^$.*+?()[]{}|'.includes(c)?'\\'+c:c).join('')
  const regex=new RegExp('(?<![\\p{L}\\p{N}_])'+literal+'(?![\\p{L}\\p{N}_])','giu')
  t=t.replace(regex,match=>{
   if(match!==rule.to){count++;rule.hits++;rule.days=0}
   return rule.to
  })
 }
 $('result').textContent=t+'　·　'+count+' replacements'
 listRules()
}
function modelsView(){
 return '<main class="demoPage"><h2>Local models</h2><p>Demo measurements for one minute of recorded audio. Streaming and warm-up time excluded.</p>'+models.map((m,i)=>'<div class="line"><b>'+m.name+'</b><span>'+(loading===i?'Loading…':ready===i?'In memory':'Cold start')+'</span><span>60 s → '+m.seconds+' s</span><button class="soft" data-load="'+i+'" '+(i===ready||loading>=0?'disabled':'')+'>'+(i===ready?'Selected':'Load')+'</button></div>').join('')+'<div class="huddle" style="margin-top:22px">'+pose(loading>=0?3:4)+(loading>=0?'Loading '+models[loading].name:'Ready to transcribe with '+models[ready].name)+'</div></main>'
}
function loadModel(i){
 if(loading>=0||i===ready)return
 loading=i
 render()
 setTimeout(()=>{ready=i;loading=-1;if(view===5)render();else $('about').innerHTML=petFace();notify(models[i].name+' ready',true)},1700)
}
function petFace(){
 return loading>=0?pose(3):phase===3?pose(4):'<img src="mascots/pixel.png" width="36" height="36" alt="Листик">'
}
function about(){
 const d=sheet('About VoicePen','<button id="bigPet" aria-label="Next pose"></button><p id="mood"></p><footer>Click Listik to preview each state.</footer>')
 const moods=['Idle','Empty history','Dictionary','Searching','Loading model','Processing','Something went wrong']
 let i=0
 $('bigPet').onclick=()=>{
  $('bigPet').innerHTML=i?pose(i-1):'<img src="mascots/pixel.png" width="136" alt="Listik">'
  $('mood').textContent=moods[i]
  i=(i+1)%moods.length
 }
 $('bigPet').click()
}
function recap(){
 const week=yearData.slice(-11,-4),prev=yearData.slice(-18,-11)
 const total=days=>days.reduce((s,d)=>s+d[1],0)
 const best=Math.max(...yearData.map(r=>r[1])),today=638
 return '<section class="summary"><div><h2>Weekly recap　<small>Dec 14–20</small></h2><p><strong>'+fmt(total(week))+' words</strong>　'+trend(total(week),total(prev))+' vs. previous week</p><div class="mini">'+week.map((r,i)=>'<i title="'+dayInfo(354+i)+'" style="height:'+Math.max(3,48*r[1]/Math.max(...week.map(d=>d[1])))+'px"></i>').join('')+'</div><small>'+week.filter(r=>r[0]).length+' active days · '+fmt(total(prev))+' words the week before</small></div><div><h2><svg class="cup" viewBox="0 0 16 16" aria-hidden="true"><path fill-rule="evenodd" d="M3 1h10v2h3v5h-2v2h-3v1H9v2h3v2H4v-2h3v-2H5v-1H2V8H0V3h3zM2 5v2h2V5zm10 0v2h2V5z"/></svg>Personal best</h2><p><strong>'+fmt(best)+' words</strong> in a day</p><p>'+fmt(today)+' today · '+fmt(best-today+1)+' to set a new record</p><small>'+dayName(yearData.findIndex(r=>r[1]===best))+'</small></div></section>'
}
function calibrate(){
 const phrase='The next version is ready for review. We can test it together after lunch.'
 const d=sheet('Test typing speed','<p>'+phrase+'</p><input aria-label="Type the sentence" autocomplete="off" spellcheck="false"><div class="row"><small>Timer starts on the first character.</small><button class="primary" disabled>Use speed</button></div>')
 const input=d.querySelector('input'),status=d.querySelector('small'),save=d.querySelector('.primary')
 let start=0,wpm
 input.focus()
 input.onpaste=e=>e.preventDefault()
 input.oninput=()=>{
  if(!input.value){start=0;status.textContent='Start typing to try again.';save.disabled=true;return}
  if(!start)start=performance.now()
  save.disabled=true
  status.textContent=phrase.startsWith(input.value)?input.value.length+' / '+phrase.length+' characters':'Check your spelling against the sample.'
  if(input.value===phrase){
   wpm=Math.round(phrase.length*12000/Math.max(1,performance.now()-start))
   save.disabled=wpm<1||wpm>250
   status.textContent=save.disabled?'Clear the field and try again.':wpm+' wpm · 5 characters per word'
  }
 }
 save.onclick=()=>{typing=wpm;$('typing').value=typing;estimate();d.close()}
}
function shareImage(){
 const d=sheet('Share activity','<canvas width="1200" height="750"></canvas><div class="row"><small>Demo data · no transcript text</small><a class="primary" download="VoicePen-30-days.png">Save PNG ↓</a></div>')
 const c=d.querySelector('canvas'),ctx=c.getContext('2d'),n=sample.now,link=d.querySelector('a')
 const label=(s,x,y,px,color='#faf8ff')=>{ctx.fillStyle=color;ctx.font='600 '+px+'px -apple-system,Arial';ctx.fillText(s,x,y)}
 ctx.fillStyle='#211837';ctx.fillRect(0,0,c.width,c.height)
 label('VoicePen   /   30 days',70,89,34)
 label(sample.period,70,139,27,'#c9b9ee')
 label(fmt(n.words),65,306,134)
 label('words dictated',70,362,40,'#d7c6ff')
 const delta=n.words*60/typing-n.duration-n.delay
 ;[[n.days+' / 30','active days'],[Math.round(n.pace)+' wpm','dictation pace'],[timeText(delta),delta<0?'est. extra time':'est. time saved']].forEach(([v,k],i)=>{
  label(v,70+i*358,487,48);label(k,70+i*358,535,27,'#c9b9ee')
 })
 yearData.slice(-30).forEach((row,i)=>{
  const h=Math.max(6,row[1]/25)
  ctx.fillStyle='#ac90ff';ctx.fillRect(70+i*35,685-h,28,h)
 })
 const pet=new Image()
 pet.onload=()=>{
  ctx.save()
  ctx.beginPath()
  ctx.roundRect(876,89,242,242,52)
  ctx.clip()
  ctx.drawImage(pet,876,89,242,242)
  ctx.restore()
  link.href=c.toDataURL('image/png')
 }
 pet.src=exportIcon
}
function wireSettings(bar){
 const input=document.createElement('input')
 input.type='search';input.id='prefSearch';input.className='field'
 input.placeholder='Search settings';input.setAttribute('aria-label',input.placeholder)
 const form=$('app').querySelector('.settings')
 const buttons=Array.from(bar.children)

 $('app').querySelector('.top strong').after(input)
 form.insertAdjacentHTML('beforeend','<div id="noPrefs" hidden>'+emptyArt(2,'No matching settings')+'</div>')
 input.oninput=()=>{
  let found=0
  const term=input.value.trim().toLowerCase()
  buttons.forEach((button,i)=>{
   const group=$('group'+i)
   const all=button.textContent.toLowerCase().includes(term)
   group.querySelectorAll('label').forEach(l=>l.hidden=!all&&!l.textContent.toLowerCase().includes(term))
   button.hidden=group.hidden=!group.querySelector('label:not([hidden])')
   if(!group.hidden)found++
  })
  $('noPrefs').hidden=!!found
  form.scrollTop=0
 }
 const info=$('group6').lastElementChild
 info.innerHTML='<span>About</span><button class="soft">VoicePen ↗</button>'
 info.querySelector('button').onclick=about
}
function setupDemo(){
 $('about').innerHTML=petFace()
 $('about').onclick=about
 for(const b of document.querySelectorAll('#views button'))b.title=['Activity (⌘1)','Meetings (⌘2)','Dictations (⌘3)','Settings (⌘,)'][Array.from(b.parentElement.children).indexOf(b)]
 if($('library'))$('library').title='Toggle history · Search (⌘F)'
 if(view===0){
  $('calibrate').onclick=calibrate
  $('shareCard').onclick=shareImage
 }
 if(view===4){
  listRules()
  $('newRule').onclick=()=>addRule('')
  $('tryRule').onclick=tryRules
  $('phrase').onkeydown=e=>{if(e.key==='Enter')tryRules()}
 }
 document.querySelectorAll('[data-load]').forEach(b=>b.onclick=()=>loadModel(+b.dataset.load))
 if($('find'))$('find').title='Search history (⌘F)'
 if($('addSelection')){
  selection=''
  const b=$('addSelection')
  b.onmousedown=e=>e.preventDefault()
  b.onclick=()=>addRule(selection)
  $('bodyText').oncontextmenu=e=>{if(selection){e.preventDefault();addRule(selection)}}
 }
}
document.addEventListener('selectionchange',()=>{
 if(!$('addSelection'))return
 const s=getSelection()
 selection=$('bodyText').contains(s.anchorNode)&&$('bodyText').contains(s.focusNode)?s.toString().trim():''
 $('addSelection').disabled=!selection||selection.length>100
})
$('app').addEventListener('click',e=>{
 const action=e.target.closest('.actions button')
 if(!action)return
 const i=+action.parentElement.dataset.index
 if(action.textContent==='Copy')copyText(texts[i])
 else if(action.textContent==='Insert Again')insert(texts[i])
 else removeTake(i)
})
$('app').addEventListener('contextmenu',e=>{
 const take=e.target.closest('.take')
 if(view===2&&take){
  e.preventDefault()
  take.querySelector('.actions button').focus()
 }
})
document.addEventListener('keydown',e=>{
 if(document.querySelector('dialog[open]')||e.isComposing)return
 const mod=e.ctrlKey||e.metaKey
 const text=e.target.matches('input,textarea')
 let action
 if(e.ctrlKey&&e.shiftKey&&e.code==='KeyH')action=()=>picker(true)
 else if(mod&&e.code==='KeyK')action=()=>picker(false)
 else if(mod&&e.code==='Comma')action=()=>selectView(3)
 else if(mod&&['Digit1','Digit2','Digit3'].includes(e.code))action=()=>selectView(+e.code.slice(-1)-1)
 else if(!external&&mod&&e.code==='KeyR'&&$('rec')&&$('screen').getBoundingClientRect().bottom>0&&$('screen').getBoundingClientRect().top<innerHeight)action=()=>$('rec').click()
 else if(!external&&mod&&e.code==='KeyF'&&(view===1||view===2))action=()=>{if(!$('find'))$('library').click();$('find').focus()}
 else if(!external&&!text&&view===2&&entry>=0){
  const i=+(e.target.closest('.take')?.querySelector('[data-entry]').dataset.entry??entry)
  if(mod&&e.code==='KeyC'&&!getSelection().toString()&&$('app').contains(e.target))action=()=>copyText(texts[i])
  if(['Backspace','Delete'].includes(e.key)&&$('app').contains(e.target))action=()=>removeTake(i)
 }
 if(action){e.preventDefault();action();if(!document.querySelector('dialog[open]'))$('stage').scrollIntoView({block:'nearest'})}
})
$('commands').onclick=()=>picker(false)
$('quick').onclick=$('insertMenu').onclick=()=>picker(true)
$('tray').onclick=()=>surface(false)
$('quick').insertAdjacentHTML('afterend','<button id="pasteDemo" hidden>Вставить копию</button>')
$('pasteDemo').onclick=()=>insert(buffer)
// A local file URL would taint the export canvas. Embed a small copy of pixel.png for offline use.
const exportIcon='data:image/png;base64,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'
render()
