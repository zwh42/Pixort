
  'use strict';
  const KEY='photo-organize-prototype-v1';
  const languageChoice=window.KACHA_CHOICE;
  const locale=window.KACHA_LOCALE==='zh'?'zh-CN':'en-US';
  const app=document.getElementById('app'), dialog=document.getElementById('dialog');
  const esc=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  function svgURI(body){return 'data:image/svg+xml;charset=utf-8,'+encodeURIComponent(body)}
  const placeholder=svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="600" height="800"><rect width="600" height="800" fill="#f2f2f3"/><text x="300" y="390" text-anchor="middle" font-family="sans-serif" font-size="24" fill="#777">样例照片暂未加载</text><text x="300" y="430" text-anchor="middle" font-family="sans-serif" font-size="18" fill="#888">仍可体验选择与复核</text></svg>');
  const screenshot=svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="600" height="1000"><rect width="600" height="1000" fill="#fff"/><text x="48" y="68" font-family="sans-serif" font-size="22">9:41</text><text x="48" y="176" font-family="sans-serif" font-size="46" font-weight="600">周末计划</text><text x="48" y="230" font-family="sans-serif" font-size="22" fill="#777">备忘录 · 演示截图</text><path d="M48 270H552 M48 372H552 M48 474H552 M48 576H552" stroke="#ddd"/><g font-family="sans-serif" font-size="27" fill="#333"><text x="48" y="332">去湖边走一走</text><text x="48" y="434">整理旅行照片</text><text x="48" y="536">读完那本书</text></g><text x="48" y="922" font-family="sans-serif" font-size="20" fill="#999">仅用于原型演示</text></svg>');
  const photo=(id,image,date,place,lat,lon,extra={})=>({id,image:'../PhotoOrganize/Resources/Demo/sample0'+image+'.jpg',date,place,lat,lon,name:'照片 '+id.slice(1).padStart(2,'0'),kind:'photo',live:false,cloud:false,favorite:false,group:null,...extra});
  const PHOTOS=[
    photo('p1',1,'2026-08-03T09:16:00','杭州 · 西湖',30.25,120.15,{name:'草地上的猫',favorite:true,group:'duplicate1'}),
    photo('p2',1,'2026-08-03T09:16:02','杭州 · 西湖',30.25,120.15,{name:'草地上的猫 · 副本',group:'duplicate1',cloud:true}),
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
  function placeSuggestions(scope){return DEMO_PLACES.filter(p=>placeMatches(scope.placeQuery||'',p.aliases)).map(p=>({...p,count:filtered({...scope,location:false,placeQuery:'',placeID:p.id,unknownPlace:false,includeUnknown:false}).length})).filter(p=>p.count>0).sort((a,b)=>b.count-a.count||a.id.localeCompare(b.id));}
  function locationFields(){const all={...draft,location:false,placeQuery:'',placeID:null,unknownPlace:false,includeUnknown:false},total=filtered(all).length,unknown=filtered({...all,unknownPlace:true}).length,suggestions=placeSuggestions(draft);return `<div class="scope-fields"><div class="field"><label for="scope-place-query">搜索地点</label><input id="scope-place-query" type="search" maxlength="120" value="${esc(draft.placeQuery||'')}" placeholder="省、市、区县或拼音"></div><p class="footnote">支持中文、英文、拼音、部分名称和近似拼写。</p><div class="preset-row"><button data-action="location-clear">全部地点 · ${total}</button><button data-action="place-unknown" aria-pressed="${!!draft.unknownPlace}">地点未识别 · ${unknown}</button></div><p class="section-label">常用地点</p>${suggestions.map(p=>`<button class="row compact" data-action="place-preset" data-place="${p.id}" aria-pressed="${draft.placeID===p.id}"><span class="row-copy"><span class="row-title">${esc(p.title)}</span><span class="row-detail">${esc(p.parent)}</span></span><span>约 ${p.count} 张</span></button>`).join('')||'<p class="footnote">没有匹配的已识别地点</p>'}<div class="field"><label for="scope-unknown">同时包含地点未识别的照片</label><input id="scope-unknown" type="checkbox" ${draft.includeUnknown?'checked':''}></div><p class="footnote">数量仅包含当前范围内已识别且未受保护的照片。地点为演示数据，网页不请求地点服务。</p></div>`;}
  const GROUPS={duplicate1:{name:'草地上的猫',type:'duplicate',recommended:'p1',reason:'这张已收藏'},duplicate2:{name:'周末计划',type:'duplicate',recommended:'p9',reason:'保留较早的一张'},similar1:{name:'沿街建筑',type:'similar',recommended:'p3',reason:'这张是已收藏的实况'},similar2:{name:'山与湖',type:'similar',recommended:'p5',reason:'这张包含实况内容'}};
  const CATEGORIES=[['duplicate','重复照片'],['similar','相似照片'],['all','全部照片'],['screenshot','截图'],['live','实况照片'],['video','视频'],['screenrecord','录屏'],['burst','连拍']];
  const byID=id=>PHOTOS.find(p=>p.id===id);
  const defaultScope=()=>({category:'all',start:'',end:'',placeQuery:'',placeID:null,unknownPlace:false,location:false,lat:30.25,lon:120.15,radius:10,includeUnknown:false,cameras:[],albums:[],tags:[],favorite:'any'});
  let state={version:1,session:null,deleted:[],lastResult:null},page='home',draft=defaultScope(),draftMode='swipe',showTime=false,showLocation=false,saveError=false,toastTimer,modalState=null;
  try{const saved=JSON.parse(localStorage.getItem(KEY));if(saved&&saved.version===1&&Array.isArray(saved.deleted)){state=saved;if(state.session){const s=state.session;s.ids=s.ids.filter(id=>byID(id)&&!state.deleted.includes(id));s.decisions=s.decisions||{};s.history=s.history||[];if(s.cursor>=s.ids.length)s.cursor=s.ids.length?0:-1;}}}catch(e){saveError=true}
  state.protected=state.protected||{};
  const isProtected=id=>Object.prototype.hasOwnProperty.call(state.protected,id);
  const libraryPhotos=()=>PHOTOS.filter(p=>!state.deleted.includes(p.id));
  const available=()=>libraryPhotos().filter(p=>!isProtected(p.id));
  const session=()=>state.session;
  const categoryName=c=>CATEGORIES.find(x=>x[0]===c)?.[1]||'全部照片';
  const modeName=m=>m==='swipe'?'滑动整理':'批量整理';
  const decisionLabel=d=>({keep:'已保留',delete:'待删除',later:'稍后再看'}[d]||'未决定');
  const decision=id=>session()?.decisions[id]||null;
  const taskPhotos=()=>session()?session().ids.filter(id=>!isProtected(id)).map(byID).filter(Boolean):[];
  const pending=()=>taskPhotos().filter(p=>decision(p.id)==='delete');
  const later=()=>taskPhotos().filter(p=>decision(p.id)==='later');
  const countDecided=()=>taskPhotos().filter(p=>['keep','delete'].includes(decision(p.id))).length;
  function save(){syncReviewQueue();try{localStorage.setItem(KEY,JSON.stringify(state));saveError=false;return true}catch(e){saveError=true;return false}}
  function toast(text){const el=document.getElementById('toast');el.textContent=text;el.hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>el.hidden=true,2500)}
  function goto(next){if(next==='queue'){reviewSelection.clear();queueItems().forEach(p=>promptedIDs.add(p.id));}page=next;render();window.scrollTo({top:0,behavior:'instant'})}
  function navigation(title,back='home',right=''){return `<nav class="nav" aria-label="页面导航"><div class="nav-side"><button id="nav-back" data-action="nav" data-page="${back}" aria-label="${back==='home'?'返回首页':'返回整理'}">‹ ${back==='home'?'首页':'返回'}</button></div><div class="nav-title">${title}</div><div class="nav-side end">${right}<button class="settings-button" data-action="settings" aria-label="设置">⋯</button></div></nav>`}
  function image(p,extra=''){return `<img src="${esc(p.image)}" alt="${esc(p.name)}" draggable="false" ${extra}>`}
  function typeLabel(p){return p.live?'LIVE 示例':p.kind==='screenshot'?'截图':p.kind==='screenrecord'?'录屏示例':p.kind==='video'?'视频示例':p.burst?'连拍示例':'照片'}
  function dateLabel(p){return new Intl.DateTimeFormat(locale,{year:'numeric',month:'short',day:'numeric',hour:'2-digit',minute:'2-digit'}).format(new Date(p.date))}
  function snapshot(){const s=session();s.history.push({decisions:{...s.decisions},cursor:s.cursor,error:s.error||null});if(s.history.length>60)s.history.shift()}
  function nextCursor(after){const s=session();for(let i=after+1;i<s.ids.length;i++)if(!s.decisions[s.ids[i]])return i;for(let i=0;i<=after&&i<s.ids.length;i++)if(!s.decisions[s.ids[i]])return i;return -1}
  function choose(id,value,advance=false,confirmed=false){const s=session();if(!s||!s.ids.includes(id)||isProtected(id))return;if(value==='delete'&&!confirmed&&wouldEmptyGroup([id])){confirmDialog('将整组加入待删？','这一组在当前范围内的照片都将进入待删清单，没有保留项。最终仍需到复核页确认。','整组加入待删',()=>choose(id,value,advance,true));return;}snapshot();if(value)s.decisions[id]=value;else delete s.decisions[id];s.error=null;if(advance)s.cursor=nextCursor(s.ids.indexOf(id));save();render();}
  function wouldEmptyGroup(ids){return Object.keys(GROUPS).some(g=>{const members=groupMembers(g);return members.length>1&&members.some(p=>ids.includes(p.id))&&members.every(p=>ids.includes(p.id)||decision(p.id)==='delete');});}
  function chooseMany(ids,value){const s=session();if(!s)return;snapshot();for(const id of ids)if(s.ids.includes(id)&&!isProtected(id)){if(value)s.decisions[id]=value;else delete s.decisions[id]}s.error=null;save();render()}
  function undo(){const s=session(),previous=s.history.pop();if(!previous)return;s.decisions=previous.decisions;s.cursor=previous.cursor;s.error=previous.error;enforceProtection();save();render();toast('已撤销上一次操作')}
  function distance(a,b,c,d){const rad=v=>v*Math.PI/180;const x=Math.sin(rad(c-a)/2)**2+Math.cos(rad(a))*Math.cos(rad(c))*Math.sin(rad(d-b)/2)**2;return 6371*2*Math.atan2(Math.sqrt(x),Math.sqrt(Math.max(0,1-x)))}
  function matchesCategory(p,c){if(c==='all')return true;if(c==='duplicate'||c==='similar')return p.group&&GROUPS[p.group].type===c;if(c==='live')return p.live;if(c==='burst')return p.burst;if(c==='video')return p.kind==='video'||p.kind==='screenrecord';return p.kind===c}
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
  const ALBUMS=[['travel','旅行样例'],['saved','保存样例']];
  const SOURCE_TAGS=[['thisDevice','本机拍摄'],['otherPhone','其他手机'],['cameraImport','相机导入'],['wechat','微信保存'],['feishu','飞书保存'],['other','其他来源']];
  PHOTOS.forEach((p,i)=>{p.camera=i<5?'iphone17':i<7?'sony':i===11?'iphone13':p.kind==='screenshot'?'noMetadata':'unread';p.albumIDs=[i<8?'travel':'saved'];});
  const sourceTags=id=>state.sourceTags?.[id]||[];
  const sourceTitle=value=>SOURCE_TAGS.find(([id])=>id===value)?.[1]||'';
  const cameraTitle=value=>CAMERAS.find(([id])=>id===value)?.[1]||'设备信息待读取';
  const albumTitle=value=>ALBUMS.find(([id])=>id===value)?.[1]||'已选相册（当前不可用）';
  let filterDraft=null,tagIDs=[],tagSelection=new Set();
  function originMatches(p,scope){
    if(scope.cameras?.length&&!scope.cameras.includes(p.camera))return false;
    if(scope.albums?.length&&!scope.albums.some(id=>p.albumIDs.includes(id)))return false;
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
  function sourceFilters(open=true){
    if(open)filterDraft=JSON.parse(JSON.stringify(draft));
    const row=(field,id,title)=>{const selected=filterDraft[field]?.includes(id),count=filtered({...filterDraft,[field]:[id]}).length;
      return `<button class="row compact filter-option" data-action="filter-option" data-field="${field}" data-value="${id}" aria-pressed="${!!selected}"><span class="check" aria-hidden="true">${selected?'✓':''}</span><span class="row-copy">${esc(title)}</span><span class="row-count">${count}</span></button>`;};
    const section=(field,title,choices)=>`<p class="section-label">${title}</p><button class="text-button" data-action="filter-any" data-field="${field}" aria-pressed="${!filterDraft[field]?.length}">不限</button>${choices.map(([id,title])=>row(field,id,title)).join('')}`;
    openDialog(`<div class="dialog-head"><button data-action="dialog-close">取消</button><h2>设备与来源</h2><button id="filters-apply" data-action="filters-apply">应用</button></div><div class="dialog-inner"><p class="footnote">同类可多选，条件之间共同生效。数量只包含当前可访问且未受保护的照片。</p><div class="field"><label for="filter-favorite">收藏状态</label><select id="filter-favorite">${[['any','不限收藏'],['only','仅收藏'],['exclude','排除收藏']].map(([id,title])=>`<option value="${id}" ${(filterDraft.favorite||'any')===id?'selected':''}>${title}</option>`).join('')}</select></div>${section('cameras','拍摄设备',CAMERAS)}<p class="footnote">设备和相册均为演示数据，不代表样例图片的真实来源。</p>${section('albums','所属相册',ALBUMS)}<p class="footnote">相册名不代表保存来源；同名相册仍是独立相册。</p>${section('tags','来源标签 · 你标记的',SOURCE_TAGS)}<p class="footnote">微信、飞书和本机来源由你标记，不根据文件名或设备型号自动猜测。</p><button data-action="filters-clear">清除设备、相册与来源条件</button></div><div class="dialog-filter-footer" role="status">符合条件 ${filtered(filterDraft).length} 项</div>`,{type:'source-filters'});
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
  function scopeDescription(scope){let parts=[];if(scope.start||scope.end)parts.push((scope.start||'最早')+' 至 '+(scope.end||'最近'));if(scope.placeQuery||scope.placeID||scope.unknownPlace)parts.push(placeSummary(scope));else if(scope.location)parts.push('上次坐标范围');if(originSummary(scope)!=='不限')parts.push(originSummary(scope));return parts.join(' · ')||'全部时间 · 全部地点'}
  function newTask(){if(scopeProblem()||!filtered(draft).length)return;const create=()=>{const ids=filtered(draft).map(p=>p.id);state.session={id:Date.now().toString(),createdAt:new Date().toISOString(),mode:draftMode,scope:{...draft},ids,decisions:Object.fromEntries(ids.filter(id=>state.queue?.[id]).map(id=>[id,state.queue[id].intent])),cursor:0,history:[],error:null};save();goto('work')};if(session()&&session().ids.length)confirmDialog('开始新的整理？','将进入新范围。之前的待删和稍后项目仍保留在首页待复核清单中。','替换并开始',create);else create()}
  function homePreview(){const seen=new Set();const photos=libraryPhotos().filter(p=>p.kind==='photo'&&!isProtected(p.id)&&!seen.has(p.image)&&seen.add(p.image)).slice(0,3);return photos.length?`<div class="home-preview" aria-hidden="true">${photos.map(p=>image(p)).join('')}</div>`:'';}
  function home(){const s=session(),remaining=libraryPhotos().length;return `<div class="content home-title"><div class="brand-line"><div class="wordmark">Pixort<span>图甄</span></div><button id="settings-open" data-action="settings" aria-label="设置"><svg viewBox="0 0 24 24" width="24" height="24" fill="none" aria-hidden="true"><path d="M3 6h18M3 12h18M3 18h18M8 3v6M16 9v6M9 15v6" stroke="currentColor" stroke-width="1.5"/></svg></button></div><h1 class="brand-tagline">留下喜欢的。</h1><p class="intro">从一小部分照片开始。</p>${!s?homePreview():''}${offlineHome()}${s&&s.ids.length?`<button class="resume resume-task" id="resume-session" data-action="resume"><div class="row-copy"><h3>继续上次整理</h3><p>${categoryName(s.scope.category)} · ${pending().length} 张待删</p><div class="progress-line"><span style="width:${countDecided()/s.ids.length*100}%"></span></div></div><span class="arrow">→</span></button>`:''}<p class="section-label">选择整理方式</p><div class="rows mode-rows"><button class="row" id="choose-swipe" data-action="choose-mode" data-mode="swipe"><svg class="row-icon" viewBox="0 0 28 28" fill="none" aria-hidden="true"><rect x="7" y="4" width="14" height="20" rx="3" stroke="currentColor" stroke-width="1.4"/><path d="M3 11l-2 3 2 3 M25 11l2 3-2 3" stroke="currentColor" stroke-width="1.4"/></svg><div class="row-copy"><div class="row-title">滑动整理</div><div class="row-detail">逐张看清，左滑待删，右滑保留</div></div><span class="arrow">›</span></button><button class="row" id="choose-batch" data-action="choose-mode" data-mode="batch"><svg class="row-icon" viewBox="0 0 28 28" fill="none" aria-hidden="true"><path d="M3 3h8v8H3z M17 3h8v8h-8z M3 17h8v8H3z M17 17h8v8h-8z" stroke="currentColor" stroke-width="1.4"/></svg><div class="row-copy"><div class="row-title">批量整理</div><div class="row-detail">一起比较，多选后集中处理</div></div><span class="arrow">›</span></button></div><button class="protected-entry" id="protected-photos" data-action="nav" data-page="protected">${icon('lock')}<span>受保护照片</span><span class="protected-count">${protectedItems().length}</span><span class="arrow">›</span></button><div class="home-bottom"><div class="small">${isOnline()?'本机整理，安心选择':'离线也能继续整理'}</div><p class="footnote">演示图库 · ${remaining} 张照片<br>演示照片，不会改变你的系统相册。</p><button class="text-button small" id="about-prototype" data-action="about">原型说明</button></div></div>`}
  function scopePage(){const issue=scopeProblem(),items=issue?[]:filtered(draft);const counts=(c)=>{const ps=issue?[]:filtered(draft,c);if(c==='duplicate'||c==='similar')return new Set(ps.map(p=>p.group)).size+' 组 · '+ps.length+' 张';return ps.length+' 张'};return navigation('选择范围')+`<div class="content" style="padding-top:25px"><div class="eyebrow">${modeName(draftMode)} · 演示图库</div><h1>这次整理什么？</h1><p class="section-label">整理内容</p><div class="rows">${['all','duplicate','similar'].map(c=>{const title=categoryName(c);return `<button class="row category-row ${draft.category===c?'selected':''}" id="category-${c}" data-action="category" data-category="${c}" aria-pressed="${draft.category===c}"><span class="check" aria-hidden="true">${draft.category===c?'✓':''}</span><span class="row-copy row-title">${title}</span><span class="row-count">${counts(c)}</span></button>`}).join('')}</div><details class="photo-types" ${!['all','duplicate','similar'].includes(draft.category)?'open':''}><summary>其他照片类型</summary><div class="rows">${CATEGORIES.filter(([c])=>!['all','duplicate','similar'].includes(c)).map(([c,title])=>`<button class="row category-row ${draft.category===c?'selected':''}" id="category-${c}" data-action="category" data-category="${c}" aria-pressed="${draft.category===c}"><span class="check" aria-hidden="true">${draft.category===c?'✓':''}</span><span class="row-copy row-title">${title}</span><span class="row-count">${counts(c)}</span></button>`).join('')}</div></details><p class="section-label">筛选范围</p><div class="rows"><button class="row compact" id="toggle-date" data-action="toggle-date" aria-expanded="${showTime}"><div class="row-copy"><span class="row-title">时间</span><div class="row-detail">${draft.start||draft.end?esc((draft.start||'最早')+' — '+(draft.end||'最近')):'全部时间'}</div></div><span class="arrow">${showTime?'−':'+'}</span></button>${showTime?`<div class="scope-fields"><div class="field"><label for="scope-start">开始日期</label><input id="scope-start" type="date" value="${draft.start}"></div><div class="field"><label for="scope-end">结束日期</label><input id="scope-end" type="date" value="${draft.end}"></div><div class="preset-row"><button id="date-trip" data-action="date-trip">8 月杭州旅行</button><button id="date-clear" data-action="date-clear">不限时间</button></div><p class="footnote">包含开始和结束当天。样例日期为 2026 年 8—9 月。</p></div>`:''}<button class="row compact" id="toggle-location" data-action="toggle-location" aria-expanded="${showLocation}"><div class="row-copy"><span class="row-title">地点</span><div class="row-detail">${esc(placeSummary(draft))}</div></div><span class="arrow">${showLocation?'−':'+'}</span></button>${showLocation?locationFields():''}</div><div class="rows"><button class="row compact" id="scope-origins" data-action="source-filters"><span class="row-copy"><span class="row-title">设备与来源</span><span class="row-detail filter-summary">${esc(originSummary(draft))}</span></span><span class="arrow">›</span></button><button class="row compact" id="scope-tagging" data-action="start-tagging" ${!items.length?'disabled':''}>批量标记来源</button><button class="text-button" data-action="scope-clear">清除所有筛选</button></div>${issue?`<p class="scope-error" role="alert">${issue}</p>`:''}<p class="footnote" style="margin-top:15px">类别可能重叠。重复与相似为预置演示分组，未执行真实识别；无法可靠推断照片的接收来源。</p></div><div class="footer"><button id="start-session" class="primary" data-action="start" ${!items.length||issue?'disabled':''}>${items.length?'开始整理 '+items.length+' 张':'当前范围没有照片'}</button><p class="footer-note">${draft.category==='duplicate'||draft.category==='similar'?'只选择当前范围内的照片':'全部筛选条件共同生效'}</p></div>`}
  function workHeader(){const s=session();return navigation('整理中','home',`<button id="open-review-top" data-action="review">待删 ${pending().length}</button>`)+`<div class="work-head"><div class="work-heading"><h1>${categoryName(s.scope.category)}</h1><span class="small muted">演示图库</span></div><div class="segment" role="group" aria-label="整理模式"><button id="mode-swipe" data-action="switch-mode" data-mode="swipe" aria-pressed="${s.mode==='swipe'}">滑动整理</button><button id="mode-batch" data-action="switch-mode" data-mode="batch" aria-pressed="${s.mode==='batch'}">批量整理</button></div><div class="progress-line" aria-hidden="true"><span style="width:${s.ids.length?countDecided()/s.ids.length*100:0}%"></span></div><div class="work-subtitle"><span>${countDecided()} / ${s.ids.length} 张已决定${later().length?' · '+later().length+' 张稍后':''}</span><button id="task-scope" data-action="task-scope" style="font-size:12px;min-height:24px;padding:0">查看范围</button></div></div>`}
  function reviewLink(){return `<button class="review-link" id="open-review" data-action="review"><span>复核待删清单 <span class="small">${pending().length} 张</span></span><span class="arrow">›</span></button>`}
  function groupMembers(group){return taskPhotos().filter(p=>p.group===group)}
  function swipePage(){const s=session(),p=byID(s.ids[s.cursor]);if(!p)return `<div class="empty"><h2>本轮已看完</h2><p>${countDecided()} 张已有决定${later().length?'，还有 '+later().length+' 张留待稍后':''}。<br>可以复核清单，也可以切换批量模式继续检查。</p><button class="primary" id="finished-review" data-action="review">复核 ${pending().length} 张待删照片</button>${later().length?'<button id="review-later" data-action="review-later">继续看稍后项</button>':''}<button id="browse-again" data-action="browse-again">从第一张重新查看</button><button id="undo-decision" data-action="undo" ${!s.history.length?'disabled':''}>撤销上一步</button></div>`;const g=p.group&&GROUPS[p.group],members=p.group?groupMembers(p.group):[];return `<div class="photo-stage" id="swipe-stage" aria-label="照片预览，可向左滑待删，向右滑保留">${image(p)}<div class="photo-labels"><span class="badge">${typeLabel(p)}</span>${p.favorite?'<span class="badge">♡ 收藏</span>':''}</div><div id="swipe-hint" class="swipe-hint" aria-hidden="true"></div></div><div class="photo-info"><div class="top"><strong>${p.name}</strong><span class="small muted">${s.cursor+1} / ${s.ids.length}</span></div><p class="photo-meta">${dateLabel(p)} · ${p.place}</p><p class="photo-meta">${p.cloud?'☁ 仅缩略图示例 · 仍可标记删除':decisionLabel(decision(p.id))}</p>${p.live?'<button class="text-button small" id="live-info" data-action="live-info">查看实况说明</button>':''}</div>${g&&members.length>=2?`<div class="group-context"><div class="small"><strong>${g.type==='duplicate'?'重复':'相似'}组 · ${members.length} 张在范围内</strong><div class="mini-strip">${members.map(m=>`<button class="${p.id===m.id?'active':''}" id="jump-${m.id}" data-action="jump" data-id="${m.id}" aria-label="查看 ${m.name}">${image(m)}${decision(m.id)?`<span class="mini-mark">${decisionLabel(decision(m.id))}</span>`:''}</button>`).join('')}</div></div><button id="compare-current" data-action="compare" data-group="${p.group}">一起比较 ›</button></div>`:''}<div class="swipe-actions"><div class="main-actions"><button class="danger" id="swipe-delete" data-action="decide" data-value="delete" data-id="${p.id}">删除 ${icon('x')}</button><button id="swipe-keep" data-action="decide" data-value="keep" data-id="${p.id}">保留 ${icon('check')}</button></div><button class="protect-action" id="swipe-protect" data-action="protect" data-id="${p.id}">${icon('lock')} 保护照片</button><p class="action-explanation">选择可撤销，删除前还会复核。</p><div class="minor-actions"><button id="undo-decision" data-action="undo" ${!s.history.length?'disabled':''}>↶ 撤销</button><button id="swipe-later" data-action="decide" data-value="later" data-id="${p.id}">稍后再看</button></div>${reviewLink()}</div>`}
  function tile(p){return `<div class="tile"><button class="tile-image" id="select-${p.id}" data-action="toggle-select" data-id="${p.id}" aria-label="${decision(p.id)==='delete'?'取消待删':'选择待删'}：${esc(p.name)}" aria-pressed="${decision(p.id)==='delete'}">${image(p,'loading="lazy"')}<span class="check" aria-hidden="true">✓</span>${p.live||p.kind!=='photo'?`<span class="type-label">${typeLabel(p)}</span>`:''}${decision(p.id)==='keep'||decision(p.id)==='later'?`<span class="keep-label">${decisionLabel(decision(p.id))}</span>`:''}</button><div class="tile-detail"><span>${p.cloud?'☁ 缩略图':p.date.slice(5,10).replace('-','/')}</span><button id="detail-${p.id}" data-action="detail" data-id="${p.id}" aria-label="查看 ${esc(p.name)} 详情">查看</button></div></div>`}
  function batchPage(){const ps=taskPhotos(),groups=[...new Set(ps.filter(p=>p.group).map(p=>p.group))].filter(id=>groupMembers(id).length>=2);let sections=groups.map(id=>{const g=GROUPS[id],members=groupMembers(id);return `<section class="grid-section"><div class="grid-section-head"><h3>${g.type==='duplicate'?'重复':'相似'} · ${g.name}</h3><button id="compare-${id}" data-action="compare" data-group="${id}">比较 ${members.length} 张 ›</button></div><p class="grid-section-note">${g.type==='duplicate'?'相同内容的演示分组':'封面相近，实况内容可能不同'} · 可保留多张</p><div class="photo-grid">${members.map(tile).join('')}</div></section>`}).join('');const other=ps.filter(p=>!groups.includes(p.group));if(other.length)sections+=`<section class="grid-section"><div class="grid-section-head"><h3>${groups.length?'其他照片':'本次照片'}</h3><span class="small muted">${other.length} 张</span></div><div class="photo-grid">${other.map(tile).join('')}</div></section>`;if(!ps.length)sections='<div class="empty"><h2>本轮已看完</h2><p>已保存你的选择，可以复核待删清单。</p></div>';return `<div class="grid-toolbar"><span>${pending().length} 张待删</span><div><button id="batch-undo" data-action="undo" ${!session().history.length?'disabled':''}>撤销</button><span style="padding:0 8px;color:#ccc">·</span><button id="select-all" data-action="select-all">${pending().length===ps.length?'取消全选':'全选本次范围'}</button></div></div>${sections}<div class="footer"><button class="primary" id="batch-review" data-action="review">复核待删清单 · ${pending().length} 张</button><p class="footer-note">选择不会立即删除照片</p></div>`}
  function work(){if(!session())return home();return workHeader()+(session().mode==='swipe'?swipePage():batchPage())}
  function review(){const ps=pending();return navigation('复核待删清单','work')+`<div class="review-intro"><div class="eyebrow">演示操作</div><h1>${ps.length} 张待删除</h1><p>再看一眼。选择移出清单后，会保留该照片。<br>本次只处理你在当前范围内选中的样例。</p>${session().error?`<div class="status-error" role="alert">${esc(errorText())}</div>`:''}</div>${ps.length?`<div style="padding:0 24px 28px">${ps.map(p=>`<div class="review-row" id="review-row-${p.id}">${image(p)}<div class="row-copy"><strong>${p.name}</strong><div class="row-detail">${typeLabel(p)}${p.cloud?' · 仅缩略图':''}<br>${p.date.slice(0,10)}</div></div><button id="remove-${p.id}" data-action="remove-review" data-id="${p.id}">移出</button></div>`).join('')}</div><div class="footer"><button id="delete-demo" class="primary danger" data-action="delete-demo">模拟删除 ${ps.length} 张</button><div class="actions" style="margin-top:6px"><button id="simulate-failure" data-action="simulate-failure" class="small">模拟失败并保留选择</button><button id="resume-later" data-action="resume-later" class="small">下次继续</button></div><p class="footer-note">不会操作真实照片，也不估算释放空间</p></div>`:`<div class="empty"><h2>清单是空的</h2><p>返回整理，选择需要删除的照片。<br>仅浏览照片不会把它加入清单。</p><button id="empty-back" class="primary" data-action="nav" data-page="work">继续整理</button></div>`}`}
  function result(){const r=state.lastResult||{count:0,date:''};return navigation('处理结果')+`<div class="result-content"><div class="eyebrow">演示处理已完成</div><div class="result-number">${r.count}<span style="font-size:22px;letter-spacing:0;font-weight:400;margin-left:8px">张</span></div><h1>选择已处理</h1><p class="intro">这些样例已从演示图库移除。<br>你的真实相册没有发生变化。</p><div class="result-list"><div><span>演示图库剩余</span><span>${libraryPhotos().length} 张</span></div><div><span>未提交的待删项</span><span>${pending().length} 张</span></div></div><div class="stack">${session()?.ids.length?'<button class="primary" id="result-continue" data-action="nav" data-page="work">继续本次整理</button>':''}<button class="secondary" id="result-home" data-action="nav" data-page="home">返回首页</button><button id="result-reset" data-action="reset">重置全部演示数据</button></div><p class="footnote" style="margin-top:24px">真实 App 将使用系统删除确认；开启 iCloud 照片后，删除会影响同步图库，通常先进入“最近删除”。网页未接入 PhotoKit。</p></div>`}
  function render(){const focusID=document.activeElement?.id;app.innerHTML=polishCopy((saveError?'<div class="save-warning" role="alert">当前浏览器无法保存进度，请勿关闭页面。</div>':'')+({home,scope:scopePage,work,review,result,queue:queuePage,protected:protectedPage,tagging:taggingPage}[page]||home)());bindImages(app);if(focusID){const el=document.getElementById(focusID);if(el&&el.tagName!=='INPUT')el.focus({preventScroll:true})}if(page==='work'&&session()?.mode==='swipe')bindSwipe()}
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
  function detail(id){const p=byID(id);if(!session()?.ids.includes(id)||isProtected(id))return;openDialog(`<div class="dialog-head"><h2>${p.name}</h2><button id="detail-done" data-action="dialog-close">完成</button></div>${image(p,'class="detail-image"')}<div class="detail-content"><h3>${decisionLabel(decision(id))}</h3><p>${dateLabel(p)} · ${p.place}<br>${typeLabel(p)}${p.cloud?' · 本机只有缩略图（演示）':''}${p.favorite?' · 已收藏':''}</p><p class="footnote">${esc(cameraTitle(p.camera))} · 演示设备信息<br>${sourceTags(id).length?'你标记的：'+sourceTags(id).map(sourceTitle).join(' / '):'未标记来源'}</p><button data-action="source-editor" data-id="${id}">标记来源</button>${p.live?'<p>实况示例；网页展示静态封面。原生 App 可按需加载并播放真实 Live Photo。</p>':''}${p.kind==='video'||p.kind==='screenrecord'?'<p>此处仅演示视频分类与选择，不播放真实视频。</p>':''}<div class="actions"><button id="detail-keep" class="secondary" data-action="detail-decide" data-id="${id}" data-value="keep">保留 ${icon('check')}</button><button id="detail-delete" class="secondary danger" data-action="detail-decide" data-id="${id}" data-value="delete">删除 ${icon('x')}</button><button id="detail-later" class="secondary" data-action="detail-decide" data-id="${id}" data-value="later">稍后</button></div><button class="protect-action" id="detail-protect" data-action="protect" data-id="${id}">${icon('lock')} 保护照片</button></div>`,{type:'detail',id})}
  function compare(group){const g=GROUPS[group],members=groupMembers(group);if(members.length<2)return;const recommended=members.find(p=>p.id===g.recommended)||members[0];openDialog(`<div class="dialog-head"><h2>${g.type==='duplicate'?'重复':'相似'}组 · ${members.length} 张</h2><button id="compare-done" data-action="dialog-close">完成</button></div><div class="detail-content"><h3>${g.name}</h3><p>${g.type==='duplicate'?'预置的相同内容样例。':'预置相似候选；同封面的实况与静态仍可能不同。'}<br>建议保留「${recommended.name}」：${recommended.id===g.recommended?g.reason:'本次范围内的一张'}。你可以保留多张。</p></div><div class="compare-grid">${members.map(p=>`<div class="compare-item">${image(p)}<h3>${p.name}</h3><p>${typeLabel(p)}${p.cloud?' · 云端示例':''}</p><p>${decisionLabel(decision(p.id))}</p><button class="decision-button ${decision(p.id)==='keep'?'current':''}" id="group-keep-${p.id}" data-action="group-decide" data-id="${p.id}" data-group="${group}" data-value="keep">${decision(p.id)==='keep'?'✓ 已保留':'保留这张'}</button><button class="decision-button ${decision(p.id)==='delete'?'current':''}" id="group-delete-${p.id}" data-action="group-decide" data-id="${p.id}" data-group="${group}" data-value="delete">${decision(p.id)==='delete'?'✓ 待删除':'选择待删'}</button><button id="group-only-${p.id}" data-action="keep-only" data-id="${p.id}" data-group="${group}">保留这张，选择其余</button><button class="protect-action" id="group-protect-${p.id}" data-action="protect" data-id="${p.id}">${icon('lock')} 保护照片</button></div>`).join('')}</div><div class="compare-footer"><button id="group-keep-all" data-action="group-keep-all" data-group="${group}">保留这组全部照片</button><button id="group-later" data-action="group-later" data-group="${group}">这组稍后再看</button><button id="group-delete-all" class="danger" data-action="group-delete-all" data-group="${group}">将整组加入待删…</button></div>`,{type:'compare',group})}
  function doDelete(){const ids=pending().map(p=>p.id);if(!ids.length)return;confirmDialog(`模拟删除 ${ids.length} 张？`,'仅从演示图库移除这些样例。任务范围外的照片和真实系统相册都不会改变。','确认模拟删除',()=>{const s=session(),allowed=new Set(s.ids);const deleting=ids.filter(id=>allowed.has(id)&&s.decisions[id]==='delete'&&!isProtected(id));state.deleted=[...new Set([...state.deleted,...deleting])];s.ids=s.ids.filter(id=>!deleting.includes(id));deleting.forEach(id=>{delete s.decisions[id];delete state.queue[id];});s.history=[];s.error=null;s.cursor=s.ids.length?0:-1;state.lastResult={count:deleting.length,date:new Date().toISOString()};save();goto('result')})}
  const reviewSelection=new Set(),promptedIDs=new Set();
  const isOnline=()=>navigator.onLine&&!state.offlineDemo;
  const reasonLabel=r=>({marked:'等待你确认',offline:'离线时保存的选择',preview:'看清后再决定',failed:'上次处理未完成'}[r]||'待复核');
  const queueItems=()=>Object.keys(state.queue||{}).filter(id=>!state.deleted.includes(id)&&!isProtected(id)).map(byID).filter(Boolean);
  function syncReviewQueue(){
    state.queue=state.queue||{};
    enforceProtection();
    const s=session();if(!s)return;
    for(const id of s.ids){
      const intent=s.decisions[id];
      if(intent==='delete'||intent==='later'){
        if(state.queue[id]?.intent!==intent)state.queue[id]={intent,reason:intent==='later'?'preview':isOnline()?'marked':'offline',createdAt:Date.now()};
      }else delete state.queue[id];
    }
  }
  function offlineHome(){return `${!isOnline()?'<div class="offline-note" role="status">离线整理 · 选择保存在本机</div>':''}${queueItems().length?`<button class="pending-card" id="pending-queue" data-action="nav" data-page="queue"><span class="row-copy"><strong>待复核 ${queueItems().length} 项</strong><span class="row-detail">再看一眼，再做决定。</span></span><span class="arrow">›</span></button>`:''}`}
  function queuePage(){const items=queueItems(),count=items.filter(p=>reviewSelection.has(p.id)&&state.queue[p.id].intent==='delete').length;return navigation('待复核清单')+`<div class="review-intro"><div class="eyebrow">跨任务保存 · 演示图库</div><h1>${items.length} 项待复核</h1><p>重新看一眼，勾选本次要处理的照片。<br>${isOnline()?'网络已恢复，但不会自动删除。':'离线也可保存选择；未完成的项目继续保留。'}</p></div><div style="padding:0 24px">${items.map(p=>`<div class="review-row">${image(p)}<div class="row-copy"><strong>${p.name}</strong><div class="row-detail">${reasonLabel(state.queue[p.id].reason)}<br>${typeLabel(p)}</div><button id="queue-select-${p.id}" data-action="queue-select" data-id="${p.id}" aria-pressed="${reviewSelection.has(p.id)}">${reviewSelection.has(p.id)?'✓ 已选删除':'○ 选中删除'}</button></div><button id="queue-keep-${p.id}" data-action="queue-keep" data-id="${p.id}">移出清单</button><button class="protect-action" id="queue-protect-${p.id}" data-action="protect" data-id="${p.id}">${icon('lock')} 保护照片</button></div>`).join('')||'<p>没有待复核照片。</p>'}</div><div class="footer"><button id="queue-delete" data-action="queue-delete" class="primary danger" ${count?'':'disabled'}>模拟删除已选 ${count} 张</button><button id="queue-fail" data-action="queue-fail" ${count?'':'disabled'}>模拟失败并保留选择</button><p class="footer-note">只处理明确勾选项，不操作真实相册。</p></div>`}
  function queueDecision(id,value){
    if(!state.queue[id]||isProtected(id))return;
    if(value==='keep')delete state.queue[id];
    else state.queue[id]={...state.queue[id],intent:'delete',reason:'marked'};
    if(session()?.ids.includes(id))session().decisions[id]=value;
    save();render();
  }
  function deleteQueue(){
    const ids=queueItems().filter(p=>reviewSelection.has(p.id)&&state.queue[p.id].intent==='delete').map(p=>p.id);
    if(!ids.length)return;
    confirmDialog(`模拟删除已选 ${ids.length} 张？`,'只处理本次明确勾选的样例，其他待复核项继续保留。','确认模拟删除',()=>{
      const deleting=ids.filter(id=>state.queue[id]?.intent==='delete'&&!isProtected(id));
      state.deleted=[...new Set([...state.deleted,...deleting])];
      for(const id of deleting){delete state.queue[id];if(session())delete session().decisions[id];}
      if(session()){session().ids=session().ids.filter(id=>!deleting.includes(id));session().history=[];session().cursor=session().ids.length?0:-1;}
      state.lastResult={count:deleting.length,date:new Date().toISOString()};
      reviewSelection.clear();save();goto('queue');toast(`已处理 ${deleting.length} 张演示照片`);
    });
  }

  function icon(kind){const paths={x:'<path d="m6 6 12 12M18 6 6 18"/>',check:'<path d="m4 12 5 5L20 6"/>',lock:'<rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/>',unlock:'<rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 7-2"/>'};return `<svg class="action-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths[kind]}</svg>`}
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
    reviewSelection.delete(id);render();toast('已保护，可在首页查看');return true;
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
  function protectedPage(){return navigation('受保护照片')+`<div class="content"><h1>受保护照片</h1><p class="intro">保护照片不会再出现在清理中，只有在这里才能解除保护。</p><p class="footnote protection-note">保护仅在本 App 内生效，不是备份，也不会锁定系统相册。</p><p class="section-label">已保护 ${protectedItems().length} 张照片</p>${protectedItems().length?protectedItems().map(record=>`<div class="protected-row"><button class="protected-preview" id="protected-preview-${record.id}" data-action="protected-preview" data-id="${record.id}" aria-label="查看受保护照片">${record.photo?image(record.photo):icon('lock')}</button><div class="row-copy"><h3>${record.photo?record.photo.name:'当前无法访问，保护记录仍保留'}</h3><p class="footnote">保护时间：${new Intl.DateTimeFormat(locale,{dateStyle:'medium'}).format(new Date(record.protectedAt))}</p><button id="unprotect-${record.id}" data-action="unprotect" data-id="${record.id}">${icon('unlock')} 解除保护</button></div></div>`).join(''):'<div class="empty"><h2>还没有受保护照片</h2><p>整理时点击“保护照片”，就能将喜欢的照片放在这里。</p></div>'}</div>`}
  function protectedPreview(id){if(page!=='protected'||!isProtected(id)||!byID(id))return;const p=byID(id);openDialog(`<div class="dialog-head"><h2>受保护照片</h2><button data-action="dialog-close">完成</button></div>${image(p,'class="detail-image"')}<div class="detail-content"><h3>${p.name}</h3><p>${dateLabel(p)} · ${typeLabel(p)}</p><p>${icon('lock')} 已保护</p><button data-action="source-editor" data-id="${id}" data-protected="true">标记来源</button></div>`,{type:'protected-preview',id});}

  function settings(){openDialog(`<div class="dialog-head"><h2>设置</h2><button data-action="dialog-close">完成</button></div><div class="dialog-inner"><p class="section-label">外观</p><div class="appearance-options" role="group" aria-label="外观">${[['system','跟随系统'],['light','浅色'],['dark','深色']].map(([value,title])=>`<button id="appearance-${value}" data-action="appearance" data-appearance="${value}" aria-pressed="${window.KachaAppearance.choice===value}">${title}<span aria-hidden="true">${window.KachaAppearance.choice===value?'✓':''}</span></button>`).join('')}</div><p class="footnote">跟随系统会随设备的浅色或深色外观自动切换。</p><div class="divider"></div><p class="section-label">语言 / Language</p><div class="language-options"><button data-action="language" data-language="system" aria-pressed="${languageChoice==='system'}">跟随系统 / System</button><button data-action="language" data-language="zh" aria-pressed="${languageChoice==='zh'}">简体中文</button><button data-action="language" data-language="en" aria-pressed="${languageChoice==='en'}">English</button></div><div class="divider"></div><button id="toggle-offline" data-action="toggle-offline">${state.offlineDemo?'模拟联网':'模拟离线'}</button><p class="footnote">当前仅模拟断网；真实 iCloud 需真机验证。</p><button id="reset-demo" class="danger" data-action="reset">重置演示数据与选择</button></div>`,{type:'settings'});}
  function changeLanguage(value){
    try {
      localStorage.setItem('kacha.language',value);
      sessionStorage.setItem('kacha.navigation',JSON.stringify({page,draft,draftMode,showTime,showLocation,tagIDs,tagSelection:[...tagSelection]}));
      location.reload();
    } catch(e){toast('当前浏览器无法保存进度，请勿关闭页面。');}
  }
  function about(){openDialog(`<div class="dialog-head"><h2>关于这个原型</h2><button id="about-done" data-action="dialog-close">完成</button></div><div class="dialog-inner"><h3>可以完整体验整理流程</h3><p>双模式、时间与地理范围、分组比较、复核、失败保留与下次恢复。所有决定保存在当前浏览器，不上传到服务端。</p><h3>当前是演示图库</h3><p>照片内容为预置样例；日期、地点、媒体类型与分组为模拟数据。网页没有读取 PhotoKit，也未运行真实重复识别或播放实况。原生 App 的能力与验证情况请看项目文档。</p><div class="about-links"><a href="../docs/PRD.md" target="_blank" rel="noopener">查看产品需求文档 ↗</a><a href="../docs/ASSET_CREDITS.md" target="_blank" rel="noopener">样例图片来源 ↗</a></div><button id="reset-demo" class="danger text-button" data-action="reset">重置演示数据与选择</button></div>`)}
  function bindSwipe(){const stage=document.getElementById('swipe-stage');if(!stage)return;let start=null;stage.addEventListener('pointerdown',e=>{if(e.button!==0)return;start={x:e.clientX,y:e.clientY,id:e.pointerId};stage.setPointerCapture(e.pointerId)});stage.addEventListener('pointermove',e=>{if(!start)return;const dx=e.clientX-start.x,dy=e.clientY-start.y,h=document.getElementById('swipe-hint');if(Math.abs(dx)>25&&Math.abs(dx)>Math.abs(dy)*1.3){h.textContent=dx>0?'保留 ✓':'删除 ×';h.style.opacity=Math.min(Math.abs(dx)/200,.85);h.style.color=dx>0?'var(--text)':'var(--red)'}else h.style.opacity=0});const end=e=>{if(!start)return;const dx=e.clientX-start.x,dy=e.clientY-start.y;start=null;document.getElementById('swipe-hint').style.opacity=0;if(Math.abs(dx)>75&&Math.abs(dx)>Math.abs(dy)*1.3){const id=session().ids[session().cursor];choose(id,dx>0?'keep':'delete',true)}};stage.addEventListener('pointerup',end);stage.addEventListener('pointercancel',()=>{start=null;document.getElementById('swipe-hint').style.opacity=0})}
  document.addEventListener('click',event=>{const b=event.target.closest('[data-action]');if(!b||b.disabled)return;const {action,id,group,value,mode}=b.dataset;switch(action){
    case 'source-filters':sourceFilters();break;
    case 'filter-option':{const field=b.dataset.field;if(!['cameras','albums','tags'].includes(field))break;const values=new Set(filterDraft[field]||[]);if(values.has(value))values.delete(value);else values.add(value);filterDraft[field]=[...values];sourceFilters(false);break;}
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
    case 'protect':if(protectPhoto(id)&&dialog.open)closeDialog();break;
    case 'unprotect':requestUnprotect(id);break;
    case 'protected-preview':protectedPreview(id);break;
    case 'settings':settings();break;
    case 'language':changeLanguage(b.dataset.language);break;
    case 'appearance':if(window.KachaAppearance.set(b.dataset.appearance)){dialog.querySelectorAll('[data-action=appearance]').forEach(el=>{const selected=el.dataset.appearance===window.KachaAppearance.choice;el.setAttribute('aria-pressed',String(selected));el.querySelector('span').textContent=selected?'✓':'';});}else toast('未能保存外观设置，请重试。');break;
    case 'toggle-offline':state.offlineDemo=!state.offlineDemo;save();render();if(dialog.open)closeDialog();if(isOnline())showStartupRecovery();break;
    case 'queue-select':if(reviewSelection.has(id)){reviewSelection.delete(id);render();}else{reviewSelection.add(id);queueDecision(id,'delete');}break;
    case 'queue-keep':reviewSelection.delete(id);queueDecision(id,'keep');break;
    case 'queue-delete':deleteQueue();break;
    case 'queue-fail':queueItems().filter(p=>reviewSelection.has(p.id)).forEach(p=>state.queue[p.id].reason='failed');save();render();toast('处理未完成，选择已保存');break;
    case 'nav':goto(b.dataset.page);break;
    case 'choose-mode':draftMode=mode;draft=defaultScope();showTime=false;showLocation=false;goto('scope');break;
    case 'resume':goto('work');break;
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
    case 'switch-mode':session().mode=mode;save();render();break;
    case 'review':goto('review');break;
    case 'decide':choose(id,value,true);break;
    case 'undo':undo();break;
    case 'toggle-select':choose(id,decision(id)==='delete'?null:'delete');break;
    case 'select-all':if(pending().length===session().ids.length)chooseMany(session().ids,null);else confirmDialog('选择本次范围的全部照片？',`将 ${session().ids.length} 张样例加入待删，包括已标记保留的照片。你仍需在复核页确认删除。`,'全部加入待删',()=>chooseMany(session().ids,'delete'));break;
    case 'jump':session().cursor=session().ids.indexOf(id);save();render();break;
    case 'review-later':session().cursor=session().ids.indexOf(later()[0].id);save();render();break;
    case 'browse-again':session().cursor=0;save();render();break;
    case 'task-scope':openDialog(`<div class="dialog-inner"><h2>本次整理范围</h2><p>${categoryName(session().scope.category)}<br>${esc(scopeDescription(session().scope))}<br>${session().scope.unknownPlace?'地点未识别':session().scope.placeQuery||session().scope.placeID?(session().scope.includeUnknown?'同时包含地点未识别的照片':'仅包含已识别地点的照片'):session().scope.location?(session().scope.includeUnknown?'包含无定位照片':'不包含无定位照片'):'包含有定位和无定位照片'}<br>候选照片在开始时固定，只处理此任务中的选择。</p><button id="scope-done" class="primary" data-action="dialog-close">知道了</button></div>`);break;
    case 'live-info':openDialog('<div class="dialog-inner"><h2>实况示例</h2><p>网页展示静态封面。原生 App 可按需加载并播放真实 Live Photo。若资源尚在 iCloud，可以先标记或复核删除，不必等待实况下载。</p><button id="live-done" class="primary" data-action="dialog-close">继续整理</button></div>');break;
    case 'detail':detail(id);break;
    case 'detail-decide':choose(id,value);if(modalState?.type!=='confirm')detail(id);break;
    case 'compare':compare(group);break;
    case 'group-decide':choose(id,value);if(modalState?.type!=='confirm')compare(group);break;
    case 'keep-only':if(isProtected(id))break;snapshot();for(const p of groupMembers(group))session().decisions[p.id]=p.id===id?'keep':'delete';session().error=null;save();render();compare(group);break;
    case 'group-keep-all':chooseMany(groupMembers(group).map(p=>p.id),'keep');compare(group);break;
    case 'group-later':chooseMany(groupMembers(group).map(p=>p.id),'later');closeDialog();break;
    case 'group-delete-all':confirmDialog('将整组加入待删？','这一组在当前范围内的照片都将进入待删清单，没有保留项。最终仍需到复核页确认。','整组加入待删',()=>chooseMany(groupMembers(group).map(p=>p.id),'delete'));break;
    case 'remove-review':choose(id,'keep');toast('已移出待删清单');break;
    case 'delete-demo':doDelete();break;
    case 'simulate-failure':pending().forEach(p=>state.queue[p.id].reason='failed');session().error='demo_failure';save();render();break;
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
  if(!state.queue){state.queue={};syncReviewQueue();save();}
  window.addEventListener('online',()=>{render();if(page==='home')showStartupRecovery();});
  window.addEventListener('offline',()=>render());
  document.addEventListener('visibilitychange',()=>{if(!document.hidden&&page==='home')showStartupRecovery();});
  try{const nav=JSON.parse(sessionStorage.getItem('kacha.navigation'));sessionStorage.removeItem('kacha.navigation');if(nav){page=nav.page;draft=nav.draft;draftMode=nav.draftMode;showTime=nav.showTime;showLocation=nav.showLocation;tagIDs=nav.tagIDs||[];tagSelection=new Set(nav.tagSelection||[]);}}catch(e){}
  enforceProtection();
  render();
  // Run only at document startup, never again when returning to the home page.
  if(page==='home')showStartupRecovery();
  // Read-only inspection surface for verification. User actions still flow through visible controls.
  window.prototypeInspection={getState:()=>JSON.parse(JSON.stringify(state)),getPage:()=>page,getFilteredIDs:()=>filtered(draft).map(p=>p.id)};
