// واجهة محرر الفيديو (HTML/JS) تُعرض داخل WebView. __SRC__ يُستبدل برابط الفيديو.
const kFilmEditorHtml = r'''<!doctype html>
<html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{margin:0;background:#12001a;color:#eee;font-family:sans-serif;font-size:14px;overflow-x:hidden}
#stage{position:relative;width:100%;background:#000;display:flex;align-items:center;justify-content:center;overflow:hidden}
#wrap{position:relative;width:100%;transform-origin:center center}
video{display:block;width:100%;height:auto;background:#000}
#ov{position:absolute;left:0;top:0;width:100%;height:100%;touch-action:none}
.bl{position:absolute;backdrop-filter:blur(10px);-webkit-backdrop-filter:blur(10px);border:1px dashed #ff4081;pointer-events:none}
#bar{display:flex;align-items:center;gap:6px;padding:6px 8px;background:#1d0029}
#bar button{background:#3a0a52;color:#fff;border:0;border-radius:10px;padding:8px 12px;font-size:16px}
#time{flex:1;text-align:center;font-variant-numeric:tabular-nums;font-size:13px;direction:ltr}
#tl{position:relative;height:16px;margin:6px 10px 0;background:#2a0b3a;border-radius:8px;overflow:hidden;direction:ltr}
#tl i{position:absolute;top:0;bottom:0}
#seek{width:calc(100% - 20px);margin:0 10px;direction:ltr}
#tools{display:flex;gap:6px;overflow-x:auto;padding:8px;background:#1d0029;scrollbar-width:none}
#tools button{flex:0 0 auto;min-width:64px;background:#2a0b3a;color:#ddd;border:1px solid #4a1a66;border-radius:12px;padding:6px 4px;font-size:11px;line-height:1.3}
#tools button b{display:block;font-size:20px;font-weight:400}
#tools button.on{background:#7b1fa2;color:#fff;border-color:#e040fb}
#tools button.act{border-color:#69f0ae}
#panel{padding:10px 12px;min-height:110px}
#panel h4{margin:0 0 8px;color:#e040fb;font-size:14px}
.row{display:flex;gap:8px;align-items:center;margin:6px 0;flex-wrap:wrap}
.row label{min-width:70px;color:#bbb}
.row input[type=range]{flex:1;min-width:120px}
.row input[type=text],.row input[type=number]{background:#2a0b3a;border:1px solid #4a1a66;color:#fff;border-radius:8px;padding:8px;width:100px;direction:ltr}
.btn{background:#7b1fa2;color:#fff;border:0;border-radius:10px;padding:9px 12px;font-size:13px}
.btn.g{background:#2e7d32}.btn.r{background:#b71c1c}.btn.d{background:#3a0a52}
.chip{display:inline-block;background:#3a0a52;border-radius:12px;padding:4px 10px;margin:3px}
#foot{position:sticky;bottom:0;padding:10px;background:#12001a;display:flex;gap:8px;border-top:1px solid #4a1a66}
#foot .btn{flex:1;padding:13px;font-size:15px}
small{color:#999}
</style></head><body>
<div id="stage"><div id="wrap"><video id="v" playsinline webkit-playsinline preload="metadata"></video><canvas id="ov"></canvas></div></div>
<div id="bar"><button id="bPlay">▶</button><button id="bBack">⏪5</button><button id="bFwd">5⏩</button><span id="time">0:00 / 0:00</span></div>
<div id="tl"></div><input id="seek" type="range" min="0" max="1000" value="0">
<div id="tools"></div>
<div id="panel"></div>
<div id="foot"><button class="btn d" id="bReset">إعادة ضبط</button><button class="btn g" id="bExport">تصدير وإرسال إلى Kaggle ←</button></div>
<script>
const SRC = __SRC__;
const v = document.getElementById('v'), ov = document.getElementById('ov'), wrap = document.getElementById('wrap'), stage = document.getElementById('stage');
v.src = SRC;
const S = {trim:null, cuts:[], crop:null, blurs:[], rot:0, flipH:false, flipV:false, speed:1, vol:1, mute:false,
  color:{b:0,c:1,s:1}, text:{on:false,t:'',pos:'BR',size:36,col:'ffffff'}, fade:false, enhance:false, aspect:'',
  fx:{deint:false,denoise:'',deband:false,stab:false,sharp:false,aden:false,loud:false,interp:0}, ai:{scale:0,style:'general'}};
let tool = 'trim', dur = 0, drag = null, tmpRect = null;
const fmt = t => { t = Math.max(0, t||0); const m = Math.floor(t/60), s = (t%60).toFixed(1); return m+':'+(s<10?'0':'')+s; };
const $ = id => document.getElementById(id);
function trimRange(){ return S.trim ? [S.trim[0], S.trim[1]] : [0, dur]; }

// ---------- أدوات ----------
const TOOLS = [
 ['trim','✂️','قص'],['cut','🗑','حذف مقطع'],['crop','⛶','اقتصاص'],['blur','🌫','طمس'],['rot','🔄','تدوير'],
 ['speed','⏩','سرعة'],['vol','🔊','الصوت'],['color','🎨','ألوان'],['text','🔤','نص'],['fx','✨','تأثيرات'],['ai','🤖','ذكاء اصطناعي']];
function activeOf(k){
  switch(k){case 'trim':return !!S.trim;case 'cut':return S.cuts.length>0;case 'crop':return !!S.crop||!!S.aspect;case 'blur':return S.blurs.length>0;
  case 'rot':return S.rot||S.flipH||S.flipV;case 'speed':return S.speed!==1;case 'vol':return S.vol!==1||S.mute;
  case 'color':return S.color.b||S.color.c!==1||S.color.s!==1;case 'text':return S.text.on&&S.text.t;case 'fx':return S.fade||S.enhance||Object.values(S.fx).some(x=>x);case 'ai':return S.ai.scale>0;}
}
function drawTools(){
  $('tools').innerHTML = TOOLS.map(([k,i,n]) => `<button data-k="${k}" class="${tool===k?'on':''} ${activeOf(k)?'act':''}"><b>${i}</b>${n}</button>`).join('');
  $('tools').querySelectorAll('button').forEach(b => b.onclick = () => { tool = b.dataset.k; tmpRect = null; drawTools(); drawPanel(); redraw(); });
}

// ---------- لوحات ----------
function drawPanel(){
  const p = $('panel'); let h = '';
  const [a,b] = trimRange();
  if(tool==='trim'){
    h = `<h4>قص البداية والنهاية</h4>
    <div class="row"><label>البداية</label><input id="tS" type="number" step="0.1" value="${a.toFixed(1)}"><button class="btn d" id="tSn">من الموضع الحالي</button></div>
    <div class="row"><label>النهاية</label><input id="tE" type="number" step="0.1" value="${b.toFixed(1)}"><button class="btn d" id="tEn">من الموضع الحالي</button></div>
    <div class="row"><button class="btn r" id="tX">إلغاء القص</button></div><small>يُحفظ من البداية إلى النهاية فقط. المعاينة تتوقف عند النهاية.</small>`;
  } else if(tool==='cut'){
    h = `<h4>حذف مقطع من الوسط</h4><div class="row"><button class="btn d" id="cA">① بداية المقطع هنا</button><button class="btn d" id="cB">② نهايته هنا + إضافة</button></div>
    <div class="row"><small id="cInfo">${cutStart==null?'حرّك الفيديو إلى بداية ما تريد حذفه ثم اضغط ①':'البداية '+fmt(cutStart)+' — حرّك إلى النهاية واضغط ②'}</small></div>
    <div>${S.cuts.map((c,i)=>`<span class="chip" data-i="${i}">${fmt(c[0])} → ${fmt(c[1])} ✕</span>`).join('')||'<small>لا مقاطع محذوفة</small>'}</div>`;
  } else if(tool==='crop'){
    h = `<h4>اقتصاص</h4><div class="row"><small>ارسم مستطيلاً بإصبعك على الفيديو. ما خارجه يُقصّ.</small></div>
    <div class="row">${['','16:9','4:3','1:1','9:16','21:9'].map(r=>`<button class="btn ${S.aspect===r&&!S.crop?'':'d'}" data-a="${r}">${r||'حرّ'}</button>`).join('')}</div>
    <div class="row"><small>${S.crop?`المستطيل: ${S.crop.w}×${S.crop.h} عند (${S.crop.x},${S.crop.y})`:'لا اقتصاص'}</small><button class="btn r" id="cX">إلغاء</button></div>`;
  } else if(tool==='blur'){
    h = `<h4>طمس مناطق</h4><div class="row"><small>ارسم مستطيلاً فوق ما تريد إخفاءه (وجه، شعار، نص…).</small></div>
    <div class="row"><label>القوة</label><input type="range" id="bS" min="4" max="60" value="${blurStrength}"></div>
    <div>${S.blurs.map((r,i)=>`<span class="chip" data-i="${i}">${r.w}×${r.h} ✕</span>`).join('')||'<small>لا مناطق مطموسة</small>'}</div>`;
  } else if(tool==='rot'){
    h = `<h4>تدوير وقلب</h4><div class="row"><button class="btn d" id="rL">↺ 90°</button><button class="btn d" id="rR">↻ 90°</button><button class="btn d" id="fH">↔ قلب أفقي</button><button class="btn d" id="fV">↕ قلب رأسي</button></div>
    <div class="row"><small>الدوران الحالي ${S.rot}°${S.flipH?' + أفقي':''}${S.flipV?' + رأسي':''}</small><button class="btn r" id="rX">إلغاء</button></div>`;
  } else if(tool==='speed'){
    h = `<h4>السرعة</h4><div class="row"><input type="range" id="spd" min="0.25" max="4" step="0.05" value="${S.speed}"><b id="spdv">${S.speed}×</b></div>
    <div class="row">${[0.5,0.75,1,1.25,1.5,2].map(x=>`<button class="btn d" data-s="${x}">${x}×</button>`).join('')}</div>`;
  } else if(tool==='vol'){
    h = `<h4>الصوت</h4><div class="row"><label>المستوى</label><input type="range" id="vl" min="0" max="3" step="0.05" value="${S.vol}"><b id="vlv">${Math.round(S.vol*100)}%</b></div>
    <div class="row"><button class="btn ${S.mute?'r':'d'}" id="mt">${S.mute?'🔇 صامت (اضغط للتشغيل)':'🔊 كتم الصوت'}</button></div><small>المعاينة لا تتجاوز 100%، لكن التصدير يطبّق القيمة كاملة.</small>`;
  } else if(tool==='color'){
    h = `<h4>الألوان</h4>
    <div class="row"><label>السطوع</label><input type="range" id="cb" min="-0.5" max="0.5" step="0.01" value="${S.color.b}"></div>
    <div class="row"><label>التباين</label><input type="range" id="cc" min="0.5" max="1.5" step="0.01" value="${S.color.c}"></div>
    <div class="row"><label>التشبع</label><input type="range" id="cs" min="0" max="2" step="0.01" value="${S.color.s}"></div>
    <div class="row"><button class="btn r" id="cR">إعادة الألوان</button></div>`;
  } else if(tool==='text'){
    h = `<h4>نص فوق الفيديو</h4><div class="row"><input type="text" id="xT" style="width:100%" placeholder="اكتب النص" value="${(S.text.t||'').replace(/"/g,'&quot;')}"></div>
    <div class="row"><label>الموضع</label><select id="xP" style="background:#2a0b3a;color:#fff;border-radius:8px;padding:8px">${[['TL','أعلى يسار'],['TR','أعلى يمين'],['C','وسط'],['BL','أسفل يسار'],['BR','أسفل يمين']].map(([k,n])=>`<option value="${k}" ${S.text.pos===k?'selected':''}>${n}</option>`).join('')}</select></div>
    <div class="row"><label>الحجم</label><input type="range" id="xS" min="16" max="120" value="${S.text.size}"></div>`;
  } else if(tool==='fx'){
    const t=(id,on,txt)=>`<button class="btn ${on?'g':'d'}" id="${id}">${on?'✓ ':''}${txt}</button>`;
    h = `<h4>تأثيرات (تُنفّذ على Kaggle)</h4>
    <div class="row">${t('fFade',S.fade,'فيد دخول وخروج')}${t('fEnh',S.enhance,'تحسين سريع')}${t('fSharp',S.fx.sharp,'شحذ')}</div>
    <div class="row">${t('fDnL',S.fx.denoise==='light','إزالة ضجيج خفيفة')}${t('fDnS',S.fx.denoise==='strong','إزالة ضجيج قوية (بطيئة)')}</div>
    <div class="row">${t('fDeb',S.fx.deband,'إزالة التقطّع اللوني')}${t('fDei',S.fx.deint,'إزالة التشابك (قديم/تلفاز)')}${t('fStab',S.fx.stab,'تثبيت الاهتزاز')}</div>
    <div class="row">${t('fAdn',S.fx.aden,'تنقية ضجيج الصوت')}${t('fLoud',S.fx.loud,'توحيد علو الصوت')}</div>
    <div class="row">${t('fI0',!S.fx.interp,'بلا استيفاء')}${t('fI30',S.fx.interp===30,'30 إطاراً')}${t('fI60',S.fx.interp===60,'60 إطاراً (تنعيم الحركة)')}</div>
    <small>تنعيم الحركة يستهلك وقتاً طويلاً على المعالج، فاستعمله للمقاطع القصيرة.</small>`;
  } else if(tool==='ai'){
    const t=(id,on,txt)=>`<button class="btn ${on?'g':'d'}" id="${id}">${on?'✓ ':''}${txt}</button>`;
    h = `<h4>رفع الدقة بالذكاء الاصطناعي (Real-ESRGAN)</h4>
    <div class="row">${t('aI0',!S.ai.scale,'بلا')}${t('aI2',S.ai.scale===2,'×2')}${t('aI4',S.ai.scale===4,'×4')}</div>
    <div class="row">${t('aG',S.ai.style==='general','عام (أفلام حقيقية)')}${t('aA',S.ai.style==='anime','رسوم متحركة')}</div>
    <small>يعمل على عامل GPU فقط، ولمقاطع حتى 20 دقيقة وارتفاعها حتى 720. غير ذلك يُستعمل تكبير كلاسيكي بدلاً منه مع تنبيه في النتيجة. أول تشغيل ينزّل النموذج.</small>`;
  }
  p.innerHTML = h; wirePanel();
}
let cutStart = null, blurStrength = 20;
function on(id, ev, fn){ const e = $(id); if(e) e[ev] = fn; }
function wirePanel(){
  on('tS','onchange',e=>setTrim(+e.target.value,null)); on('tE','onchange',e=>setTrim(null,+e.target.value));
  on('tSn','onclick',()=>{setTrim(v.currentTime,null);drawPanel();}); on('tEn','onclick',()=>{setTrim(null,v.currentTime);drawPanel();});
  on('tX','onclick',()=>{S.trim=null;drawPanel();drawTools();drawTl();});
  on('cA','onclick',()=>{cutStart=v.currentTime;drawPanel();});
  on('cB','onclick',()=>{ if(cutStart==null) return; const e=v.currentTime; if(e>cutStart+0.05) S.cuts.push([cutStart,e]); cutStart=null; drawPanel(); drawTools(); drawTl(); });
  document.querySelectorAll('#panel .chip').forEach(c=>c.onclick=()=>{ const i=+c.dataset.i; if(tool==='cut') S.cuts.splice(i,1); else S.blurs.splice(i,1); drawPanel(); drawTools(); drawTl(); redraw(); });
  document.querySelectorAll('#panel [data-a]').forEach(b=>b.onclick=()=>{S.aspect=b.dataset.a;S.crop=null;drawPanel();drawTools();redraw();});
  on('cX','onclick',()=>{S.crop=null;S.aspect='';drawPanel();drawTools();redraw();});
  on('bS','oninput',e=>blurStrength=+e.target.value);
  on('rL','onclick',()=>{S.rot=(S.rot+270)%360;applyT();drawPanel();drawTools();}); on('rR','onclick',()=>{S.rot=(S.rot+90)%360;applyT();drawPanel();drawTools();});
  on('fH','onclick',()=>{S.flipH=!S.flipH;applyT();drawPanel();drawTools();}); on('fV','onclick',()=>{S.flipV=!S.flipV;applyT();drawPanel();drawTools();});
  on('rX','onclick',()=>{S.rot=0;S.flipH=S.flipV=false;applyT();drawPanel();drawTools();});
  on('spd','oninput',e=>{S.speed=+e.target.value;v.playbackRate=S.speed;$('spdv').textContent=S.speed+'×';drawTools();});
  document.querySelectorAll('#panel [data-s]').forEach(b=>b.onclick=()=>{S.speed=+b.dataset.s;v.playbackRate=S.speed;drawPanel();drawTools();});
  on('vl','oninput',e=>{S.vol=+e.target.value;v.volume=Math.min(1,S.vol);$('vlv').textContent=Math.round(S.vol*100)+'%';drawTools();});
  on('mt','onclick',()=>{S.mute=!S.mute;v.muted=S.mute;drawPanel();drawTools();});
  ['cb','cc','cs'].forEach(id=>on(id,'oninput',e=>{const x=+e.target.value; if(id==='cb')S.color.b=x; if(id==='cc')S.color.c=x; if(id==='cs')S.color.s=x; applyT(); drawTools();}));
  on('cR','onclick',()=>{S.color={b:0,c:1,s:1};applyT();drawPanel();drawTools();});
  on('xT','oninput',e=>{S.text.t=e.target.value;S.text.on=!!e.target.value;drawTools();}); on('xP','onchange',e=>S.text.pos=e.target.value); on('xS','oninput',e=>S.text.size=+e.target.value);
  const T=(id,fn)=>on(id,'onclick',()=>{fn();drawPanel();drawTools();});
  T('fFade',()=>S.fade=!S.fade); T('fEnh',()=>S.enhance=!S.enhance); T('fSharp',()=>S.fx.sharp=!S.fx.sharp);
  T('fDnL',()=>S.fx.denoise=S.fx.denoise==='light'?'':'light'); T('fDnS',()=>S.fx.denoise=S.fx.denoise==='strong'?'':'strong');
  T('fDeb',()=>S.fx.deband=!S.fx.deband); T('fDei',()=>S.fx.deint=!S.fx.deint); T('fStab',()=>S.fx.stab=!S.fx.stab);
  T('fAdn',()=>S.fx.aden=!S.fx.aden); T('fLoud',()=>S.fx.loud=!S.fx.loud);
  T('fI0',()=>S.fx.interp=0); T('fI30',()=>S.fx.interp=30); T('fI60',()=>S.fx.interp=60);
  T('aI0',()=>S.ai.scale=0); T('aI2',()=>S.ai.scale=2); T('aI4',()=>S.ai.scale=4); T('aG',()=>S.ai.style='general'); T('aA',()=>S.ai.style='anime');
}
function setTrim(a,b){
  let [s,e]=trimRange(); if(a!=null) s=Math.max(0,Math.min(a,e-0.2)); if(b!=null) e=Math.min(dur,Math.max(b,s+0.2));
  S.trim = (s<=0.05 && e>=dur-0.05) ? null : [s,e]; drawTl(); drawTools();
}

// ---------- معاينة التحويلات ----------
function applyT(){
  const sx = S.flipH?-1:1, sy = S.flipV?-1:1, odd = S.rot%180!==0;
  const w = wrap.clientWidth, h = wrap.clientHeight || 1;
  const k = odd ? Math.min(1, w/h) : 1;
  stage.style.height = (odd ? Math.max(w, h)*Math.min(1,1) : h) + 'px';
  wrap.style.transform = `rotate(${S.rot}deg) scale(${sx*k},${sy*k})`;
  v.style.filter = `brightness(${1+S.color.b}) contrast(${S.color.c}) saturate(${S.color.s})`;
}

// ---------- الرسم فوق الفيديو ----------
function sc(){ return v.videoWidth ? v.videoWidth / wrap.clientWidth : 1; }
function redraw(){
  ov.width = wrap.clientWidth; ov.height = wrap.clientHeight;
  const c = ov.getContext('2d'); c.clearRect(0,0,ov.width,ov.height); const k = 1/sc();
  document.querySelectorAll('.bl').forEach(e=>e.remove());
  S.blurs.forEach(r=>{ const d=document.createElement('div'); d.className='bl'; d.style.cssText=`left:${r.x*k}px;top:${r.y*k}px;width:${r.w*k}px;height:${r.h*k}px`; wrap.appendChild(d); });
  const cr = (tool==='crop' && tmpRect) ? tmpRect : (S.crop ? S.crop : null);
  if(cr && (tool==='crop' || S.crop)){
    c.fillStyle='rgba(0,0,0,.6)'; c.beginPath(); c.rect(0,0,ov.width,ov.height); c.rect(cr.x*k,cr.y*k,cr.w*k,cr.h*k); c.fill('evenodd');
    c.strokeStyle='#69f0ae'; c.lineWidth=2; c.strokeRect(cr.x*k,cr.y*k,cr.w*k,cr.h*k);
  }
  if(tool==='blur' && tmpRect){ c.strokeStyle='#ff4081'; c.lineWidth=2; c.setLineDash([6,4]); c.strokeRect(tmpRect.x*k,tmpRect.y*k,tmpRect.w*k,tmpRect.h*k); }
  if(S.text.on && S.text.t){ c.fillStyle='#'+S.text.col; c.font=Math.max(10,S.text.size*k)+'px sans-serif'; c.textBaseline='top';
    const tw=c.measureText(S.text.t).width, m=10*k, W=ov.width,H=ov.height, th=S.text.size*k;
    const pos={TL:[m,m],TR:[W-tw-m,m],C:[(W-tw)/2,(H-th)/2],BL:[m,H-th-m],BR:[W-tw-m,H-th-m]}[S.text.pos]||[m,m]; c.fillText(S.text.t,pos[0],pos[1]); }
}
function pt(e){ return {x:e.offsetX*sc(), y:e.offsetY*sc()}; }
ov.addEventListener('pointerdown',e=>{ if(tool!=='crop'&&tool!=='blur') return; ov.setPointerCapture(e.pointerId); drag=pt(e); tmpRect={x:drag.x,y:drag.y,w:0,h:0}; });
ov.addEventListener('pointermove',e=>{ if(!drag) return; const p=pt(e); tmpRect={x:Math.min(drag.x,p.x),y:Math.min(drag.y,p.y),w:Math.abs(p.x-drag.x),h:Math.abs(p.y-drag.y)}; redraw(); });
ov.addEventListener('pointerup',e=>{
  if(!drag) return; drag=null; const r=tmpRect; tmpRect=null;
  if(r && r.w>8 && r.h>8){
    const W=v.videoWidth,H=v.videoHeight, ev=n=>Math.max(2,Math.round(n/2)*2);
    const q={x:Math.max(0,ev(r.x)),y:Math.max(0,ev(r.y)),w:ev(Math.min(r.w,W-r.x)),h:ev(Math.min(r.h,H-r.y))};
    if(tool==='crop'){ S.crop=q; S.aspect=''; } else { S.blurs.push({...q,strength:blurStrength}); }
    drawPanel(); drawTools();
  }
  redraw();
});

// ---------- الشريط الزمني والتشغيل ----------
function drawTl(){
  if(!dur) return; const pc=t=>(t/dur*100)+'%'; let h='';
  const [a,b]=trimRange(); h+=`<i style="left:0;width:${pc(a)};background:#000a"></i><i style="left:${pc(b)};right:0;background:#000a"></i>`;
  S.cuts.forEach(c=>h+=`<i style="left:${pc(c[0])};width:${(c[1]-c[0])/dur*100}%;background:#ff1744"></i>`);
  if(cutStart!=null) h+=`<i style="left:${pc(cutStart)};width:2px;background:#ffd600"></i>`;
  $('tl').innerHTML=h;
}
function tick(){
  $('time').textContent = fmt(v.currentTime)+' / '+fmt(dur);
  if(dur) $('seek').value = v.currentTime/dur*1000;
  const [a,b]=trimRange();
  if(!v.paused){
    for(const c of S.cuts){ if(v.currentTime>=c[0] && v.currentTime<c[1]-0.02){ v.currentTime=c[1]; break; } }
    if(v.currentTime>=b-0.03){ v.pause(); v.currentTime=b; }
  }
  $('bPlay').textContent = v.paused ? '▶' : '⏸';
}
v.addEventListener('loadedmetadata',()=>{ dur=v.duration||0; drawTl(); drawPanel(); setTimeout(()=>{applyT();redraw();},60); });
v.addEventListener('timeupdate',tick); v.addEventListener('play',tick); v.addEventListener('pause',tick);
v.addEventListener('error',()=>{ $('time').textContent='تعذّر تشغيل الرابط'; });
window.addEventListener('resize',()=>{applyT();redraw();});
$('bPlay').onclick=()=>{ if(v.paused){ const [a,b]=trimRange(); if(v.currentTime<a||v.currentTime>=b-0.05) v.currentTime=a; v.play(); } else v.pause(); };
$('bBack').onclick=()=>{v.currentTime=Math.max(0,v.currentTime-5);}; $('bFwd').onclick=()=>{v.currentTime=Math.min(dur,v.currentTime+5);};
$('seek').oninput=e=>{ if(dur) v.currentTime=e.target.value/1000*dur; };
v.onclick=()=>$('bPlay').click();
$('bReset').onclick=()=>{ Object.assign(S,{trim:null,cuts:[],crop:null,blurs:[],rot:0,flipH:false,flipV:false,speed:1,vol:1,mute:false,color:{b:0,c:1,s:1},text:{on:false,t:'',pos:'BR',size:36,col:'ffffff'},fade:false,enhance:false,aspect:'',fx:{deint:false,denoise:'',deband:false,stab:false,sharp:false,aden:false,loud:false,interp:0},ai:{scale:0,style:'general'}}); v.playbackRate=1; v.volume=1; v.muted=false; cutStart=null; applyT(); drawTools(); drawPanel(); drawTl(); redraw(); };

// ---------- التصدير ----------
function ops(){
  const o=[], [a,b]=trimRange();
  if(S.trim) o.push({id:'trim',label:'قص',value:{start:+a.toFixed(2),end:+b.toFixed(2)}});
  const cuts=S.cuts.map(c=>({start:+Math.max(c[0],a).toFixed(2),end:+Math.min(c[1],b).toFixed(2)})).filter(c=>c.end>c.start);
  if(cuts.length) o.push({id:'cut',label:'حذف مقاطع',value:cuts});
  if(S.blurs.length) o.push({id:'blur',label:'طمس',value:S.blurs});
  if(S.crop) o.push({id:'crop',label:'اقتصاص',value:S.crop}); else if(S.aspect) o.push({id:'aspect',label:'نسبة',value:S.aspect});
  if(S.rot) o.push({id:'rotate',label:'تدوير',value:S.rot});
  if(S.flipH||S.flipV) o.push({id:'flip',label:'قلب',value:(S.flipH?'h':'')+(S.flipV?'v':'')});
  if(S.color.b||S.color.c!==1||S.color.s!==1) o.push({id:'color',label:'ألوان',value:{brightness:S.color.b,contrast:S.color.c,saturation:S.color.s}});
  if(S.speed!==1) o.push({id:'speed',label:'سرعة',value:S.speed});
  if(S.mute) o.push({id:'mute',label:'كتم',value:true}); else if(S.vol!==1) o.push({id:'volume',label:'صوت',value:S.vol});
  if(S.text.on&&S.text.t) o.push({id:'watermark',label:'نص',value:{type:'text',text:S.text.t,position:S.text.pos,font_size:S.text.size,color:S.text.col,opacity:1}});
  if(S.fade) o.push({id:'fade',label:'فيد',value:null});
  if(S.enhance) o.push({id:'enhance',label:'تحسين',value:null});
  if(S.fx.deint) o.push({id:'deinterlace',label:'إزالة التشابك',value:true});
  if(S.fx.denoise) o.push({id:'denoise',label:'ضجيج',value:S.fx.denoise});
  if(S.fx.deband) o.push({id:'deband',label:'تقطّع',value:true});
  if(S.fx.stab) o.push({id:'stabilize',label:'تثبيت',value:true});
  if(S.fx.sharp) o.push({id:'sharpen',label:'شحذ',value:true});
  if(S.fx.aden) o.push({id:'audio_denoise',label:'ضجيج الصوت',value:true});
  if(S.fx.loud) o.push({id:'loudnorm',label:'علو الصوت',value:true});
  if(S.fx.interp) o.push({id:'interpolate',label:'استيفاء',value:S.fx.interp});
  if(S.ai.scale) o.push({id:'esrgan',label:'رفع الدقة AI',value:{scale:S.ai.scale,style:S.ai.style}});
  return o;
}
$('bExport').onclick=()=>{ const o=ops(); if(!o.length){ alert('لم تُجرِ أي تعديل بعد'); return; }
  if(window.Editor) Editor.postMessage(JSON.stringify({ops:o})); else alert(JSON.stringify(o)); };
drawTools(); drawPanel();
</script></body></html>
''';
