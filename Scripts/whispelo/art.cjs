// SPDX-License-Identifier: AGPL-3.0-only
// From repository root, run node Scripts/whispelo/art.cjs after npm ci in Scripts/whispelo.
const fs = require('node:fs'), {Resvg} = require('@resvg/resvg-js')
const PDF = require('pdfkit'), draw = require('svg-to-pdfkit')
const paint = {
 default:['23CCFF','405BF2','8046F6'], white:['FFFFFF','F1F6FD','CBD9FF','4147CC'],
 color:['FF727F','AC3BE9','315FFF'], dark:['284467','111A33','070A17','95D8FF'],
 'dark-variant':['282833','181820','060609'], chat:['46EBBD','049F9D','13489B'],
 bubbles:['F8A9DC','BA55DE','622ADD'], yellow:['FFF39D','FFCA49','FF8C21','55291A'],
 news:['D5E1ED','60778A','22334C'], notes:['FFFEEE','FFECC6','FFCE93','AC502E'],
 weather:['58E3FF','2291E2','4359BD'], wave:['7D74FF','5663F7','3032A5'],
 frost:['6CE8F8','2482DF','153887'], solstice:['406C85','1D405E','17182F'],
 cranberry:['FE93A9','C72859','670732']
}
const svg = (body,w=1024,h=w)=>`<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${body}</svg>`
function mark(color='FFFFFF') {
 return `<path d="M184 345 C217 447 257 689 357 691 C455 693 456 436 523 436 C582 436 552 679 640 679 C735 679 770 368 850 310" fill="none" stroke="#${color}" stroke-width="112" stroke-linecap="round" stroke-linejoin="round"/><circle cx="557" cy="260" r="58" fill="#${color}"/>`
}
const positioned=(body,x,y,size)=>`<g transform="translate(${x} ${y}) scale(${size/1024})">${body}</g>`
const star=(x,y,r)=>`<path transform="translate(${x} ${y}) scale(${r/20})" fill="white" d="M0 -23 Q3 -3 19 0 Q3 3 0 23 Q-3 3 -19 0 Q-3 -3 0 -23Z"/>`
function decor(name) {
 if (['frost','solstice','cranberry'].includes(name)) {
  return Array.from({length:48},(_,i)=>{
   let x=(i*331+57)%1024,y=(i*193+13)%1024
   return (x>78&&x<946&&y>182&&y<798)?'':i%3===0?star(x,y,19):`<circle cx="${x}" cy="${y}" r="${4+i%6}" fill="#fff" opacity=".74"/>`
  }).join('')+'<path fill="#fff" opacity=".36" d="M0 865 Q320 748 628 868 T1024 824 V1024 H0Z"/><path fill="#fff" d="M0 900 Q260 985 605 899 T1024 914 V1024 H0Z"/>'
 }
 if(name==='wave'||name==='weather')return '<path d="M0 810 Q220 680 480 810 T1024 810 V1024 H0Z" opacity=".3" fill="white"/>'
 if(name==='bubbles')return '<g fill="white" opacity=".19"><circle cx="880" cy="785" r="172"/><circle cx="110" cy="95" r="200"/><circle cx="646" cy="907" r="58"/></g>'
 return ''
}
function tile(name) {
 const [a,b,c,ink]=paint[name]
 return svg(`<defs><linearGradient id="sky" x1="0" y1="0" x2=".65" y2="1"><stop stop-color="#${a}"/><stop offset=".58" stop-color="#${b}"/><stop offset="1" stop-color="#${c}"/></linearGradient></defs><rect width="1024" height="1024" fill="url(#sky)"/>`+decor(name)+mark(ink))
}
function png(file,src,width) {
 fs.writeFileSync(file,new Resvg(src,{fitTo:{mode:'width',value:width}}).render().asPng())
}
const read=f=>JSON.parse(fs.readFileSync(f))
const base=read('Signal/AppIcons/AppIcon.icon/icon.json')
for (const [name,[a,b,c,ink]] of Object.entries(paint)) {
 const path='Signal/AppIcons/AppIcon'+(name==='default'?'':'-'+name)+'.icon/'
 const meta=structuredClone(base)
 const rgb=hex=>'srgb:'+hex.match(/../g).map(n=>(parseInt(n,16)/255).toFixed(5)).join(',')+',1.00000'
 meta['fill-specializations']=[{value:{'linear-gradient':[rgb(a),rgb(c)]}}]
 const group=meta.groups[0]
 group.layers=[{'image-name':'Whispelo.svg',name:'Whispelo',hidden:false}]
 group.translucency={enabled:false,value:0}
 // Only retire former icon layers referenced by this icon's manifest.
 for(const g of read(path+'icon.json').groups)for(const l of g.layers) {
  const file=l['image-name']
  if(file && /^[\w.-]+\.(svg|png)$/.test(file)&&fs.existsSync(path+'Assets/'+file))fs.unlinkSync(path+'Assets/'+file)
 }
 fs.writeFileSync(path+'Assets/Whispelo.svg',svg(decor(name)+mark(ink)))
 fs.writeFileSync(path+'icon.json',JSON.stringify(meta,null,2)+'\n')
 const dir='Signal/AppIcon.xcassets/AppIconPreview/'+name+'.imageset/'
 for(const img of read(dir+'Contents.json').images)if(img.filename)png(dir+img.filename,tile(name),180*parseInt(img.scale))
}
fs.mkdirSync('Brand',{recursive:true})
fs.writeFileSync('Brand/Whispelo.svg',tile('default'))
const hero=svg(`<defs><linearGradient id="o" x2=".7" y2="1"><stop stop-color="#39D6FC"/><stop offset="1" stop-color="#6841FA"/></linearGradient></defs>
<circle cx="500" cy="396" r="362" fill="#8484EC" opacity=".09"/>
<g transform="rotate(-13 470 360)"><rect x="100" y="145" width="647" height="435" rx="142" fill="#6EDAFF"/><path d="M183 488 L137 662 Q270 631 343 531Z" fill="#6EDAFF"/></g>
<g transform="rotate(9 550 425)"><path d="M650 608 Q730 735 892 735 L822 559Z" fill="#6841FA"/><rect x="271" y="169" width="643" height="489" rx="160" fill="url(#o)"/>${positioned(mark(),317,145,550)}</g>
<g fill="#9780FF"><circle cx="145" cy="138" r="33"/><circle cx="902" cy="117" r="50"/><circle cx="244" cy="684" r="23"/></g>${star(902,117,28)}`,1024,820)
fs.writeFileSync('Brand/Welcome.svg',hero)
png('Signal/Images.xcassets/onboarding_splash_hero.imageset/onboarding_splash.png',hero,1536)
for(const file of fs.readdirSync('Signal/Images.xcassets',{recursive:true})){
 const name=file.split(/[\\/]/).pop()
 if(!/^signal-.*\.pdf$/.test(name))continue
 const word=name.includes('wordmark'),card=name.includes('card'),dark=name.includes('dark')
 const w=word?140:card?(name.includes('small')?176:360):name.includes('release-notes')?46.25:name.includes('small')?40:name.includes('keys')?96:name.includes('subscription')?64:name.includes('error')||/^signal-login/.test(name)?72:name.includes('backups')?80:128
 const h=word?40:card?(w===176?100:220):w
 const doc=new PDF({size:[w,h],margin:0,info:{CreationDate:new Date('2026-12-23T00:00:00Z')}})
 doc.pipe(fs.createWriteStream('Signal/Images.xcassets/'+file))
 const isLogo=name.includes('logo')
 if(!isLogo) doc.roundedRect(0,0,w,h,h*.22).fill(dark?'#29366D':'#465CF8')
 const color=name.includes('white')||!isLogo?'FFFFFF':name.includes('small')?'000000':'4559FA'
 draw(doc,svg(mark(color)),(word?0:(w-h)/2),0,{width:h,height:h})
 if(word)doc.fillColor('#4354DD').font('Helvetica-Bold').fontSize(19).text('Whispelo',44,10,{lineBreak:false})
 if(/error|nosubscription|subscribed|checkmark/.test(name)){
  const warn=/error|nosubscription/.test(name)
  doc.circle(w*.84,h*.84,h*.16).fill(warn?'#CE3052':'#038663')
  doc.lineWidth(h*.045).lineCap('round').strokeColor('white')
  if(warn)doc.moveTo(w*.84,h*.76).lineTo(w*.84,h*.85).stroke().circle(w*.84,h*.91,h*.02).fill('white')
  else doc.moveTo(w*.76,h*.84).lineTo(w*.82,h*.9).lineTo(w*.92,h*.78).stroke()
 }
 doc.end()
}
