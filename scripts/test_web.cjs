const fs=require('node:fs'), vm=require('node:vm'), assert=require('node:assert/strict');
const path=require('node:path');const root=path.resolve(__dirname,'..');let checks=0;
function test(name,fn){fn();checks++;console.log('PASS '+name);}
function boot(lang='zh',saved=null){
 const storage=new Map(saved?[['photo-organize-prototype-v1',JSON.stringify(saved)]]:[]),handlers={};
 const element=()=>({innerHTML:'',textContent:'',hidden:true,open:false,querySelectorAll:()=>[],addEventListener(){},showModal(){this.open=true},close(){this.open=false},style:{}});
 const els={app:element(),dialog:element(),toast:element()};
 const document={activeElement:null,hidden:false,getElementById:id=>els[id]||null,addEventListener:(e,fn)=>handlers[e]=fn};
 const ctx=vm.createContext({document,window:{KACHA_CHOICE:lang,KACHA_LOCALE:lang,KachaAppearance:{choice:'system',set(value){this.choice=value;storage.set('kacha.appearance',value);return true;}},addEventListener(){},scrollTo(){}},localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v)},sessionStorage:{getItem:()=>null,removeItem(){},setItem(){}},navigator:{onLine:true},location:{reload(){}},setTimeout:()=>1,clearTimeout(){},Intl,console,URL});
 vm.runInContext(fs.readFileSync(path.join(root,'prototype/app.'+lang+'.js'),'utf8'),ctx);
 return {run:code=>vm.runInContext(code,ctx),data:()=>JSON.parse(vm.runInContext('JSON.stringify(state)',ctx)),els,storage,click:(action,extras={})=>handlers.click({target:{closest:()=>({disabled:false,dataset:{action,...extras}})}})};
}
for(const lang of ['zh','en']){
 const b=boot(lang),run=b.run;
 test(lang+' renders localized brand',()=>assert.match(b.els.app.innerHTML,lang==='zh'?/留下喜欢的。/:/Keep what you love\./));
 test(lang+' date boundary is inclusive',()=>assert.equal(run("filtered({...defaultScope(),start:'2026-08-03',end:'2026-08-03'}).length"),4));
 test(lang+' empty date scope',()=>assert.equal(run("filtered({...defaultScope(),start:'2027-01-01'}).length"),0));
 test(lang+' location excludes unknown',()=>assert.equal(run('filtered({...defaultScope(),location:true}).length'),6));
 test(lang+' location can include unknown',()=>assert.equal(run('filtered({...defaultScope(),location:true,includeUnknown:true}).length'),9));
 test(lang+' singleton duplicate excluded',()=>assert.equal(run("filtered({...defaultScope(),category:'duplicate',start:'2026-09-02'}).length"),0));
 test(lang+' invalid coordinates are rejected',()=>assert.ok(run('draft={...defaultScope(),location:true,lat:91};scopeProblem()')));
 test(lang+' invalid date order rejected',()=>assert.ok(run("draft={...defaultScope(),start:'2026-09-02',end:'2026-09-01'};scopeProblem()")));
 run('draft=defaultScope();newTask()');
 test(lang+' selected photo is not deleted',()=>{b.click('decide',{id:'p2',value:'delete'});assert.equal(b.data().deleted.length,0);assert.equal(b.data().queue.p2.intent,'delete')});
 test(lang+' undo restores selection and queue',()=>{b.click('undo');assert.equal(b.data().session.decisions.p2,undefined);assert.equal(b.data().queue.p2,undefined)});
 test(lang+' offline choices saved independently',()=>{run("state.offlineDemo=true;choose('p2','delete',true);choose('p3','later',true)");assert.equal(b.data().queue.p2.reason,'offline');assert.equal(b.data().queue.p3.intent,'later')});
 test(lang+' mode switch preserves all decisions',()=>{const before=b.data().session.decisions;b.click('switch-mode',{mode:'batch'});assert.deepEqual(b.data().session.decisions,before)});
 test(lang+' whole-group selection requires confirmation',()=>{b.click('decide',{id:'p1',value:'delete'});assert.equal(b.data().session.decisions.p1,undefined);assert.equal(run('modalState.type'),'confirm');b.click('dialog-close')});
 test(lang+' detail cannot cover whole-group confirmation',()=>{run("detail('p1')");b.click('detail-decide',{id:'p1',value:'delete'});assert.equal(run('modalState.type'),'confirm');assert.equal(b.data().session.decisions.p1,undefined);b.click('dialog-close')});
 test(lang+' comparison cannot cover whole-group confirmation',()=>{run("compare('similar1')");b.click('group-decide',{id:'p1',value:'delete',group:'similar1'});assert.equal(run('modalState.type'),'confirm');assert.equal(b.data().session.decisions.p1,undefined);b.click('confirm');assert.equal(b.data().session.decisions.p1,'delete');b.click('undo')});
 test(lang+' new task preserves global queue',()=>{run("draft={...defaultScope(),category:'screenshot'};newTask()");b.click('confirm');assert.deepEqual(b.data().session.ids,['p9','p10']);assert.equal(b.data().queue.p2.intent,'delete');assert.equal(b.data().queue.p3.intent,'later')});
 test(lang+' recovered list starts unchecked',()=>{run("goto('queue')");assert.equal(run('reviewSelection.size'),0);assert.match(b.els.app.innerHTML,/id="queue-delete"[^>]*disabled/)});
 let recovery;test(lang+' recovery never deletes automatically',()=>{recovery=boot(lang,b.data());recovery.run('state.offlineDemo=false;showStartupRecovery()');assert.equal(recovery.data().deleted.length,0);assert.equal(recovery.run('modalState.type'),'startup-recovery');recovery.click('dialog-close')});
 test(lang+' network flaps do not re-prompt same batch',()=>{recovery.run('showStartupRecovery()');assert.equal(recovery.els.dialog.open,false)});
 test(lang+' failure retains selected and later records',()=>{b.click('queue-select',{id:'p2'});b.click('queue-fail');assert.equal(b.data().queue.p2.reason,'failed');assert.equal(b.data().queue.p3.intent,'later');assert.equal(b.data().deleted.length,0)});
 test(lang+' cancel final confirmation preserves library',()=>{b.click('queue-delete');b.click('dialog-close');assert.equal(b.data().deleted.length,0)});
 test(lang+' deletion only processes explicitly selected items',()=>{b.click('queue-delete');b.click('confirm');assert.deepEqual(b.data().deleted,['p2']);assert.equal(b.data().queue.p3.intent,'later');assert.equal(b.data().queue.p2,undefined)});
 test(lang+' reload and language change preserve session and queue',()=>{const next=boot(lang==='en'?'zh':'en',b.data());assert.deepEqual(next.data().session,b.data().session);assert.deepEqual(next.data().queue,b.data().queue);assert.deepEqual(next.data().deleted,['p2'])});
 test(lang+' appearance change keeps session, queue, protection and open settings',()=>{run('settings()');const before=b.data();b.click('appearance',{appearance:'dark'});assert.deepEqual(b.data(),before);assert.equal(run('modalState.type'),'settings');assert.equal(b.storage.get('kacha.appearance'),'dark')});
 test(lang+' comparison, detail, result, settings render',()=>{run("compare('duplicate2');detail('p9');settings();about();result();scopePage();work();review();queuePage()")});
 if(lang==='en'){
  test('English singular and plural',()=>{assert.equal(run("polishCopy('1 photos; 2 group; 11 items; 1 demo photos')"),'1 photo; 2 groups; 11 items; 1 demo photo')});
  test('English screens contain no Chinese copy',()=>{const html=run("[home(),scopePage(),work(),review(),queuePage(),result()].join('')");assert.doesNotMatch(html,/[\u3400-\u9fff]/)});
 }
}
const legacy={version:1,deleted:[],session:{ids:['p1','p2'],decisions:{p1:'delete',p2:'later'},history:[],cursor:0,scope:{category:'all'},mode:'swipe'}};
test('legacy choices migrate exactly once',()=>{const b=boot('en',legacy);assert.equal(Object.keys(b.data().queue).length,2);const again=boot('en',b.data());assert.deepEqual(again.data().queue,b.data().queue)});
for(const lang of ['zh','en']){
 const b=boot(lang),run=b.run;
 run('draft=defaultScope();newTask()');
 test(lang+' protection overrides delete and keeps other undo',()=>{
  run("choose('p7','keep');choose('p2','delete');protectPhoto('p2')");
  assert.ok(b.data().protected.p2);assert.equal(b.data().queue.p2,undefined);
  assert.equal(run("taskPhotos().some(p=>p.id==='p2')"),false);
  b.click('undo');assert.ok(b.data().protected.p2);assert.equal(b.data().session.decisions.p7,undefined);assert.equal(b.data().session.decisions.p2,undefined);
 });
 test(lang+' protection excludes candidate counts and singleton groups',()=>{
  assert.equal(run('available().length'),11);assert.equal(run('libraryPhotos().length'),12);
  run("session().cursor=session().ids.indexOf('p1')");
  assert.doesNotMatch(run('swipePage()'),/id="compare-current"/);
  assert.doesNotMatch(run('batchPage()'),/id="compare-duplicate1"/);
  assert.match(run('batchPage()'),/id="select-p1"/);
  assert.equal(run("filtered({...defaultScope(),category:'duplicate'}).some(p=>p.id==='p1'||p.id==='p2')"),false);
  b.click('toggle-select',{id:'p2'});assert.equal(b.data().queue.p2,undefined);
 });
 test(lang+' protected photos survive offline restart and language change',()=>{
  run('state.offlineDemo=true;save()');const next=boot(lang==='zh'?'en':'zh',b.data());
  assert.ok(next.data().protected.p2);assert.equal(next.run("available().some(p=>p.id==='p2')"),false);
 });
 test(lang+' new session and bulk selection cannot reinclude protection',()=>{
  run('draft=defaultScope();newTask()');b.click('confirm');run("chooseMany(session().ids,'delete')");
  assert.equal(b.data().session.ids.includes('p2'),false);assert.equal(b.data().queue.p2,undefined);
 });
 test(lang+' unlocking is only offered from protected collection',()=>{
  run("requestUnprotect('p2')");assert.notEqual(run('modalState?.type'),'confirm');
  run("goto('protected');requestUnprotect('p2')");assert.equal(run('modalState.type'),'confirm');b.click('dialog-close');assert.ok(b.data().protected.p2);
 });
 test(lang+' unprotect requires confirmation and starts without old decision',()=>{
  run("requestUnprotect('p2')");b.click('confirm');assert.equal(b.data().protected.p2,undefined);
  assert.equal(b.data().session.ids.includes('p2'),false);assert.equal(b.data().queue.p2,undefined);
  run('draft=defaultScope();newTask()');b.click('confirm');assert.ok(b.data().session.ids.includes('p2'));assert.equal(b.data().session.decisions.p2,undefined);
 });
 test(lang+' a stale deletion confirmation cannot delete a protected photo',()=>{
  const c=boot(lang);c.run("draft=defaultScope();newTask();choose('p2','delete');doDelete();var stale=modalState.callback;protectPhoto('p2');stale()");
  assert.equal(c.data().deleted.includes('p2'),false);assert.ok(c.data().protected.p2);
 });
 test(lang+' stale queue confirmation cannot delete a newly protected item',()=>{
  const c=boot(lang);c.run("draft=defaultScope();newTask();choose('p2','delete');goto('queue');reviewSelection.add('p2');deleteQueue();var stale=modalState.callback;protectPhoto('p2');stale()");
  assert.equal(c.data().deleted.includes('p2'),false);assert.equal(c.data().queue.p2,undefined);
 });
 test(lang+' ordinary demo reset preserves protection',()=>{
  run("protectPhoto('p3')");b.click('reset');b.click('confirm');assert.ok(b.data().protected.p3);assert.equal(run("available().some(p=>p.id==='p3')"),false);
 });
 test(lang+' all protected yields correct empty cleaning state',()=>{
  run('available().forEach(p=>protectPhoto(p.id))');assert.equal(run('available().length'),0);assert.equal(run('protectedItems().length'),12);
  assert.equal(run('filtered(defaultScope()).length'),0);assert.match(run('scopePage()'),/disabled/);
 });
 test(lang+' protection write failure rolls back session and queue',()=>{
  const c=boot(lang);c.run("draft=defaultScope();newTask();choose('p2','delete');localStorage.setItem=()=>{throw Error('quota')}");const before=c.data();
  assert.equal(c.run("protectPhoto('p2')"),false);assert.deepEqual(c.data(),before);
 });
 test(lang+' unprotect write failure keeps protection',()=>{
  const c=boot(lang);c.run("protectPhoto('p2');goto('protected');requestUnprotect('p2');localStorage.setItem=()=>{throw Error('quota')}");c.click('confirm');assert.ok(c.data().protected.p2);
 });
 test(lang+' old saved conflicting decisions lose to protection',()=>{
  const c=boot(lang);c.run("draft=defaultScope();newTask();choose('p2','delete')");const saved=c.data();saved.protected={p2:{protectedAt:new Date().toISOString()}};const next=boot(lang,saved);
  assert.equal(next.data().session.ids.includes('p2'),false);assert.equal(next.data().queue.p2,undefined);next.click('undo');assert.equal(next.data().session.decisions.p2,undefined);
 });
 test(lang+' protected preview has no cleanup or unlock actions',()=>{
  run("goto('protected');protectedPreview('p3')");assert.doesNotMatch(b.els.dialog.innerHTML,/data-action="(?:unprotect|protect|detail-decide)"/);
  if(lang==='en')assert.doesNotMatch(run('protectedPage()'),/[\u3400-\u9fff]/);
 });
}
for(const lang of ['zh','en']){
 const b=boot(lang),run=b.run;
 const ids=expression=>JSON.parse(run(`JSON.stringify(${expression}.map(p=>p.id))`));
 test(lang+' source filters OR camera models and AND other facets',()=>{
  assert.equal(run("filtered({...defaultScope(),cameras:['iphone17','sony']}).length"),7);
  assert.deepEqual(ids("filtered({...defaultScope(),cameras:['iphone17','sony'],albums:['travel'],favorite:'only',start:'2026-08-03',end:'2026-08-03',location:true})"),['p1','p3']);
 });
 test(lang+' unread and no metadata are distinct, neither implies a save channel',()=>{
  assert.deepEqual(ids("filtered({...defaultScope(),cameras:['noMetadata']})"),['p9','p10']);
  assert.deepEqual(ids("filtered({...defaultScope(),cameras:['unread']})"),['p8','p11']);
  assert.equal(run("filtered({...defaultScope(),tags:['wechat','thisDevice']}).length"),0);
 });
 test(lang+' legacy scope and empty facets preserve all candidates',()=>{
  assert.equal(run("filtered({category:'all'}).length"),12);
  assert.equal(run("filtered({...defaultScope(),favorite:'exclude'}).length"),10);
 });
 test(lang+' filter cancel discards draft, apply commits it, clear retains dates',()=>{
  run("draft={...defaultScope(),start:'2026-08-03'}");b.click('source-filters');
  b.click('filter-option',{field:'cameras',value:'sony'});b.click('dialog-close');
  assert.equal(run('draft.cameras.length'),0);
  b.click('source-filters');b.click('filter-option',{field:'cameras',value:'sony'});b.click('filters-apply');
  assert.equal(run('draft.cameras[0]'),'sony');
  b.click('source-filters');b.click('filters-clear');b.click('filters-apply');
  assert.equal(run('draft.start'),'2026-08-03');assert.equal(run('draft.cameras.length'),0);
 });
 run("draft=defaultScope();newTask();choose('p2','delete');choose('p3','later')");
 test(lang+' labels are independent of decisions, queue and task snapshot',()=>{
  const before=b.data();run("setSourceTags(['p2'],'wechat');setSourceTags(['p2'],'cameraImport')");
  assert.deepEqual(b.data().sourceTags.p2,['wechat','cameraImport']);
  assert.deepEqual(b.data().session,before.session);assert.deepEqual(b.data().queue,before.queue);
  assert.equal(run("filtered({...defaultScope(),tags:['wechat','cameraImport']}).length"),1);
  assert.equal(run("filtered({...defaultScope(),tags:['wechat'],category:'duplicate'}).length"),0);
 });
 test(lang+' batch labeling starts unchecked and cancellation changes nothing',()=>{
  run("draft={...defaultScope(),cameras:['iphone13']}");b.click('start-tagging');
  assert.equal(run('tagSelection.size'),0);assert.match(b.els.app.innerHTML,/id="tagging-menu"[^>]*disabled/);
  b.click('tagging-all');b.click('tagging-menu');const before=b.data();
  b.click('tagging-label',{value:'feishu'});assert.equal(run('modalState.type'),'confirm');
  b.click('dialog-close');assert.deepEqual(b.data(),before);
 });
 test(lang+' batch confirmation updates only selected labels and preserves pending decisions',()=>{
  const before=b.data();b.click('tagging-menu');b.click('tagging-label',{value:'feishu'});b.click('confirm');
  assert.deepEqual(b.data().sourceTags.p12,['feishu']);assert.deepEqual(b.data().session,before.session);
  assert.deepEqual(b.data().queue,before.queue);assert.equal(run('page'),'scope');
 });
 test(lang+' labels persist across language, reload and offline state',()=>{
  run('state.offlineDemo=true;save()');const next=boot(lang==='en'?'zh':'en',b.data());
  assert.deepEqual(next.data().sourceTags,b.data().sourceTags);
  assert.equal(next.run("filtered({...defaultScope(),tags:['feishu']}).length"),1);
 });
 test(lang+' tag removal does not remove another tag or change fixed task candidates',()=>{
  const before=b.data().session;run("setSourceTags(['p2'],'wechat',true)");
  assert.deepEqual(b.data().sourceTags.p2,['cameraImport']);assert.deepEqual(b.data().session,before);
  run("setSourceTags(['p2'],null)");assert.equal(b.data().sourceTags.p2,undefined);
 });
 test(lang+' protected photos stay out of filters and stale batch confirmation',()=>{
  run("draft={...defaultScope(),tags:['feishu']}");b.click('start-tagging');b.click('tagging-all');
  b.click('tagging-menu');b.click('tagging-label',{value:'wechat'});
  run("var sourceConfirmation=modalState.callback;protectPhoto('p12');sourceConfirmation()");
  assert.deepEqual(b.data().sourceTags.p12,['feishu']);assert.equal(run('filtered(draft).length'),0);
 });
 test(lang+' tag write failure rolls back and keeps batch selection for retry',()=>{
  const c=boot(lang);c.run("draft=defaultScope();newTask();choose('p2','delete')");
  c.click('start-tagging');c.click('tagging-toggle',{id:'p2'});c.click('tagging-menu');c.click('tagging-label',{value:'wechat'});
  const before=c.data();c.run("localStorage.setItem=()=>{throw Error('quota')}");c.click('confirm');
  assert.deepEqual(c.data(),before);assert.equal(c.run("tagSelection.has('p2')"),true);assert.equal(c.run('page'),'tagging');
 });
 if(lang==='en')test('English source UI has no untranslated copy',()=>{
  run('sourceFilters()');assert.doesNotMatch(b.els.dialog.innerHTML,/[\u3400-\u9fff]/);
  run("sourceEditor('p1')");assert.doesNotMatch(b.els.dialog.innerHTML,/[\u3400-\u9fff]/);
  assert.doesNotMatch(run('taggingPage()'),/[\u3400-\u9fff]/);
 });
}
for(const lang of ['zh','en']){
 const b=boot(lang),run=b.run;
 test(lang+' place search supports Chinese English pinyin and typos',()=>{
  for(const query of ['上海','shanghai','SHANGHAI','shangha','shanghi','shang hai'])assert.equal(run(`filtered({...defaultScope(),placeQuery:${JSON.stringify(query)}}).length`),3,query);
  assert.equal(run("filtered({...defaultScope(),placeQuery:'黄浦'}).length"),3);
  assert.equal(run("filtered({...defaultScope(),placeQuery:'beijing'}).length"),0);
 });
 test(lang+' offline demo province matches Chinese and pinyin',()=>{
  assert.equal(run("filtered({...defaultScope(),placeQuery:'zhejiang'}).length"),6);
  assert.equal(run("filtered({...defaultScope(),placeQuery:'浙江'}).length"),6);
 });
 test(lang+' unidentified places and text filter intersection',()=>{
  assert.equal(run("filtered({...defaultScope(),unknownPlace:true}).length"),3);
  assert.equal(run("filtered({...defaultScope(),placeQuery:'shanghai',includeUnknown:true}).length"),6);
  assert.equal(run("filtered({...defaultScope(),placeQuery:'hangzhou',favorite:'only'}).length"),2);
 });
 test(lang+' frequent place counts exclude protected photos',()=>{
  assert.equal(run("placeSuggestions(defaultScope())[0].count"),6);
  run("protectPhoto('p1')");
  assert.equal(run("placeSuggestions(defaultScope())[0].count"),5);
 });
 test(lang+' text place picker clears and never renders coordinate controls',()=>{
  b.click('choose-mode',{mode:'swipe'});b.click('toggle-location');
  assert.match(b.els.app.innerHTML,/scope-place-query/);
  assert.doesNotMatch(b.els.app.innerHTML,/scope-lat|scope-lon|scope-radius/);
  b.click('place-preset',{place:'shanghai'});
  assert.equal(run('filtered(draft).length'),3);
  b.click('location-clear');assert.equal(run('filtered(draft).length'),run('available().length'));
  if(lang==='en')assert.doesNotMatch(b.els.app.innerHTML,/[\u3400-\u9fff]/);
 });
}
console.log(`${checks} total checks passed`);
