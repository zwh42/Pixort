
  'use strict';
  const KEY='photo-organize-prototype-v1';
  const languageChoice=window.KACHA_CHOICE;
  const locale=window.KACHA_LOCALE==='zh'?'zh-CN':'en-US';
  const app=document.getElementById('app'), dialog=document.getElementById('dialog');
  const esc=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  function svgURI(body){return 'data:image/svg+xml;charset=utf-8,'+encodeURIComponent(body)}
  const placeholder=svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="600" height="800"><rect width="600" height="800" fill="#f2f2f3"/><text x="300" y="390" text-anchor="middle" font-family="sans-serif" font-size="24" fill="#777">样例照片暂未加载</text><text x="300" y="430" text-anchor="middle" font-family="sans-serif" font-size="18" fill="#888">仍可体验选择与复核</text></svg>');
  const screenshot=svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="600" height="1000"><rect width="600" height="1000" fill="#fff"/><text x="48" y="68" font-family="sans-serif" font-size="22">9:41</text><text x="48" y="176" font-family="sans-serif" font-size="46" font-weight="600">周末计划</text><text x="48" y="230" font-family="sans-serif" font-size="22" fill="#777">备忘录 · 演示截图</text><path d="M48 270H552 M48 372H552 M48 474H552 M48 576H552" stroke="#ddd"/><g font-family="sans-serif" font-size="27" fill="#333"><text x="48" y="332">去湖边走一走</text><text x="48" y="434">整理旅行照片</text><text x="48" y="536">读完那本书</text></g><text x="48" y="922" font-family="sans-serif" font-size="20" fill="#999">仅用于原型演示</text></svg>');
  const artwork=['lake','city','mountain','coffee'].map(name=>window.PIXORT_ARTWORK?.[name]||'artwork/'+name+'.jpg');
  const photo=(id,image,date,place,lat,lon,extra={})=>({id,image:artwork[image-1],date,place,lat,lon,name:'照片 '+id.slice(1).padStart(2,'0'),kind:'photo',live:false,cloud:false,favorite:false,group:null,...extra});
  const PHOTOS=[
    photo('p1',1,'2026-08-03T09:16:00','杭州 · 西湖',30.25,120.15,{name:'湖上日出',favorite:true,group:'duplicate1'}),
    photo('p2',1,'2026-08-03T09:16:02','杭州 · 西湖',30.25,120.15,{name:'湖上日出 · 副本',group:'duplicate1',cloud:true}),
    photo('p3',2,'2026-08-03T11:28:00','杭州 · 西湖',30.252,120.154,{name:'沿街建筑 · 实况',live:true,group:'similar1',favorite:true}),
    photo('p4',2,'2026-08-03T11:28:03','杭州 · 西湖',30.252,120.154,{name:'沿街建筑 · 静态',group:'similar1',cloud:true}),
    photo('p5',3,'2026-08-04T16:42:00','杭州 · 西湖',30.24,120.14,{name:'山与湖',live:true,group:'similar2',cloud:true}),
    photo('p6',3,'2026-08-04T16:42:05','杭州 · 西湖',30.24,120.14,{name:'山与湖 · 另一帧',group:'similar2',burst:true}),
    photo('p7',4,'2026-08-16T10:18:00','上海 · 黄浦',31.23,121.47,{name:'一段旅行',live:true}),
    photo('p8',4,'2026-08-16T10:18:08','上海 · 黄浦',31.23,121.47,{name:'旅行短片',kind:'video'}),
    photo('p9',1,'2026-09-01T21:05:00','无位置信息',null,null,{name:'周末计划',kind:'screenshot',image:screenshot,group:'duplicate2'}),
    photo('p10',1,'2026-09-01T21:05:02','无位置信息',null,null,{name:'周末计划 · 副本',kind:'screenshot',image:screenshot,group:'duplicate2'}),
    photo('p11',1,'2026-09-05T18:30:00','无位置信息',null,null,{name:'操作录屏',kind:'screenrecord',image:screenshot}),
    photo('p12',4,'2026-08-17T08:30:00','上海 · 黄浦',31.231,121.471,{name:'清晨一刻',burst:true})
  ];
  const DEMO_PLACES=[{id:"zhejiang",title:"浙江省",parent:"",aliases:["\u6d59\u6c5f", "\u6d59\u6c5f\u7701", "zhejiang"]},{id:"hangzhou",title:"杭州",parent:"浙江省",aliases:["\u676d\u5dde", "hangzhou"]},{id:"xihu",title:"西湖区",parent:"杭州",aliases:["\u897f\u6e56", "\u897f\u6e56\u533a", "xihu", "\u676d\u5dde", "hangzhou"]},{id:"shanghai",title:"上海",parent:"",aliases:["\u4e0a\u6d77", "shanghai"]},{id:"huangpu",title:"黄浦区",parent:"上海",aliases:["\u9ec4\u6d66", "\u9ec4\u6d66\u533a", "huangpu", "\u4e0a\u6d77", "shanghai"]}];
  PHOTOS.forEach(p=>{p.placeIDs=p.lat===null?[]:(['p7','p8','p12'].includes(p.id)?['shanghai','huangpu']:['zhejiang','hangzhou','xihu']);});
  function placeNormalize(value){return value.normalize('NFKD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^\p{L}\p{N}]/gu,'');}
  function placeDistance(a,b){let prev=Array.from({length:b.length+1},(_,i)=>i);for(let i=0;i<a.length;i++){let row=[i+1];for(let j=0;j<b.length;j++)row.push(Math.min(row[j]+1,prev[j+1]+1,prev[j]+(a[i]===b[j]?0:1)));prev=row;}return prev[b.length];}
  function placeMatches(query,values){if(!query.trim())return true;const terms=query.trim().split(/\s+/).map(placeNormalize).filter(Boolean),candidates=values.map(placeNormalize);return terms.length>0&&terms.every(t=>candidates.some(c=>c.includes(t)||(t.length>=4&&t.length<=80&&c.length<=80&&Math.abs(t.length-c.length)<=(t.length>=8?2:1)&&placeDistance(t,c)<=(t.length>=8?2:1))));}
  function placeFilter(p,scope){if(!p.placeIDs.length)return !!(scope.unknownPlace||scope.includeUnknown);if(scope.unknownPlace)return false;if(scope.placeID)return p.placeIDs.includes(scope.placeID);return placeMatches(scope.placeQuery||'',p.placeIDs.flatMap(id=>DEMO_PLACES.find(x=>x.id===id).aliases));}
  function placeSummary(scope){return scope.unknownPlace?'地点未识别':(DEMO_PLACES.find(x=>x.id===scope.placeID)?.title||scope.placeQuery||'全部地点');}
  function placeSuggestions(scope){return DEMO_PLACES.filter(p=>placeMatches(scope.placeQuery||'',p.aliases)).map(p=>({...p,count:swipeCandidates({...scope,location:false,placeQuery:'',placeID:p.id,unknownPlace:false,includeUnknown:false}).length})).filter(p=>p.count>0).sort((a,b)=>b.count-a.count||a.id.localeCompare(b.id));}
  function locationFields(){const all={...draft,location:false,placeQuery:'',placeID:null,unknownPlace:false,includeUnknown:false},total=swipeCandidates(all).length,unknown=swipeCandidates({...all,unknownPlace:true}).length,suggestions=placeSuggestions(draft);return `<div class="scope-fields"><div class="field"><label for="scope-place-query">搜索地点</label><input id="scope-place-query" type="search" maxlength="120" value="${esc(draft.placeQuery||'')}" placeholder="省、市、区县或拼音"></div><p class="footnote">支持中文、英文、拼音、部分名称和近似拼写。</p><div class="preset-row"><button data-action="location-clear">全部地点 · ${total}</button><button data-action="place-unknown" aria-pressed="${!!draft.unknownPlace}">地点未识别 · ${unknown}</button></div><p class="section-label">常用地点</p>${suggestions.map(p=>`<button class="row compact" data-action="place-preset" data-place="${p.id}" aria-pressed="${draft.placeID===p.id}"><span class="row-copy"><span class="row-title">${esc(p.title)}</span><span class="row-detail">${esc(p.parent)}</span></span><span>约 ${p.count} 张</span></button>`).join('')||'<p class="footnote">没有匹配的已识别地点</p>'}<div class="field"><label for="scope-unknown">同时包含地点未识别的照片</label><input id="scope-unknown" type="checkbox" ${draft.includeUnknown?'checked':''}></div><p class="footnote">数量仅包含当前范围内已识别且未受保护的照片。地点为演示数据，网页不请求地点服务。</p></div>`;}
  const GROUPS={duplicate1:'duplicate',duplicate2:'duplicate',similar1:'similar',similar2:'similar'};
  const CONTENT={
    people:['p3','p4','p5'],nature:['p1','p2','p5','p6'],food:['p7','p12'],text:['p9','p10']
  };
  const CATEGORIES={
    all:'全部照片',people:'有人物',nature:'自然风景',food:'美食',text:'文字资料',
    duplicate:'重复照片',similar:'相似照片',screenshot:'截图',live:'实况照片',video:'视频',screenrecord:'录屏',burst:'连拍'
  };
  const byID=id=>PHOTOS.find(p=>p.id===id);
  const defaultScope=()=>({category:'all',start:'',end:'',placeQuery:'',placeID:null,unknownPlace:false,location:false,lat:30.25,lon:120.15,radius:10,includeUnknown:false,cameras:[],albums:[],tags:[],favorite:'any'});
  let state={version:1,session:null,deleted:[],lastResult:null},page='home',draft=defaultScope(),revisitID=null,showTime=false,showLocation=false,saveError=false,toastTimer,modalState=null;
  try{
    const saved=JSON.parse(localStorage.getItem(KEY));
    if(saved&&saved.version===1&&Array.isArray(saved.deleted)){
      state=saved;
      const s=state.session;
      if(s){
        s.scope={...defaultScope(),...s.scope};
        draft={...s.scope};
        s.ids=s.ids.filter(id=>byID(id)&&!state.deleted.includes(id));
        s.decisions=s.decisions||{};
        s.history=s.history||[];
        s.cursor=s.ids.findIndex(id=>!s.decisions[id]);
      }
    }
  }catch(e){saveError=true}
  state.protected=state.protected||{};
  const isProtected=id=>Object.prototype.hasOwnProperty.call(state.protected,id);
  const libraryPhotos=()=>PHOTOS.filter(p=>!state.deleted.includes(p.id));
  const available=()=>libraryPhotos().filter(p=>!isProtected(p.id));
  const session=()=>state.session;
  const categoryName=c=>Object.hasOwn(CATEGORIES,c)?CATEGORIES[c]:CATEGORIES.all;
  const decisionLabel=d=>({keep:'已保留',delete:'待删除',later:'稍后再看'}[d]||'未决定');
  const decision=id=>session()?.decisions[id]||null;
  const taskPhotos=()=>session()?session().ids.filter(id=>!isProtected(id)).map(byID).filter(Boolean):[];
  const reviewItems=()=>taskPhotos().filter(p=>decision(p.id)==='delete'&&!session().inherited?.includes(p.id));
  const remainingIDs=()=>session()?.ids.filter(id=>!decision(id))??landingIDs();
  function save(){syncReviewQueue();try{localStorage.setItem(KEY,JSON.stringify(state));saveError=false;return true}catch(e){saveError=true;return false}}
  function toast(text){const el=document.getElementById('toast');el.textContent=text;el.hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>el.hidden=true,2500)}
  function goto(next){
    if(next==='queue'){
      revisitID=null;
      reviewSelection.clear();
      queueItems().forEach(p=>promptedIDs.add(p.id));
    }
    page=next;render();window.scrollTo({top:0,behavior:'instant'});
  }
  function navigation(title,back='home',right=''){return `<nav class="nav" aria-label="页面导航"><div class="nav-side"><button id="nav-back" data-action="nav" data-page="${back}" aria-label="${back==='home'?'返回首页':back==='scope'?'高级功能':'返回整理'}">‹ ${back==='home'?'首页':'返回'}</button></div><div class="nav-title">${title}</div><div class="nav-side end">${right}<button class="settings-button" data-action="settings" aria-label="设置">⋯</button></div></nav>`}
  function image(p,extra=''){return `<img src="${esc(p.image)}" alt="${esc(p.name)}" draggable="false" ${extra}>`}
  function typeLabel(p){return p.live?'LIVE 示例':p.kind==='screenshot'?'截图':p.kind==='screenrecord'?'录屏示例':p.kind==='video'?'视频示例':p.burst?'连拍示例':'照片'}
  const dateFormat=new Intl.DateTimeFormat(locale,{year:'numeric',month:'short',day:'numeric'});
  const weekdayFormat=new Intl.DateTimeFormat(locale,{weekday:'short'});
  const timeFormat=new Intl.DateTimeFormat(locale,{hour:'2-digit',minute:'2-digit'});
  function dateLabel(p){const date=new Date(p.date);return dateFormat.format(date)+' '+timeFormat.format(date)}
  function snapshot(){const s=session();s.history.push({decisions:{...s.decisions},inherited:s.inherited,cursor:s.cursor,error:s.error||null});if(s.history.length>60)s.history.shift()}
  function choose(id,value){
    if(!['keep','delete','later'].includes(value)||isProtected(id))return;
    if(page==='revisit'){
      if(id!==revisitID||state.queue[id]?.intent!=='later')return;
      if(value==='later'||queueDecision(id,value))goto('queue');
      return;
    }
    if(page!=='home'||!id||id!==remainingIDs()[0])return;
    if(!session())state.session=makeSession(landingIDs(),defaultScope(),true);
    const s=session();
    snapshot();
    s.decisions[id]=value;
    s.error=null;
    s.cursor=s.ids.findIndex(id=>!s.decisions[id]);
    save();render();
  }
  function undo(){
    const s=session(),previous=s?.history.pop();
    if(!previous)return;
    s.decisions=previous.decisions;s.inherited=previous.inherited;
    s.cursor=previous.cursor;s.error=previous.error;
    save();render();toast('已撤销上一次操作');
  }
  function distance(a,b,c,d){const rad=v=>v*Math.PI/180;const x=Math.sin(rad(c-a)/2)**2+Math.cos(rad(a))*Math.cos(rad(c))*Math.sin(rad(d-b)/2)**2;return 6371*2*Math.atan2(Math.sqrt(x),Math.sqrt(Math.max(0,1-x)))}
  function matchesCategory(p,c){if(c==='all')return true;if(Object.hasOwn(CONTENT,c))return CONTENT[c].includes(p.id);if(c==='duplicate'||c==='similar')return p.group&&GROUPS[p.group]===c;if(c==='live')return p.live;if(c==='burst')return p.burst;if(c==='video')return p.kind==='video'||p.kind==='screenrecord';return p.kind===c}
  function filtered(scope,category=scope.category){
    const inScope=available().filter(p=>{if(!originMatches(p,scope))return false;const date=p.date.slice(0,10);if(scope.start&&date<scope.start||scope.end&&date>scope.end)return false;if(scope.placeQuery||scope.placeID||scope.unknownPlace){if(!placeFilter(p,scope))return false}else if(scope.location){if(p.lat===null){if(!scope.includeUnknown)return false}else if(distance(scope.lat,scope.lon,p.lat,p.lon)>scope.radius)return false}return true});
    if(category==='duplicate'||category==='similar'){
      const memberCounts=new Map();
      for(const p of inScope)if(matchesCategory(p,category))memberCounts.set(p.group,(memberCounts.get(p.group)||0)+1);
      return inScope.filter(p=>matchesCategory(p,category)&&memberCounts.get(p.group)>=2);
    }
    return inScope.filter(p=>matchesCategory(p,category));
  }
  const CAMERAS=[['iphone17','Apple iPhone 17 Pro'],['iphone13','Apple iPhone 13'],['sony','Sony ILCE-7M4'],['noMetadata','未找到设备信息'],['unread','设备信息待读取／暂不可用']];
  const ALBUMS=[['unfiled','未归入相册'],['travel','旅行样例'],['saved','保存样例']];
  const SOURCE_TAGS=[['thisDevice','本机拍摄'],['otherPhone','其他手机'],['cameraImport','相机导入'],['wechat','微信保存'],['feishu','飞书保存'],['other','其他来源']];
  PHOTOS.forEach((p,i)=>{p.camera=i<5?'iphone17':i<7?'sony':i===11?'iphone13':p.kind==='screenshot'?'noMetadata':'unread';p.albumIDs=p.kind==='screenshot'?[]:[i<8?'travel':'saved'];});
  // Demo values only. Keys stay stable when the user switches languages.
  const demoInfo={
    p1:[5712,4284,'HEIC','main',24,100], p2:[5712,4284,'HEIC','main',24,100],
    p3:[3024,4032,'HEIC','main',24,200], p4:[3024,4032,'JPEG','main',24,200],
    p5:[4000,3000,'HEIC','wide',13,400], p6:[7008,4672,'JPEG','zoom',35,400],
    p7:[3000,3000,'JPEG','zoom',50,800], p8:[3840,2160],
    p9:[1170,2532,'PNG'], p10:[1170,2532,'PNG'], p11:[720,1280],
    p12:[3000,2000,'HEIC','main',26,200]
  };
  for(const p of PHOTOS){
    const [width,height,format,lens,focal,iso]=demoInfo[p.id],mp=width*height/1e6;
    const missing=format?'none':'video';
    p.info={
      orientation:width===height?'square':width>height?'landscape':'portrait',
      pixels:mp<2?'small':mp<8?'medium':mp<12?'large':mp<24?'high':'ultra',
      format:format||missing,lens:lens||missing,focal:String(focal||missing),iso:String(iso||missing)
    };
  }
  const INFO_FIELDS=[
    ['orientation','画面方向',{landscape:'横向',portrait:'竖向',square:'正方形'}],
    ['pixels','像素',{small:'低于 200 万',medium:'200 万至不足 800 万',large:'800 万至不足 1200 万',high:'1200 万至不足 2400 万',ultra:'2400 万及以上'}],
    ['format','文件格式',{}],
    ['lens','镜头',{main:'主摄',wide:'超广角',zoom:'FE 24–70mm F2.8 GM'}],
    ['focal','等效焦距',{}],
    ['iso','感光度',{}]
  ].map(([key,title,labels])=>{
    const values=[...new Set(PHOTOS.map(p=>p.info[key]))];
    const options=values.map(value=>{
      const label=labels[value]||({none:'未记录',video:'视频不适用'})[value];
      return [value,label||(key==='focal'?value+' mm':key==='iso'?'ISO '+value:value)];
    });
    return {key,title,options};
  });
  function detailSummary(scope){
    return INFO_FIELDS.flatMap(({key,title,options})=>{
      const names=options.filter(([id])=>scope[key]?.includes(id))
        .map(([id,name])=>id==='none'||id==='video'?title+' · '+name:name);
      return names.length?[names.join(' / ')]:[];
    }).join(' · ');
  }
  function infoSummary(scope){
    return [scope.placeQuery||scope.placeID||scope.unknownPlace?placeSummary(scope):'',
      scope.cameras?.map(cameraTitle).join(' / '),detailSummary(scope)].filter(Boolean).join(' · ')||'不限';
  }
  const sourceTags=id=>state.sourceTags?.[id]||[];
  const sourceTitle=value=>SOURCE_TAGS.find(([id])=>id===value)?.[1]||'';
  const cameraTitle=value=>CAMERAS.find(([id])=>id===value)?.[1]||'设备信息待读取';
  const albumTitle=value=>ALBUMS.find(([id])=>id===value)?.[1]||'已选相册（当前不可用）';
  let filterDraft=null,tagIDs=[],tagSelection=new Set();
  function originMatches(p,scope){
    if(scope.cameras?.length&&!scope.cameras.includes(p.camera))return false;
    if(INFO_FIELDS.some(({key})=>scope[key]?.length&&!scope[key].includes(p.info[key])))return false;
    if(scope.albums?.length&&!scope.albums.some(id=>id==='unfiled'?p.albumIDs?.length===0:p.albumIDs?.includes(id)))return false;
    if(scope.favorite==='only'&&!p.favorite||scope.favorite==='exclude'&&p.favorite)return false;
    if(scope.tags?.length&&!scope.tags.some(tag=>sourceTags(p.id).includes(tag)))return false;
    return true;
  }
  function originSummary(scope){const parts=[];
    if(scope.cameras?.length)parts.push(scope.cameras.map(cameraTitle).join(' / '));
    if(scope.albums?.length)parts.push(scope.albums.map(albumTitle).join(' / '));
    if(scope.favorite&&scope.favorite!=='any')parts.push(scope.favorite==='only'?'仅收藏':'排除收藏');
    if(scope.tags?.length)parts.push(scope.tags.map(sourceTitle).join(' / '));
    return parts.join(' · ')||'不限';
  }
  let scopeBeforeInfo=null,infoField='place';
  function placeSelected(value){
    return value==='current'||(value==='unknown'?draft.unknownPlace:draft.placeID===value);
  }
  function infoPlace(scope,value){
    return {...scope,location:false,placeID:value==='unknown'?null:value,placeQuery:'',
      unknownPlace:value==='unknown',includeUnknown:false};
  }
  function infoPicker({key,title,options}){
    const selected=options.filter(([id])=>key==='place'?placeSelected(id):draft[key]?.includes(id));
    return `<button id="info-field-${key}" data-action="info-field" data-field="${key}" aria-controls="info-results" aria-pressed="${infoField===key}">
      <span class="info-icon">${icon(key)}</span><span class="row-copy">${title}
      ${selected.length?`<small>${esc(selected.map(([,name])=>name).join(' / '))}</small>`:''}</span>
    </button>`;
  }
  function infoSection({key,title,options}){
    const choices=options.map(([value,name])=>{
      const selected=key==='place'?placeSelected(value):draft[key]?.includes(value);
      const items=swipeCandidates(key==='place'?(selected?draft:infoPlace(draft,value)):{...draft,[key]:[value]});
      return `<button class="row compact filter-option" id="info-${key}-${value}" data-action="info-toggle" data-field="${key}" data-value="${value}" aria-pressed="${!!selected}">
        <span class="info-preview" aria-hidden="true">${items.length?image(items[0]):icon(key)}</span>
        <span class="row-copy">${esc(name)}</span><span class="row-count">${items.length}</span>
        <span class="check" aria-hidden="true">${selected?icon('check'):''}</span>
      </button>`;
    });
    return `<section id="info-results" aria-labelledby="info-heading">
      <h2 class="section-label" id="info-heading">${key==='focal'?'等效焦距（35 mm）':title}</h2>
      <div class="rows">${choices.join('')}</div></section>`;
  }
  function infoPage(){
    const count=swipeCandidates(draft).length;
    const places=DEMO_PLACES.filter(p=>['hangzhou','shanghai',draft.placeID].includes(p.id)).map(p=>[p.id,p.title]);
    places.push(['unknown','地点未识别']);
    if(draft.location||draft.placeQuery&&!draft.placeID&&!draft.unknownPlace){
      places.unshift(['current',draft.location?'上次坐标范围':draft.placeQuery]);
    }
    const fields=[{key:'place',title:'地点',options:places},{key:'cameras',title:'拍摄设备',options:CAMERAS},...INFO_FIELDS];
    return navigation('按照片信息选片','scope')+`
      <div class="content info-page">
        <p class="footnote">照片信息为演示数据。地点单选，其他条件可多选。轻点已选项即可取消。</p>
        <div class="info-fields">${fields.map(infoPicker).join('')}</div>
        ${infoSection(fields.find(field=>field.key===infoField)||fields[0])}
      </div>
      <div class="footer info-footer">
        <div class="info-status"><strong role="status">${count?`符合条件 ${count} 项`:'当前范围没有照片'}</strong>
          <button id="info-clear" data-action="info-clear">${icon('reset')}清除条件</button>
        </div>
        <button class="primary" id="info-apply" data-action="info-apply">${icon('check')}应用</button>
      </div>`;
  }
  function openPhotoInfo(){
    scopeBeforeInfo=draft;
    infoField='place';
    goto('info');
  }
  function togglePhotoInfo(key,value){
    if(key==='place'){
      draft=infoPlace(draft,placeSelected(value)?null:value);
    }else{
      const values=new Set(draft[key]||[]);
      if(values.has(value))values.delete(value);else values.add(value);
      draft={...draft,[key]:[...values]};
    }
    render();
  }
  function sourceFilters(open=true){
    if(open)filterDraft=JSON.parse(JSON.stringify(draft));
    const row=(field,id,title)=>{const selected=filterDraft[field]?.includes(id),count=swipeCandidates({...filterDraft,[field]:[id]}).length;
      return `<button class="row compact filter-option" data-action="filter-option" data-field="${field}" data-value="${id}" aria-pressed="${!!selected}"><span class="check" aria-hidden="true">${selected?'✓':''}</span><span class="row-copy">${esc(title)}</span><span class="row-count">${count}</span></button>`;};
    const section=(field,title,choices)=>`<p class="section-label">${title}</p><button class="text-button" data-action="filter-any" data-field="${field}" aria-pressed="${!filterDraft[field]?.length}">不限</button>${choices.map(([id,title])=>row(field,id,title)).join('')}`;
    openDialog(`<div class="dialog-head"><button data-action="dialog-close">取消</button><h2>设备与来源</h2><button id="filters-apply" data-action="filters-apply">应用</button></div><div class="dialog-inner"><p class="footnote">同类可多选，条件之间共同生效。数量只包含当前可访问且未受保护的照片。</p><div class="field"><label for="filter-favorite">收藏状态</label><select id="filter-favorite">${[['any','不限收藏'],['only','仅收藏'],['exclude','排除收藏']].map(([id,title])=>`<option value="${id}" ${(filterDraft.favorite||'any')===id?'selected':''}>${title}</option>`).join('')}</select></div>${row('albums','unfiled',albumTitle('unfiled'))}${section('cameras','拍摄设备',CAMERAS)}<p class="footnote">设备和相册均为演示数据，不代表样例图片的真实来源。</p>${section('albums','所属相册',ALBUMS.filter(([id])=>id!=='unfiled'))}<p class="footnote">相册名不代表保存来源；同名相册仍是独立相册。</p>${section('tags','来源标签 · 你标记的',SOURCE_TAGS)}<p class="footnote">微信、飞书和本机来源由你标记，不根据文件名或设备型号自动猜测。</p><button data-action="filters-clear">清除设备、相册与来源条件</button></div><div class="dialog-filter-footer" role="status">符合条件 ${swipeCandidates(filterDraft).length} 项</div>`,{type:'source-filters'});
  }
  function setSourceTags(ids,tag,remove=false){
    const valid=ids.filter(id=>byID(id)&&!state.deleted.includes(id));
    if(!valid.length)return false;
    const before=JSON.parse(JSON.stringify(state));state.sourceTags=state.sourceTags||{};
    for(const id of valid){const tags=new Set(sourceTags(id));if(!tag)tags.clear();else if(remove)tags.delete(tag);else tags.add(tag);if(tags.size)state.sourceTags[id]=[...tags];else delete state.sourceTags[id];}
    if(!save()){state=before;toast('来源标签未能保存，请重试。');return false;}
    render();toast('来源标签已保存');return true;
  }
  function sourceEditor(id,protectedView=false){if(!byID(id)||state.deleted.includes(id))return;
    openDialog(`<div class="dialog-head"><h2>标记来源</h2><button data-action="source-back" data-id="${id}" data-protected="${protectedView}">完成</button></div><div class="dialog-inner"><p class="footnote">来源标签 · 你标记的</p><p>${esc(cameraTitle(byID(id).camera))}</p><p class="footnote">这里只修改来源标签，不选择删除，也不改动照片。</p>${SOURCE_TAGS.map(([value,title])=>`<button class="row compact filter-option" data-action="source-toggle" data-id="${id}" data-value="${value}" data-protected="${protectedView}" aria-pressed="${sourceTags(id).includes(value)}"><span class="check" aria-hidden="true">${sourceTags(id).includes(value)?'✓':''}</span><span>${title}</span></button>`).join('')}<button data-action="source-clear" data-id="${id}" data-protected="${protectedView}">清除来源标签</button></div>`,{type:'source-editor',id});
  }
  const taggingAllowed=()=>tagIDs.filter(id=>byID(id)&&!state.deleted.includes(id)&&!isProtected(id));
  function taggingPage(){const ids=taggingAllowed(),selected=ids.filter(id=>tagSelection.has(id));
    return navigation('批量标记来源','scope')+`<div class="content"><p class="intro">这里只修改来源标签，不选择删除，也不改动照片。</p><div class="actions"><button data-action="tagging-all">选择当前范围</button><button data-action="tagging-none">清空选择</button></div><div class="photo-grid">${ids.map(id=>`<button class="tile-image" data-action="tagging-toggle" data-id="${id}" aria-label="选择 ${esc(byID(id).name)}" aria-pressed="${tagSelection.has(id)}">${image(byID(id))}<span class="check" aria-hidden="true">✓</span></button>`).join('')}</div></div><div class="footer"><button class="primary" id="tagging-menu" data-action="tagging-menu" ${selected.length?'':'disabled'}>标记已选 ${selected.length} 项</button></div>`;
  }
  function taggingMenu(){if(!taggingAllowed().some(id=>tagSelection.has(id)))return;openDialog(`<div class="dialog-head"><h2>来源标签 · 你标记的</h2><button data-action="dialog-close">取消</button></div><div class="dialog-inner">${SOURCE_TAGS.map(([id,title])=>`<button class="row compact" data-action="tagging-label" data-value="${id}">${title}</button>`).join('')}<button data-action="tagging-label" data-value="">清除来源标签</button></div>`,{type:'tagging-menu'});}
  function confirmTagging(tag){const ids=taggingAllowed().filter(id=>tagSelection.has(id));if(!ids.length)return;
    confirmDialog(`更新 ${ids.length} 项来源标签？`,tag?`添加标签：${sourceTitle(tag)}。已有标签会保留。`:'清除这些照片在 Pixort 中的所有来源标签。','确认',()=>{const valid=ids.filter(id=>!isProtected(id));if(setSourceTags(valid,tag||null)){tagSelection.clear();goto('scope');}},false);
  }

  function scopeProblem(){if(draft.start&&draft.end&&draft.start>draft.end)return '结束日期不能早于开始日期。';if(draft.location&&(!Number.isFinite(draft.lat)||draft.lat < -90||draft.lat>90||!Number.isFinite(draft.lon)||draft.lon < -180||draft.lon>180))return '请输入有效经纬度：纬度 −90 至 90，经度 −180 至 180。';return ''}
  function scopeDescription(scope){let parts=[];if(scope.start||scope.end)parts.push((scope.start||'最早')+' 至 '+(scope.end||'最近'));if(scope.placeQuery||scope.placeID||scope.unknownPlace)parts.push(placeSummary(scope));else if(scope.location)parts.push('上次坐标范围');if(originSummary(scope)!=='不限')parts.push(originSummary(scope));if(detailSummary(scope))parts.push(detailSummary(scope));return parts.join(' · ')||'全部时间 · 全部地点'}
  // Looking at the first photo never starts or replaces a saved task.
  function landingIDs(){return swipeCandidates(defaultScope()).map(p=>p.id)}
  function swipeCandidates(scope,category=scope.category){
    return filtered(scope,category).filter(p=>!state.queue?.[p.id]);
  }
  function makeSession(ids,scope,implicit=false){
    return {id:Date.now().toString(),createdAt:new Date().toISOString(),mode:'swipe',implicit,
      scope:JSON.parse(JSON.stringify(scope)),ids,decisions:{},cursor:0,history:[],error:null};
  }
  function scopeKey(scope){
    const fields={...defaultScope(),...scope};
    if(fields.placeID||fields.unknownPlace)fields.placeQuery='';
    if(!fields.location){delete fields.lat;delete fields.lon;delete fields.radius;}
    return JSON.stringify(Object.keys(fields).sort().flatMap(key=>{
      const value=fields[key];
      if(!Array.isArray(value))return [[key,value]];
      return value.length?[[key,[...value].sort()]]:[];
    }));
  }
  function canResume(){
    const s=session();
    return s&&!s.implicit&&remainingIDs().length>0&&scopeKey(s.scope)===scopeKey(draft);
  }
  function newTask(){
    if(canResume()){goto('home');return}
    if(scopeProblem()||!swipeCandidates(draft).length)return;
    const create=()=>{
      const ids=swipeCandidates(draft).map(p=>p.id);
      if(!ids.length){render();return}
      const previous=session();
      state.session=makeSession(ids,draft);
      if(!save()){state.session=previous;render();return}
      goto('home');
    };
    if(session()&&(remainingIDs().length||reviewItems().length)){
      confirmDialog('开始新的整理？','将进入新范围。之前的待删和稍后项目仍保留在高级功能的待复核清单中。','替换并开始',create,false);
    }else create();
  }
  function categoryRow(c){
    const selected=draft.category===c;
    const count=scopeProblem()?0:swipeCandidates(draft,c).length;
    return `<button class="row category-row ${selected?'selected':''}" id="category-${c}" data-action="category" data-category="${c}" aria-pressed="${selected}">
      <span class="check" aria-hidden="true">${selected?icon('check'):''}</span>
      <span class="row-copy row-title">${categoryName(c)}</span><span class="row-count">${count} 张</span>
    </button>`;
  }
  function dateFields(){
    return `<div class="scope-fields">
      <div class="field"><label for="scope-start">开始日期</label><input id="scope-start" type="date" value="${esc(draft.start)}"></div>
      <div class="field"><label for="scope-end">结束日期</label><input id="scope-end" type="date" value="${esc(draft.end)}"></div>
      <div class="preset-row"><button id="date-trip" data-action="date-trip">8 月杭州旅行</button><button id="date-clear" data-action="date-clear">不限时间</button></div>
      <p class="footnote">包含开始和结束当天。样例日期为 2026 年 8—9 月。</p>
    </div>`;
  }
  function scopePage(){
    const issue=scopeProblem(),resume=canResume();
    const count=issue?0:resume?remainingIDs().length:swipeCandidates(draft).length;
    const media=['live','video','screenrecord','burst'];
    const dates=draft.start||draft.end?esc((draft.start||'最早')+' — '+(draft.end||'最近')):'全部时间';
    const info=infoSummary(draft),hasFilters=scopeKey(draft)!==scopeKey(defaultScope());
    const remaining=session()?remainingIDs().length:0;
    return navigation('高级功能')+`<div class="content scope-page">
      ${remaining||queueItems().length?`<div class="rows saved-round">
        ${remaining?`<button class="row compact" id="resume-session" data-action="nav" data-page="home">
          ${icon('right')}<span class="row-copy row-title">接着看</span><span class="filter-value">还有 ${remaining} 张没看</span><span class="arrow">›</span>
        </button>`:''}
        ${queueItems().length?`<button class="row compact" id="pending-queue" data-action="nav" data-page="queue">
          ${icon('clock')}<span class="row-copy row-title">待删与稍后</span><span class="row-count">${queueItems().length}</span><span class="arrow">›</span>
        </button>`:''}
      </div>`:''}
      <div class="scope-label"><h1>选择整理范围</h1>
        ${hasFilters?`<button id="clear-scope" data-action="scope-clear">${icon('reset')}清除所有筛选</button>`:''}
      </div>
      <div class="rows">
        <button class="row compact" id="scope-info" data-action="open-info">
          <span class="info-icon">${icon('info')}</span>
          <span class="row-copy"><span class="row-title">照片信息</span>
          <span class="row-detail filter-summary">${info==='不限'?'地点、设备、镜头、格式等':esc(info)}</span></span><span class="arrow">›</span>
        </button>
        <button class="row compact" id="toggle-location" data-action="toggle-location" aria-expanded="${showLocation}">
          <span class="info-icon">${icon('place')}</span><span class="row-copy row-title">地点</span>
          <span class="filter-value">${esc(placeSummary(draft))}</span><span class="arrow">${showLocation?'−':'+'}</span>
        </button>${showLocation?locationFields():''}
        <button class="row compact" id="scope-origins" data-action="source-filters">
          <span class="info-icon">${icon('cameras')}</span><span class="row-copy row-title">设备与来源</span>
          <span class="filter-value">${esc(originSummary(draft))}</span><span class="arrow">›</span>
        </button>
        <button class="row compact" id="toggle-date" data-action="toggle-date" aria-expanded="${showTime}">
          <span class="info-icon">${icon('calendar')}</span><span class="row-copy row-title">时间</span>
          <span class="filter-value">${dates}</span><span class="arrow">${showTime?'−':'+'}</span>
        </button>${showTime?dateFields():''}
      </div>
      <h2 class="section-label">照片内容与类型</h2>
      <div class="rows">
        ${categoryRow('all')}
        <details class="photo-types" ${CONTENT[draft.category]?'open':''}><summary>按照片内容</summary>
          ${Object.keys(CONTENT).map(categoryRow).join('')}
        </details>
        ${['screenshot','similar','duplicate'].map(categoryRow).join('')}
        <details class="photo-types" ${media.includes(draft.category)?'open':''}><summary>其他照片类型</summary>
          ${media.map(categoryRow).join('')}
        </details>
      </div>
      <p class="footnote">内容和分组为预置样例。受保护、待删和稍后再看的照片不会进入新一轮。</p>
      ${!isOnline()?'<div class="offline-note" role="status">离线整理 · 选择保存在本机</div>':''}
      <div class="rows scope-records">
        <button class="row compact" id="protected-photos" data-action="nav" data-page="protected">${icon('lock')}<span class="row-copy">受保护照片</span><span class="protected-count">${protectedItems().length}</span><span class="arrow">›</span></button>
        <button class="row compact" id="scope-tagging" data-action="start-tagging" ${issue||!filtered(draft).length?'disabled':''}>${icon('label')}<span class="row-copy">批量标记来源</span><span class="arrow">›</span></button>
      </div>
      <button class="text-button small" id="about-prototype" data-action="about">原型说明</button>
    </div>
    <div class="footer scope-footer">
      <div role="status"><strong>${resume?`还有 ${count} 张没看`:`${count} 张照片`}</strong><span>左滑待删，右滑保留</span></div>
      <button id="start-session" class="primary" data-action="start" ${count?'':'disabled'}>${resume?'继续滑动':'开始清理'} ${icon('right')}</button>
      ${issue||!count?`<p class="scope-error" role="alert">${issue||'没有可滑动的照片，请调整筛选条件。'}</p>`:''}
    </div>`;
  }
  function home(){
    const revisit=page==='revisit';
    const s=revisit?null:session(),ids=revisit?[revisitID]:remainingIDs();
    const p=byID(ids[0]),count=revisit?0:reviewItems().length;
    const date=p&&new Date(p.date);
    const title=date&&!Number.isNaN(+date)
      ? `<time datetime="${p.date}">${dateFormat.format(date)}<small>${weekdayFormat.format(date)} · ${timeFormat.format(date)}</small></time>`
      : p?'日期未知':'图甄';
    const header=revisit?navigation('稍后再看','queue'):`<header class="swipe-header">
      <button id="undo-decision" data-action="undo" aria-label="撤销上一步" title="撤销上一步" ${s?.history.length?'':'disabled'}>${icon('undo')}</button>
      <h1 aria-live="polite" aria-atomic="true">${title}</h1>
      <button id="home-tools" data-action="nav" data-page="scope">${icon('advanced')}高级功能</button>
    </header>`;
    const scope=s&&!s.implicit?`<div class="pool-progress">
      <button id="task-scope" data-action="task-scope">
        ${icon('advanced')}<span>${categoryName(s.scope.category)} · ${esc(scopeDescription(s.scope))}</span>
      </button>
      <span>已看 ${s.ids.length-ids.length} / ${s.ids.length}</span>
      <progress max="${Math.max(1,s.ids.length)}" value="${s.ids.length-ids.length}" aria-label="本轮进度"></progress>
    </div>`:'';
    const start=`<section class="swipe-shell" aria-label="Pixort · 留下喜欢的。">${header}${scope}`;
    if(!p)return start+`<div class="empty" id="pool-complete">
      ${icon('done')}<h2>${s?'本轮已看完':'当前范围没有照片'}</h2>
      ${count?`<button class="primary" id="finished-review" data-action="finish">复核 ${count} 张待删照片</button>`:''}
      <button class="${count?'secondary':'primary'}" id="change-pool" data-action="nav" data-page="scope">重新选择范围</button>
      ${queueItems().length?'<button id="review-later" data-action="nav" data-page="queue">待复核清单</button>':''}
    </div></section>`;
    const next=byID(ids[1]),total=s?.ids.length??ids.length;
    const members=groupForCard(p);
    const reviewLabel=count?`完成，复核 ${count} 张待删照片`:'完成本次整理';
    return start+`
      <div class="photo-stage" id="swipe-stage">
        <button id="swipe-detail" data-action="detail" data-id="${p.id}" aria-label="${p.name} · 照片预览，可向左滑待删，向右滑保留">
          ${next?image(next,`aria-hidden="true" fetchpriority="low" decoding="async" class="upcoming ${next.image===screenshot?'screenshot':''}"`):''}
          ${image(p,`fetchpriority="high" decoding="sync" class="current ${p.image===screenshot?'screenshot':''}"`)}
        </button>
        <button id="swipe-protect" data-action="protect" data-id="${p.id}" aria-label="收藏并保护，以后不再参与清理" title="收藏并保护，以后不再参与清理">${icon('heart')}</button>
        <div id="swipe-hint" class="swipe-hint" aria-hidden="true">
          <span class="mark-hint">${icon('trash')}待删</span><span class="keep-hint">${icon('right')}保留</span>
        </div>
        <div class="photo-info" aria-live="polite" aria-atomic="true">
          <span class="visually-hidden">${p.name}</span>
          <span class="card-meta">${typeLabel(p)}${p.lat!==null?' · '+p.place.split(' · ')[0]:''}${p.cloud?' · 仅缩略图':''}${decision(p.id)?' · '+decisionLabel(decision(p.id)):''}</span>
          ${members.length>1?`<button id="view-group" data-action="preview-group" data-id="${p.id}">查看同组 ${members.length} 张</button>`:''}
          ${revisit?'':`<button id="swipe-later" data-action="decide" data-value="later" data-id="${p.id}" aria-label="稍后再看" title="稍后再看">${icon('clock')}</button>`}
          ${!scope&&!revisit?`<span>${total-ids.length+1} / ${total}</span>`:''}
        </div>
      </div>
      <div class="swipe-actions">
        <div class="main-actions">
          <button id="swipe-delete" data-action="decide" data-value="delete" data-id="${p.id}" aria-label="左滑待删" title="左滑待删">${icon('trash')}</button>
          ${revisit?'<button id="revisit-back" data-action="nav" data-page="queue">返回</button>':
            `<button id="swipe-done" data-action="finish" aria-label="${reviewLabel}" title="${reviewLabel}">${icon('done')}${count?`<span aria-hidden="true">${count}</span>`:''}</button>`}
          <button id="swipe-keep" data-action="decide" data-value="keep" data-id="${p.id}" aria-label="右滑保留" title="右滑保留">${icon('right')}</button>
        </div>
      </div>
    </section>`;
  }
  // Comparisons show context inside this pool. Decisions stay on the current card.
  function groupForCard(photo){
    if(page!=='home'||!photo?.group||remainingIDs()[0]!==photo.id)return [];
    const photos=session()?taskPhotos():landingIDs().map(byID);
    return [photo,...photos.filter(item=>item.id!==photo.id&&item.group===photo.group)];
  }
  function previewGroup(id){
    const members=groupForCard(byID(id));
    if(members.length<2)return;
    openDialog(`<div class="dialog-head"><h2>组内比较</h2><button id="group-back" data-action="dialog-close">返回</button></div>
      <div class="group-preview">${members.map(photo=>`<figure>
        ${image(photo)}
        <figcaption><strong>${photo.id===id?'当前照片':photo.name}</strong> · ${typeLabel(photo)}<br>${dateLabel(photo)}</figcaption>
      </figure>`).join('')}</div>`,{type:'group-preview'});
  }
  function review(){
    const ps=reviewItems();
    if(!ps.length)return roundComplete();
    return navigation('复核待删清单')+`<div class="review-intro"><div class="eyebrow">演示操作</div><h1>${ps.length} 张待删除</h1><p>再看一眼。选择移出清单后，会保留该照片。<br>本次只处理你在当前范围内选中的样例。</p>${session().error?`<div class="status-error" role="alert">${esc(errorText())}</div>`:''}</div><div style="padding:0 24px 28px">${ps.map(p=>`<div class="review-row" id="review-row-${p.id}">${image(p,`data-preview="${p.id}"`)}<div class="row-copy"><strong>${p.name}</strong><div class="row-detail">${typeLabel(p)}${p.cloud?' · 仅缩略图':''}<br>${p.date.slice(0,10)}</div></div><button id="remove-${p.id}" data-action="remove-review" data-id="${p.id}">移出</button></div>`).join('')}</div><div class="footer"><button id="delete-demo" class="primary danger" data-action="delete-demo">模拟删除 ${ps.length} 张</button><div class="actions" style="margin-top:6px"><button id="simulate-failure" data-action="simulate-failure" class="small">模拟失败并保留选择</button><button id="resume-later" data-action="resume-later" class="small">下次继续</button></div><p class="footer-note">仅影响演示图库，不会删除真实照片。</p></div>`;
  }
  function roundComplete(){
    return `<section class="empty round-end" role="status">${icon('done')}
      <h2>本次整理完成</h2><p>没有需要删除的照片。没看完的照片留到下次。</p>
      <button class="primary" id="resume-sorting" data-action="nav" data-page="home">继续整理</button>
      <button data-action="nav" data-page="scope">高级功能</button>
    </section>`;
  }
  // Demo shots have no original file or pixel dimensions. These are the same
  // media-type fallback estimates as the native PhotoStorageEstimator.
  function estimatedBytes(p){
    if(p.kind==='screenrecord')return 12000000;
    if(p.kind==='video')return 18000000;
    if(p.kind==='screenshot')return 650000;
    return 2200000+(p.live?2400000:0);
  }
  function result(){
    const receipt=state.lastResult;
    if(!receipt)return roundComplete();
    const bytes=receipt.estimatedBytes;
    const scale=bytes>=1000000?1000000:1000;
    const size=bytes?new Intl.NumberFormat(locale,{maximumFractionDigits:1}).format(bytes/scale):'—';
    const more=receipt.fromQueue&&queueItems().length;
    return `<section class="deletion-result" aria-labelledby="result-title">
      <div class="receipt" role="status">
        ${icon('done')}
        <h1 id="result-title" tabindex="-1">本次整理完成</h1>
        <dl class="receipt-stats">
          <div><dt>本次移除</dt><dd id="result-count">${receipt.count} <small>项</small></dd></div>
          <div><dt>预计释放空间</dt><dd id="result-size">${size} <small>${bytes?(scale===1000000?'MB':'KB'):''}</small></dd></div>
        </dl>
        <p class="footnote">演示数据仅供参考，未改动真实相册或设备空间。</p>
      </div>
      <div class="stack">
        ${more?'<button class="primary" id="result-queue" data-action="nav" data-page="queue">继续复核</button>':''}
        <button class="${more?'secondary':'primary'}" id="result-home" data-action="nav" data-page="home">返回首页</button>
        <button id="result-reset" data-action="reset">重置全部演示数据</button>
      </div>
    </section>`;
  }
  let activeDissolve=null;
  function render(){if(activeDissolve)return;const focusID=document.activeElement?.id;app.innerHTML=polishCopy((saveError?'<div class="save-warning" role="alert">当前浏览器无法保存进度，请勿关闭页面。</div>':'')+({home,revisit:home,info:infoPage,scope:scopePage,finish:review,result,queue:queuePage,protected:protectedPage,tagging:taggingPage}[page]||home)());bindImages(app);if(focusID){const el=document.getElementById(focusID);if(el&&el.tagName!=='INPUT')el.focus({preventScroll:true})}if(page==='home'||page==='revisit')bindSwipe()}
  function polishCopy(html){return locale==='en-US'?html.replace(/\b(\d+)(\s+)((?:demo |similar |duplicate |selected |later |protected )?)(photos|items|groups|group)\b/g,(_,n,space,adjective,noun)=>n+space+adjective+(Number(n)===1?noun.replace(/s$/,''):noun.replace(/s$/,'')+'s')):html;}
  function errorText(){return '模拟处理失败。所有待删选择已保留；下次打开仍可继续复核，不会自动重试。';}
  function bindImages(root){root.querySelectorAll('img').forEach(img=>img.addEventListener('error',()=>{img.src=placeholder;img.classList.add('image-fallback')},{once:true}))}
  function openDialog(html,stateInfo=null){modalState=stateInfo;dialog.innerHTML=polishCopy(html);bindImages(dialog);if(!dialog.open)dialog.showModal()}
  function closeDialog(){dialog.close();modalState=null}
  function showStartupRecovery(){
    const items=queueItems();
    if(!isOnline()||!items.length||items.every(p=>promptedIDs.has(p.id))||dialog.open)return;
    items.forEach(p=>promptedIDs.add(p.id));
    openDialog(`<div class="dialog-inner"><h2>还有 ${items.length} 张待复核照片</h2><p>上次未看清或未完成的选择已保存。先复核，再决定是否删除；不会自动处理。</p><div class="mini-strip" aria-label="上次待复核照片预览">${items.slice(0,4).map(p=>image(p,'style="width:64px;height:64px;object-fit:cover"')).join('')}</div><div class="actions"><button id="startup-later" data-action="dialog-close">稍后</button><button id="startup-review" data-action="startup-review">查看并处理</button></div></div>`,{type:'startup-recovery'});
  }
  function confirmDialog(title,message,label,callback,destructive=true){openDialog(`<div class="dialog-inner"><h2>${esc(title)}</h2><p>${esc(message)}</p><div class="actions"><button id="confirm-cancel" data-action="dialog-close">取消</button><button id="confirm-accept" class="${destructive?'danger':''}" data-action="confirm">${esc(label)}</button></div></div>`,{type:'confirm',callback})}
  function detail(id){const p=byID(id);if(!p||isProtected(id)||id!==(page==='revisit'?revisitID:remainingIDs()[0]))return;openDialog(`<div class="dialog-head"><h2>${p.name}</h2><button id="detail-done" data-action="dialog-close">完成</button></div>${image(p,'class="detail-image"')}<div class="detail-content"><h3>${decisionLabel(decision(id))}</h3><p>${dateLabel(p)} · ${p.place}<br>${typeLabel(p)}${p.cloud?' · 本机只有缩略图（演示）':''}${p.favorite?' · 已收藏':''}</p><p class="footnote">${esc(cameraTitle(p.camera))} · 演示设备信息<br>${sourceTags(id).length?'你标记的：'+sourceTags(id).map(sourceTitle).join(' / '):'未标记来源'}</p><button data-action="source-editor" data-id="${id}">标记来源</button>${p.live?'<p>实况示例；网页展示静态封面。原生 App 可按需加载并播放真实 Live Photo。</p>':''}${p.kind==='video'||p.kind==='screenrecord'?'<p>此处仅演示视频分类与选择，不播放真实视频。</p>':''}</div>`,{type:'detail',id})}
  function doDelete(){
    const target=session(),ids=reviewItems().map(p=>p.id);
    if(!ids.length)return;
    confirmDialog(`模拟删除 ${ids.length} 张？`,'仅从演示图库移除这些样例。任务范围外的照片和真实系统相册都不会改变。','确认模拟删除',()=>{
      const s=session();
      if(s!==target)return;
      const allowed=new Set(reviewItems().map(p=>p.id));
      removeDemoPhotos(ids.filter(id=>allowed.has(id)));
    });
  }
  // Both entry points have already rechecked their own confirmed selection.
  // The animation has no authority to select, delete or retry a photo.
  function removeDemoPhotos(ids,fromQueue=false){
    const removed=[...new Set(ids)].filter(id=>!state.deleted.includes(id)&&!isProtected(id)).map(byID).filter(Boolean);
    if(!removed.length||activeDissolve)return;
    const before=JSON.parse(JSON.stringify(state)),s=session();
    for(const p of removed){
      state.deleted.push(p.id);
      delete state.queue[p.id];
      if(s)delete s.decisions[p.id];
    }
    if(s&&s.ids.some(id=>ids.includes(id))){
      s.ids=s.ids.filter(id=>!state.deleted.includes(id));
      s.history=[];
      s.error=null;
      s.cursor=s.ids.findIndex(id=>!s.decisions[id]);
    }
    state.lastResult={count:removed.length,estimatedBytes:removed.reduce((sum,p)=>sum+estimatedBytes(p),0),
      date:new Date().toISOString(),fromQueue};
    if(!save()){
      state=before;
      render();
      toast('未能保存，待删选择已保留。');
      return;
    }
    reviewSelection.clear();
    showDissolve(removed);
  }
  const reviewSelection=new Set(),promptedIDs=new Set();
  const isOnline=()=>navigator.onLine&&!state.offlineDemo;
  const reasonLabel=r=>({marked:'等待你确认',offline:'离线时保存的选择',preview:'看清后再决定',failed:'上次处理未完成'}[r]||'待复核');
  const queueItems=()=>Object.keys(state.queue||{}).filter(id=>!state.deleted.includes(id)&&!isProtected(id)).map(byID).filter(Boolean);
  function syncReviewQueue(){
    state.queue=state.queue||{};
    enforceProtection();
    const s=session();if(!s)return;
    if(s.inherited?.length)s.inherited=s.inherited.filter(id=>s.decisions[id]==='delete');
    for(const id of s.ids){
      const intent=s.decisions[id];
      if(intent==='delete'||intent==='later'){
        if(state.queue[id]?.intent!==intent)state.queue[id]={intent,reason:intent==='later'?'preview':isOnline()?'marked':'offline',createdAt:Date.now()};
      }else delete state.queue[id];
    }
  }
  function queuePage(){
    const items=queueItems(),count=items.filter(p=>reviewSelection.has(p.id)&&state.queue[p.id].intent==='delete').length;
    return navigation('待复核清单','scope')+`<div class="review-intro">
      <div class="eyebrow">跨任务保存 · 演示图库</div>
      <h1>${items.length} 项待复核</h1>
      <p>重新看一眼，勾选本次要处理的照片。<br>${isOnline()?'网络已恢复，但不会自动删除。':'离线也可保存选择；未完成的项目继续保留。'}</p>
    </div><div style="padding:0 24px">${items.map(p=>{
      const record=state.queue[p.id],later=record.intent==='later';
      return `<div class="review-row">${image(p,`data-preview="${p.id}"`)}
        <div class="row-copy"><strong>${p.name}</strong><div class="row-detail">${reasonLabel(record.reason)}<br>${typeLabel(p)}</div>
        ${later?`<button id="queue-revisit-${p.id}" data-action="queue-revisit" data-id="${p.id}">重新滑动</button>`:
          `<button id="queue-select-${p.id}" data-action="queue-select" data-id="${p.id}" aria-pressed="${reviewSelection.has(p.id)}">${reviewSelection.has(p.id)?'✓ 已选删除':'○ 选中删除'}</button>`}
        </div>
        ${later?'':`<button id="queue-keep-${p.id}" data-action="queue-keep" data-id="${p.id}">移出清单</button>`}
        <button class="protect-action" id="queue-protect-${p.id}" data-action="protect" data-id="${p.id}">${icon('lock')} 保护照片</button>
      </div>`;
    }).join('')||'<p>没有待复核照片。</p>'}</div>
    <div class="footer"><button id="queue-delete" data-action="queue-delete" class="primary danger" ${count?'':'disabled'}>模拟删除已选 ${count} 张</button>
      <button id="queue-fail" data-action="queue-fail" ${count?'':'disabled'}>模拟失败并保留选择</button>
      <p class="footer-note">只处理明确勾选项，不操作真实相册。</p>
    </div>`;
  }
  function retainReviewChoice(s,id,value){
    s.decisions[id]=value;
    if(value==='delete')s.inherited=[...new Set([...(s.inherited||[]),id])];
  }
  function queueDecision(id,value){
    if(!state.queue[id]||isProtected(id))return false;
    const before=JSON.parse(JSON.stringify(state)),s=session();
    if(value==='keep')delete state.queue[id];
    else state.queue[id]={...state.queue[id],intent:'delete',reason:'marked'};
    // Revisiting Later is separate from the active pool, even if it contains this ID.
    if(s?.ids.includes(id)){
      retainReviewChoice(s,id,value);
      for(const entry of s.history)retainReviewChoice(entry,id,value);
    }
    if(!save()){state=before;render();return false}
    render();return true;
  }
  function deleteQueue(){
    const ids=queueItems().filter(p=>reviewSelection.has(p.id)&&state.queue[p.id].intent==='delete').map(p=>p.id);
    if(!ids.length)return;
    confirmDialog(`模拟删除已选 ${ids.length} 张？`,'只处理本次明确勾选的样例，其他待复核项继续保留。','确认模拟删除',()=>{
      removeDemoPhotos(ids.filter(id=>reviewSelection.has(id)&&state.queue[id]?.intent==='delete'),true);
    });
  }

  // Use only already-displayed, local thumbnails from this confirmation.
  // A missing image, unavailable canvas or interrupted gesture cannot delay the receipt.
  function showDissolve(photos){
    const motion=window.matchMedia?.('(prefers-reduced-motion: reduce)');
    const reveal=()=>{
      goto('result');
      document.getElementById('result-title')?.focus({preventScroll:true});
    };
    if(!motion||motion.matches||document.hidden||!window.requestAnimationFrame){reveal();return}
    const images=photos.map(p=>document.querySelector(`img[data-preview="${p.id}"]`))
      .filter(img=>img?.complete&&img.naturalWidth&&!img.classList.contains('image-fallback'));
    if(!images.length){reveal();return}
    let frame,watchdog;
    function finish(){
      if(activeDissolve!==finish)return;
      activeDissolve=null;
      cancelAnimationFrame(frame);
      clearTimeout(watchdog);
      document.removeEventListener('visibilitychange',finish);
      document.removeEventListener('keydown',escape);
      motion.removeEventListener?.('change',finish);
      reveal();
    }
    function escape(event){if(event.key==='Escape')finish()}
    activeDissolve=finish;
    try{
      page='dissolve';
      document.getElementById('toast').hidden=true;
      app.innerHTML=`<section class="dissolve">
        <button class="secondary" id="skip-dissolve" data-action="skip-dissolve">跳过动画</button>
        <canvas width="576" height="672" aria-hidden="true"></canvas>
        <div class="visually-hidden" role="status">正在完成整理</div>
      </section>`;
      window.scrollTo({top:0,behavior:'instant'});
      document.getElementById('skip-dissolve').focus({preventScroll:true});
      document.addEventListener('visibilitychange',finish);
      document.addEventListener('keydown',escape);
      motion.addEventListener?.('change',finish);
      const draw=dustRenderer(app.querySelector('canvas'),images);
      const start=performance.now();
      function tick(now){
        if(activeDissolve!==finish)return;
        const elapsed=now-start;
        if(elapsed>=1480){finish();return}
        try{draw(elapsed)}catch{finish();return}
        frame=requestAnimationFrame(tick);
      }
      watchdog=setTimeout(finish,1750);
      tick(start);
    }catch{finish()}
  }

  // Build a small, deliberately soft contact sheet once. The decoded pixels
  // are sampled once, then only the alpha of departing grains changes.
  function dustRenderer(canvas,images){
    const ctx=canvas.getContext('2d');
    const mosaic=document.createElement('canvas'),texture=document.createElement('canvas');
    const w=texture.width=128,h=texture.height=images.length===1?88:106;
    mosaic.width=48;
    mosaic.height=Math.round(h/w*48);
    const tiles=mosaic.getContext('2d'),layer=texture.getContext('2d');
    const rows=Math.round(Math.sqrt(images.length));
    let i=0;
    for(let row=0;row<rows;row++){
      const columns=Math.ceil((images.length-i)/(rows-row));
      const tileW=mosaic.width/columns,tileH=mosaic.height/rows;
      for(let col=0;col<columns;col++){
        const img=images[i++],scale=Math.max(tileW/img.naturalWidth,tileH/img.naturalHeight);
        tiles.drawImage(img,(img.naturalWidth-tileW/scale)/2,(img.naturalHeight-tileH/scale)/2,
          tileW/scale,tileH/scale,col*tileW,row*tileH,tileW,tileH);
      }
    }
    layer.beginPath();
    layer.roundRect(0,0,w,h,13);
    layer.clip();
    layer.filter='blur(1.6px)';
    layer.drawImage(mosaic,-2,-2,w+4,h+4);
    const pixels=layer.getImageData(0,0,w,h),rgba=pixels.data;
    const scale=2.8,left=(canvas.width-w*scale)/2,top=(canvas.height-h*scale)/2+18;
    const batches=new Map();
    for(let y=0;y<h;y++)for(let x=0;x<w;x++){
      const offset=(y*w+x)*4;
      if(rgba[offset+3]<12)continue;
      const u=x/w,v=y/h,flow=Math.sin(11*v+5*u);
      // A wind front erodes the upper-right corner first. Nearby grains
      // share a current but drift different distances, like fine sand.
      const edge=.62*(1-u)+.38*v+.05*flow+.024*Math.sin(33*v-17*u)+.105*(Math.random()-.5);
      const brightness=.73+.39*Math.random();
      const channel=n=>Math.min(255,Math.round(rgba[offset+n]*brightness/16)*16);
      const key=`rgb(${channel(0)},${channel(1)},${channel(2)})`;
      if(!batches.has(key))batches.set(key,[]);
      batches.get(key).push({
        offset,x:left+x*scale,y:top+y*scale,release:115+Math.max(0,Math.min(1,edge))*825,
        life:415+Math.random()*135,size:1.45+1.95*Math.random(),
        dx:90+Math.random()*200+flow*38,dy:68+Math.random()*172-flow*34,
        curl:27*Math.cos(14*v-7*u)+26*(Math.random()-.5)
      });
    }
    return elapsed=>{
      ctx.clearRect(0,0,canvas.width,canvas.height);
      for(const [color,grains] of batches){
        ctx.fillStyle=color;
        for(const grain of grains){
          const t=(elapsed-grain.release)/grain.life;
          if(t<=0)continue;
          rgba[grain.offset+3]=0;
          if(t>=1)continue;
          const drift=t*(.57+.43*t),bend=Math.sin(Math.PI*t)*grain.curl;
          const size=grain.size*(1-.55*t);
          ctx.globalAlpha=1-t*t;
          ctx.fillRect(grain.x+drift*grain.dx+bend,grain.y-drift*grain.dy+bend,size,size);
        }
      }
      ctx.globalAlpha=1;
      layer.putImageData(pixels,0,0);
      ctx.drawImage(texture,left,top,w*scale,h*scale);
    };
  }

  function icon(kind){const paths={
    info:'<rect x="2" y="3" width="18" height="16" rx="3"/><circle cx="7" cy="8" r="1.5"/><path d="m3 16 5-4 3 2 4-5 4 4"/><circle cx="17" cy="17" r="5.5" fill="var(--bg)"/><path d="M17 16.5V20m0-6v.2"/>',
    place:'<path d="M12 22s7-7 7-13a7 7 0 1 0-14 0c0 6 7 13 7 13Z"/><circle cx="12" cy="9" r="2.5"/>',
    cameras:'<path d="M4 6h3l2-3h6l2 3h3a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z"/><circle cx="12" cy="13" r="4"/><path d="M18.5 9.5h.2"/>',
    orientation:'<rect x="2" y="3" width="11" height="15" rx="2"/><path d="M16 10h4a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H7m10-18 4 4m-4 0h4V3"/>',
    pixels:'<rect x="3" y="3" width="18" height="18" rx="3"/><path d="M9 3v18m6-18v18M3 9h18M3 15h18"/><path d="M9 9h6v6H9Z" fill="currentColor"/>',
    format:'<path d="M6 2h8l6 6v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2Zm8 0v6h6M8 17l3-3 2 2 1.5-1.5 2.5 2.5M8 10h.3"/>',
    lens:'<circle cx="12" cy="12" r="10"/><path d="m12 2-6 10m15-5H9m12 10L15 7m-3 15 6-10M3 17h12M3 7l6 10"/>',
    focal:'<circle cx="12" cy="12" r="4"/><path d="M3 8V5a2 2 0 0 1 2-2h3m8 0h3a2 2 0 0 1 2 2v3m0 8v3a2 2 0 0 1-2 2h-3m-8 0H5a2 2 0 0 1-2-2v-3"/>',
    iso:'<circle cx="12" cy="12" r="5"/><path d="M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5"/><path d="M12 7a5 5 0 0 0 0 10Z" fill="currentColor"/>',
    reset:'<path d="M3 4v6h6M3.5 10a9 9 0 1 1 .5 6"/>',
    swipe:'<rect x="6" y="3" width="12" height="18" rx="3"/><path d="m3 9-2 3 2 3m18-6 2 3-2 3"/>',
    clock:'<circle cx="12" cy="12" r="9"/><path d="M12 6v6l4 2"/>',
    label:'<path d="M4 4h9l8 8-9 9-8-8Z"/><circle cx="9" cy="9" r="1.2"/>',
    calendar:'<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M7 3v4m10-4v4M3 10h18"/>',
    back:'<path d="M15 5l-7 7 7 7"/>',
    undo:'<path d="m9 4-6 6 6 6M3 10h11a6 6 0 0 1 0 12h-2" transform="translate(0 -1)"/>',
    advanced:'<path d="M3 6h3m5 0h10M3 12h10m5 0h3M3 18h3m5 0h10"/><circle cx="8.5" cy="6" r="2.2"/><circle cx="15.5" cy="12" r="2.2"/><circle cx="8.5" cy="18" r="2.2"/>',
    heart:'<path d="M12 21S2 15 2 8.8C2 3.2 8.1.8 12 6c3.9-5.2 10-2.8 10 2.8C22 15 12 21 12 21Z"/>',
    trash:'<path d="M3.5 6.5h17M9 6.5V5a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2v1.5M6 6.5l.9 13.2A1.5 1.5 0 0 0 8.4 21h7.2a1.5 1.5 0 0 0 1.5-1.3L18 6.5M10 10.5v6.3m4-6.3v6.3"/>',
    done:'<circle cx="12" cy="12" r="9.25"/><path d="m8 12 2.6 2.8L16.5 9"/>',
    right:'<path d="M3 12h18m-8-8 8 8-8 8"/>',
    x:'<path d="m6 6 12 12M18 6 6 18"/>',check:'<path d="m4 12 5 5L20 6"/>',lock:'<rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/>',unlock:'<rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 7-2"/>'};return `<svg class="action-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths[kind]}</svg>`}
  function protectedItems(){return Object.entries(state.protected||{}).map(([id,record])=>({id,photo:byID(id),protectedAt:record.protectedAt})).sort((a,b)=>b.protectedAt.localeCompare(a.protectedAt));}
  function enforceProtection(){
    if(!state.protected)return;
    for(const id of Object.keys(state.protected))if(state.queue)delete state.queue[id];
    const s=session();if(!s)return;
    const oldIDs=[...s.ids],current=oldIDs[s.cursor];
    const next=oldIDs.slice(Math.max(0,s.cursor)).find(id=>!isProtected(id)&&!s.decisions[id]);
    s.ids=s.ids.filter(id=>!isProtected(id));
    for(const id of Object.keys(state.protected))delete s.decisions[id];
    s.cursor=s.ids.includes(current)?s.ids.indexOf(current):next?s.ids.indexOf(next):s.ids.findIndex(id=>!s.decisions[id]);
    let nextDecisions=s.decisions;
    s.history=s.history.filter(h=>h&&h.decisions);
    for(let i=s.history.length-1;i>=0;i--){
      const h=s.history[i],previousID=oldIDs[h.cursor];
      for(const id of Object.keys(state.protected))delete h.decisions[id];
      h.cursor=s.ids.indexOf(previousID);
      const keys=new Set([...Object.keys(h.decisions),...Object.keys(nextDecisions)]);
      if([...keys].every(id=>h.decisions[id]===nextDecisions[id]))s.history.splice(i,1);else nextDecisions=h.decisions;
    }
  }
  function protectPhoto(id){
    if(!byID(id)||isProtected(id)||state.deleted.includes(id))return false;
    const before=JSON.parse(JSON.stringify(state));
    state.protected[id]={protectedAt:new Date().toISOString()};
    enforceProtection();
    if(!save()){state=before;render();toast('本次未能保存保护，请重试。');return false;}
    reviewSelection.delete(id);render();toast('已收藏并保护，以后不再参与清理');return true;
  }
  function requestUnprotect(id){
    if(page!=='protected'||!isProtected(id))return;
    confirmDialog('解除这张照片的保护？','解除后，这张照片会在下次新建整理任务时重新出现。不会恢复以前的待删选择。','解除保护',()=>{
      if(page!=='protected'||!isProtected(id))return;
      const before=JSON.parse(JSON.stringify(state));delete state.protected[id];
      if(!save()){state=before;render();toast('本次未能解除保护，请重试。');return;}
      render();toast('已解除保护，下次新建整理时可见');
    });
  }
  function protectedPage(){return navigation('受保护照片','scope')+`<div class="content"><h1>受保护照片</h1><p class="intro">保护照片不会再出现在清理中，只有在这里才能解除保护。</p><p class="footnote protection-note">保护仅在本 App 内生效，不是备份，也不会锁定系统相册。</p><p class="section-label">已保护 ${protectedItems().length} 张照片</p>${protectedItems().length?protectedItems().map(record=>`<div class="protected-row"><button class="protected-preview" id="protected-preview-${record.id}" data-action="protected-preview" data-id="${record.id}" aria-label="查看受保护照片">${record.photo?image(record.photo):icon('lock')}</button><div class="row-copy"><h3>${record.photo?record.photo.name:'当前无法访问，保护记录仍保留'}</h3><p class="footnote">保护时间：${new Intl.DateTimeFormat(locale,{dateStyle:'medium'}).format(new Date(record.protectedAt))}</p><button id="unprotect-${record.id}" data-action="unprotect" data-id="${record.id}">${icon('unlock')} 解除保护</button></div></div>`).join(''):'<div class="empty"><h2>还没有受保护照片</h2><p>整理时点击“保护照片”，就能将喜欢的照片放在这里。</p></div>'}</div>`}
  function protectedPreview(id){if(page!=='protected'||!isProtected(id)||!byID(id))return;const p=byID(id);openDialog(`<div class="dialog-head"><h2>受保护照片</h2><button data-action="dialog-close">完成</button></div>${image(p,'class="detail-image"')}<div class="detail-content"><h3>${p.name}</h3><p>${dateLabel(p)} · ${typeLabel(p)}</p><p>${icon('lock')} 已保护</p><button data-action="source-editor" data-id="${id}" data-protected="true">标记来源</button></div>`,{type:'protected-preview',id});}

  function settings(){openDialog(`<div class="dialog-head"><h2>设置</h2><button data-action="dialog-close">完成</button></div><div class="dialog-inner"><p class="section-label">外观</p><div class="appearance-options" role="group" aria-label="外观">${[['system','跟随系统'],['light','浅色'],['dark','深色']].map(([value,title])=>`<button id="appearance-${value}" data-action="appearance" data-appearance="${value}" aria-pressed="${window.KachaAppearance.choice===value}">${title}<span aria-hidden="true">${window.KachaAppearance.choice===value?'✓':''}</span></button>`).join('')}</div><p class="footnote">跟随系统会随设备的浅色或深色外观自动切换。</p><div class="divider"></div><p class="section-label">语言 / Language</p><div class="language-options"><button data-action="language" data-language="system" aria-pressed="${languageChoice==='system'}">跟随系统 / System</button><button data-action="language" data-language="zh" aria-pressed="${languageChoice==='zh'}">简体中文</button><button data-action="language" data-language="en" aria-pressed="${languageChoice==='en'}">English</button></div><div class="divider"></div><button id="toggle-offline" data-action="toggle-offline">${state.offlineDemo?'模拟联网':'模拟离线'}</button><p class="footnote">当前仅模拟断网；真实 iCloud 需真机验证。</p><button id="reset-demo" class="danger" data-action="reset">重置演示数据与选择</button></div>`,{type:'settings'});}
  function changeLanguage(value){
    try {
      localStorage.setItem('kacha.language',value);
      sessionStorage.setItem('kacha.navigation',JSON.stringify({page,draft,revisitID,showTime,showLocation,scopeBeforeInfo,infoField,tagIDs,tagSelection:[...tagSelection]}));
      location.reload();
    } catch(e){toast('当前浏览器无法保存进度，请勿关闭页面。');}
  }
  function about(){openDialog(`<div class="dialog-head"><h2>关于这个原型</h2><button id="about-done" data-action="dialog-close">完成</button></div><div class="dialog-inner"><h3>可以完整体验整理流程</h3><p>筛选照片后，左滑加入待删，右滑保留。删除前还有一次复核。整理进度保存在当前浏览器。</p><h3>当前是演示图库</h3><p>照片内容为预置样例；日期、地点、媒体类型与分组为模拟数据。网页没有读取 PhotoKit，也未运行真实重复识别或播放实况。原生 App 的能力与验证情况请看项目文档。</p><div class="about-links"><a href="../docs/PRD.md" target="_blank" rel="noopener">查看产品需求文档 ↗</a><a href="../docs/ASSET_CREDITS.md" target="_blank" rel="noopener">样例图片来源 ↗</a></div><button id="reset-demo" class="danger text-button" data-action="reset">重置演示数据与选择</button></div>`)}
  function bindSwipe(){
    const target=document.getElementById('swipe-detail');
    if(!target)return;
    const photo=target.querySelector('.current'),heart=document.getElementById('swipe-protect');
    const remove=document.querySelector('.mark-hint'),keep=document.querySelector('.keep-hint');
    const reduceMotion=window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    let touch=null,dragged=false;
    function reset(){
      touch=null;
      photo.style.transition='';
      photo.style.transform='';
      heart.style.opacity='';
      heart.disabled=false;
      keep.style.opacity=remove.style.opacity=0;
    }
    target.addEventListener('pointerdown',event=>{
      if(!event.isPrimary||event.button!==0||touch)return;
      const x=new DOMMatrixReadOnly(getComputedStyle(photo).transform).m41;
      touch={id:event.pointerId,x:event.clientX,y:event.clientY,time:event.timeStamp,offset:x,width:target.clientWidth};
      dragged=false;
      target.setPointerCapture(event.pointerId);
    });
    target.addEventListener('pointermove',event=>{
      if(touch?.id!==event.pointerId)return;
      const dx=event.clientX-touch.x,dy=event.clientY-touch.y;
      if(!dragged&&(Math.abs(dx)<6||Math.abs(dx)<Math.abs(dy)*1.3))return;
      if(!dragged)heart.disabled=true;
      dragged=true;
      heart.style.opacity=Math.max(0,1-Math.abs(dx)/55);
      photo.style.transition='none';
      photo.style.transform=`translateX(${dx+touch.offset}px)`;
      keep.style.opacity=Math.min(1,Math.max(0,dx/70));
      remove.style.opacity=Math.min(1,Math.max(0,-dx/70));
    });
    target.addEventListener('pointerup',event=>{
      if(touch?.id!==event.pointerId)return;
      const dx=event.clientX-touch.x,dy=event.clientY-touch.y;
      const distance=Math.abs(dx),speed=distance/Math.max(1,event.timeStamp-touch.time);
      const threshold=Math.min(90,touch.width*.24);
      const accept=distance>Math.abs(dy)*1.3&&(distance>threshold||(distance>32&&speed>.6));
      if(!accept){dragged=dragged||Math.hypot(dx,dy)>8;reset();return}
      dragged=true;
      touch=null;
      choose(target.dataset.id,dx>0?'keep':'delete');
      const next=document.getElementById('swipe-detail');
      // Keep confirmation and cancellation paths reversible. Persist before animating.
      if(target===next){reset();return}
      if(!next||reduceMotion)return;
      photo.setAttribute('aria-hidden','true');
      next.append(photo);
      requestAnimationFrame(()=>requestAnimationFrame(()=>{
        if(!photo.isConnected)return;
        const duration=Math.max(70,Math.min(160,(next.clientWidth-distance)/Math.max(speed,1)));
        photo.style.transition=`transform ${duration}ms ease-out, opacity ${duration}ms ease-out`;
        photo.style.transform=`translateX(${Math.sign(dx)*105}%)`;
        photo.style.opacity=0;
        setTimeout(()=>photo.remove(),duration+40);
      }));
    });
    const cancel=event=>{if(touch?.id===event.pointerId)reset()};
    target.addEventListener('pointercancel',cancel);
    target.addEventListener('lostpointercapture',cancel);
    target.addEventListener('click',event=>{if(dragged&&event.detail){event.stopPropagation();dragged=false}});
  }
  document.addEventListener('click',event=>{const b=event.target.closest('[data-action]');if(!b||b.disabled)return;const {action,id,value}=b.dataset;
    if(activeDissolve){if(action==='skip-dissolve')activeDissolve();return}
    switch(action){
    case 'source-filters':sourceFilters();break;
    case 'filter-option':{const field=b.dataset.field;if(!['cameras','albums','tags'].includes(field))break;const values=new Set(filterDraft[field]||[]);
      if(field==='albums'){
        if(value==='unfiled'&&!values.has(value))values.clear();
        if(value!=='unfiled')values.delete('unfiled');
      }
      if(values.has(value))values.delete(value);else values.add(value);filterDraft[field]=[...values];sourceFilters(false);break;}
    case 'filter-any':filterDraft[b.dataset.field]=[];sourceFilters(false);break;
    case 'filters-clear':filterDraft={...filterDraft,cameras:[],albums:[],tags:[],favorite:'any'};sourceFilters(false);break;
    case 'filters-apply':draft=JSON.parse(JSON.stringify(filterDraft));closeDialog();render();break;
    case 'scope-clear':draft=defaultScope();render();break;
    case 'start-tagging':tagIDs=filtered(draft).map(p=>p.id);tagSelection.clear();goto('tagging');break;
    case 'tagging-all':tagSelection=new Set(taggingAllowed());render();break;
    case 'tagging-none':tagSelection.clear();render();break;
    case 'tagging-toggle':if(tagSelection.has(id))tagSelection.delete(id);else if(taggingAllowed().includes(id))tagSelection.add(id);render();break;
    case 'tagging-menu':taggingMenu();break;
    case 'tagging-label':confirmTagging(value);break;
    case 'source-editor':sourceEditor(id,b.dataset.protected==='true');break;
    case 'source-toggle':if(setSourceTags([id],value,sourceTags(id).includes(value)))sourceEditor(id,b.dataset.protected==='true');break;
    case 'source-clear':if(setSourceTags([id],null))sourceEditor(id,b.dataset.protected==='true');break;
    case 'source-back':if(b.dataset.protected==='true')protectedPreview(id);else detail(id);break;
    case 'protect':if(protectPhoto(id)){if(dialog.open)closeDialog();if(page==='revisit')goto('queue');}break;
    case 'unprotect':requestUnprotect(id);break;
    case 'protected-preview':protectedPreview(id);break;
    case 'settings':settings();break;
    case 'language':changeLanguage(b.dataset.language);break;
    case 'appearance':if(window.KachaAppearance.set(b.dataset.appearance)){dialog.querySelectorAll('[data-action=appearance]').forEach(el=>{const selected=el.dataset.appearance===window.KachaAppearance.choice;el.setAttribute('aria-pressed',String(selected));el.querySelector('span').textContent=selected?'✓':'';});}else toast('未能保存外观设置，请重试。');break;
    case 'toggle-offline':state.offlineDemo=!state.offlineDemo;save();render();if(dialog.open)closeDialog();if(isOnline())showStartupRecovery();break;
    case 'queue-revisit':
      if(state.queue[id]?.intent==='later'){revisitID=id;goto('revisit');}
      break;
    case 'queue-select':
      if(state.queue[id]?.intent!=='delete')break;
      if(reviewSelection.has(id))reviewSelection.delete(id);else reviewSelection.add(id);
      render();break;
    case 'queue-keep':
      if(state.queue[id]?.intent==='delete'){reviewSelection.delete(id);queueDecision(id,'keep');}
      break;
    case 'queue-delete':deleteQueue();break;
    case 'queue-fail':queueItems().filter(p=>reviewSelection.has(p.id)).forEach(p=>state.queue[p.id].reason='failed');save();render();toast('处理未完成，选择已保存');break;
    case 'nav':
      if(page==='info'){draft=scopeBeforeInfo||defaultScope();scopeBeforeInfo=null;}
      if(b.dataset.page==='scope'&&['home','finish'].includes(page)){
        draft={...defaultScope(),...session()?.scope};
        showTime=false;showLocation=false;
      }
      goto(b.dataset.page);break;
    case 'open-info':openPhotoInfo();break;
    case 'info-field':infoField=b.dataset.field;render();break;
    case 'info-toggle':togglePhotoInfo(b.dataset.field,value);break;
    case 'info-clear':
      draft=infoPlace({...draft,cameras:[]},null);
      for(const {key} of INFO_FIELDS)delete draft[key];
      render();break;
    case 'info-apply':scopeBeforeInfo=null;goto('scope');break;
    case 'startup-review':closeDialog();goto('queue');break;
    case 'about':about();break;
    case 'toggle-date':showTime=!showTime;render();break;
    case 'toggle-location':showLocation=!showLocation;render();break;
    case 'date-trip':draft.start='2026-08-01';draft.end='2026-08-07';render();break;
    case 'date-clear':draft.start='';draft.end='';render();break;
    case 'preset':draft.location=true;if(b.dataset.place==='hangzhou'){draft.lat=30.25;draft.lon=120.15}else{draft.lat=31.23;draft.lon=121.47}draft.radius=10;render();break;
    case 'location-clear':draft.location=false;draft.placeQuery='';draft.placeID=null;draft.unknownPlace=false;draft.includeUnknown=false;render();break;
    case 'place-unknown':draft.location=false;draft.placeQuery='';draft.placeID=null;draft.unknownPlace=true;render();break;
    case 'place-preset':draft.location=false;draft.placeID=b.dataset.place;draft.placeQuery=DEMO_PLACES.find(p=>p.id===draft.placeID).title;draft.unknownPlace=false;render();break;
    case 'category':draft.category=b.dataset.category;render();break;
    case 'start':newTask();break;
    case 'finish':goto('finish');break;
    case 'decide':choose(id,value);break;
    case 'undo':undo();break;
    case 'task-scope':openDialog(`<div class="dialog-inner"><h2>本次整理范围</h2><p>${categoryName(session().scope.category)}<br>${esc(scopeDescription(session().scope))}<br>${session().scope.unknownPlace?'地点未识别':session().scope.placeQuery||session().scope.placeID?(session().scope.includeUnknown?'同时包含地点未识别的照片':'仅包含已识别地点的照片'):session().scope.location?(session().scope.includeUnknown?'包含无定位照片':'不包含无定位照片'):'包含有定位和无定位照片'}<br>候选照片在开始时固定，只处理此任务中的选择。</p><button id="scope-done" class="primary" data-action="dialog-close">知道了</button></div>`);break;
    case 'detail':detail(id);break;
    case 'preview-group':previewGroup(id);break;
    case 'remove-review':
      if(reviewItems().some(p=>p.id===id)&&queueDecision(id,'keep'))toast('已移出待删清单');
      break;
    case 'delete-demo':doDelete();break;
    case 'simulate-failure':reviewItems().forEach(p=>state.queue[p.id].reason='failed');session().error='demo_failure';save();render();break;
    case 'resume-later':goto('home');toast('进度已保存，下次打开可继续');break;
    case 'dialog-close':closeDialog();break;
    case 'confirm':{const cb=modalState?.callback;closeDialog();if(cb)cb();break;}
    case 'reset':confirmDialog('重置演示图库？','将恢复全部 12 张样例，并清除当前任务、待删清单和处理记录。受保护照片保持不变，不会影响真实照片。','重置演示',()=>{state={version:1,session:null,deleted:[],lastResult:null,queue:{},offlineDemo:false,protected:state.protected};reviewSelection.clear();save();goto('home');toast('演示图库已恢复')});break;
  }});
  document.addEventListener('input',event=>{const e=event.target;if(e.id!=='scope-place-query')return;const caret=e.selectionStart;draft.placeQuery=e.value.slice(0,120);draft.placeID=null;draft.unknownPlace=false;draft.location=false;render();const next=document.getElementById('scope-place-query');if(next){next.focus();next.setSelectionRange(caret,caret);}});
  document.addEventListener('change',event=>{const e=event.target;switch(e.id){case 'filter-favorite':filterDraft.favorite=e.value;sourceFilters(false);return;case 'scope-start':draft.start=e.value;break;case 'scope-end':draft.end=e.value;break;case 'scope-location':draft.location=e.checked;break;case 'scope-lat':draft.lat=e.value===''?NaN:Number(e.value);draft.location=true;break;case 'scope-lon':draft.lon=e.value===''?NaN:Number(e.value);draft.location=true;break;case 'scope-radius':draft.radius=Number(e.value);break;case 'scope-unknown':draft.includeUnknown=e.checked;break;default:return}render()});
  dialog.addEventListener('click',e=>{if(e.target===dialog){const r=dialog.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)closeDialog()}});
  dialog.addEventListener('cancel',()=>{modalState=null});
  window.addEventListener('storage',e=>{if(e.key===KEY)toast('另一窗口更新了进度；刷新页面可读取最新状态')});
  // Migrate legacy choices once; the independent queue survives new sessions.
  const legacyMode=session()&&session().mode!=='swipe';
  if(legacyMode)session().mode='swipe';
  if(!state.queue)save();
  else if(legacyMode){
    // Only migrate presentation. Existing queues and uncommitted comparison drafts are independent.
    for(const id of session().ids){
      const record=state.queue[id];
      if(!record||decision(id))continue;
      retainReviewChoice(session(),id,record.intent);
      for(const entry of session().history){
        if(entry?.decisions)retainReviewChoice(entry,id,record.intent);
      }
    }
    save();
  }
  window.addEventListener('online',()=>{render();if(page==='home')showStartupRecovery();});
  window.addEventListener('offline',()=>render());
  document.addEventListener('visibilitychange',()=>{if(!document.hidden&&page==='home')showStartupRecovery();});
  try{
    const nav=JSON.parse(sessionStorage.getItem('kacha.navigation'));
    sessionStorage.removeItem('kacha.navigation');
    if(nav){
      page=({work:'home',tools:'scope',review:'finish',finishHome:'finish'})[nav.page]||nav.page;
      revisitID=nav.revisitID;
      if(page==='revisit'&&state.queue?.[revisitID]?.intent!=='later')page='queue';
      draft=nav.draft;showTime=nav.showTime;showLocation=nav.showLocation;
      scopeBeforeInfo=nav.scopeBeforeInfo||null;infoField=nav.infoField||'place';
      tagIDs=nav.tagIDs||[];tagSelection=new Set(nav.tagSelection||[]);
    }
  }catch(e){}
  enforceProtection();
  render();
  // Run only at document startup, never again when returning to the home page.
  if(page==='home')showStartupRecovery();
  // Read-only inspection surface for verification. User actions still flow through visible controls.
  window.prototypeInspection={getState:()=>JSON.parse(JSON.stringify(state)),getPage:()=>page,getFilteredIDs:()=>swipeCandidates(draft).map(p=>p.id)};
