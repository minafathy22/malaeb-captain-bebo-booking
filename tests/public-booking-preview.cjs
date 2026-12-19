/* Isolated end-to-end regression. No live network, no database writes. Run:
   node tests/public-booking-preview.cjs (requires Playwright and Chromium).
   The live-host code path runs against an in-browser fake Supabase client. */
const {chromium}=require('playwright');
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const html=fs.readFileSync(path.resolve(__dirname,'../index.html'),'utf8');
const sdkMock=`
window.mock={calls:[],events:[],submissions:[],interests:[],venueDelay:{},dateDelay:{},failCount:0,submitError:null,noVenues:false};
const pitches=[{id:'rey',name:'ملعب الري',address:'ملعب الري بالمظلات',map_url:'https://maps.example.com/rey'},{id:'shobra_big',name:'شبرا القومية الكبير',address:'ملعب شبرا القومية',map_url:'https://maps.example.com/big'},{id:'shobra_small',name:'شبرا القومية الصغير',address:'ملعب شبرا القومية',map_url:'https://maps.example.com/small'}];
const prices={rey:300,shobra_big:350,shobra_small:200};
window.supabase={createClient:()=>({rpc:async(name,args)=>{
 const m=window.mock;m.calls.push({name,args});const v=args.p_venue,d=args.p_date;
 if(name==='pitch_public_event'){m.events.push(args);return {data:null,error:null}}
 if(name==='pitch_public_booking_config'){
  await new Promise(r=>setTimeout(r,m.venueDelay[v]||0));return {data:{venues:m.noVenues?[]:pitches,selected_venue:pitches.find(p=>p.id===v)||null,sponsors:[],horizon_days:14},error:null}
 }
 if(name==='pitch_public_availability'){
  await new Promise(r=>setTimeout(r,(m.venueDelay[v]||0)+(m.dateDelay[d]||0)));
  if(m.failCount>0){m.failCount--;return {data:null,error:{message:'MOCK_FAILURE'}}}
  const now=new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Cairo',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
  const upper=new Date(now+'T12:00:00');upper.setDate(upper.getDate()+14);
  const max=upper.getFullYear()+'-'+String(upper.getMonth()+1).padStart(2,'0')+'-'+String(upper.getDate()).padStart(2,'0');
  if(d<now||d>max)return {data:null,error:{message:'DATE_OUT_OF_RANGE'}};
  return {data:{venue:v,date:d,slots:Array.from({length:24},(_,hour)=>({hour,price:prices[v],available:!(v==='rey'&&hour===22)}))},error:null}
 }
 if(name==='pitch_public_submit_booking'){m.submissions.push(args);if(m.submitError)return {data:null,error:{message:m.submitError}};return {data:{id:'TEST-ONLY',price:prices[v]*args.p_span},error:null}}
 if(name==='pitch_public_capture_interest'){m.interests.push(args);return {data:{id:'TEST-ONLY'},error:null}}
 return {data:null,error:{message:'BAD_TEST_RPC'}}
}})};
`;
let pass=0;
const checked=(label)=>{pass++;console.log('PASS',label)};
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH||'/usr/bin/chromium',headless:true,args:['--no-sandbox']});
 const errors=[];
 async function setup({width=390,time='2026-12-19T10:00:00Z',demo=false,init}={}){
  const context=await browser.newContext({viewport:{width,height:844},timezoneId:'America/Los_Angeles',serviceWorkers:'block'});
  await context.addInitScript(({time})=>{const Real=Date,ms=Real.parse(time);window.Date=class extends Real{constructor(...xs){super(...(xs.length?xs:[ms]))}static now(){return ms}}},{time});
  const page=await context.newPage();page.on('pageerror',e=>errors.push(e.message));page.on('dialog',d=>d.dismiss());
  await page.route('**/*',async route=>{const u=route.request().url();if(u.includes('cdn.jsdelivr.net/npm/@supabase/supabase-js'))return route.fulfill({contentType:'application/javascript',body:sdkMock+(init||'')});
    if(route.request().isNavigationRequest())return route.fulfill({contentType:'text/html',body:html});
    return route.fulfill({status:200,body:''});
  });
  const target=demo?'http://localhost:8765/index.html':'https://publicbooking.vercel.app/';
  await page.goto(target,{waitUntil:'domcontentloaded'});return {page,context}
 }
 async function ready(page){await page.locator('.slot').first().waitFor({timeout:6000})}
 async function select(page,h){await page.locator('.slot[data-h="'+h+'"]').click()}
 async function waitForSlots(page,v,d){await page.waitForFunction(({v,d})=>venue===v&&slots.length&&ymd(date)===d&&slots.every(x=>x.price==={rey:300,shobra_big:350,shobra_small:200}[v]),{v,d},{timeout:6000})}
 const a=await setup();let p=a.page;await ready(p);
 let calls=await p.evaluate(()=>mock.calls);
 assert.equal(calls[0].name,'pitch_public_event');assert.equal(calls[0].args.p_event_type,'page_entry');
 assert.equal(calls[0].args.p_venue,null);assert.equal(await p.evaluate(()=>mock.events.filter(e=>e.p_event_type==='page_view').length),1);assert.equal(await p.evaluate(()=>mock.events.find(e=>e.p_event_type==='page_view').p_venue),'rey');assert.ok(await p.evaluate(()=>mock.events.some(e=>e.p_event_type==='page_ready')));
 assert.equal(await p.locator('[data-v]').count(),3);assert.equal(await p.locator('#rememberConsent').isChecked(),false);
 checked('Entry event precedes config; ready separate; all 3 venues only; consent off by default');
 // Venue response race: stale config AND stale slots must be discarded
 await p.evaluate(()=>{mock.venueDelay.shobra_big=300;mock.venueDelay.shobra_small=10});
 await p.locator('[data-v=shobra_big]').click();await p.locator('[data-v=shobra_small]').click();
 await waitForSlots(p,'shobra_small','2026-12-19');await p.waitForTimeout(350);
 assert.equal(await p.evaluate(()=>selectedVenueInfo.id),'shobra_small');assert.equal(await p.evaluate(()=>slots.every(x=>x.price===200)),true);
 checked('Rapid venue changes reject out-of-order config and availability');
 // Date response race
 await p.evaluate(()=>{mock.dateDelay['2026-12-20']=250;mock.dateDelay['2026-12-21']=250});
 await p.locator('[data-date="2026-12-20"]').click();await p.locator('[data-date="2026-12-22"]').click();
 await waitForSlots(p,'shobra_small','2026-12-22');await p.waitForTimeout(400);
 assert.equal(await p.evaluate(()=>slots[0].calendar_date),'2026-12-22');
 checked('Rapid date changes ignore older response');
 await p.locator('[data-v=rey]').click();await waitForSlots(p,'rey','2026-12-22');
 await select(p,22);await p.getByText('شوف نفس الميعاد في ملاعبنا التانية').click();
 await p.locator('.other-venue-results button').first().waitFor();
 await p.locator('.other-venue-results button').filter({hasText:'الكبير'}).click();
 await p.waitForFunction(()=>venue==='shobra_big'&&selected===22);
 assert.equal(await p.evaluate(()=>mock.events.some(e=>e.p_event_type==='alternative_selected')),true);
 checked('Booked slot offers exact-hour alternatives in public venues and revalidates selected slot');
 // After-midnight with 2 hours: actual calendar day, not operating day
 await select(p,25);await p.locator('#duration').selectOption('2');
 assert.ok((await p.locator('#summary').textContent()).includes('23'));
 assert.ok((await p.locator('#dockPrice').textContent()).includes('700'));
 assert.ok((await p.locator('.wa-float').getAttribute('href')).includes('2026-12-23'));
 await p.locator('#submit').click();assert.equal(await p.locator('#nameError').isVisible(),true);assert.equal(await p.locator('#phoneError').isVisible(),true);
 assert.equal(await p.evaluate(()=>mock.submissions.length),0);checked('Inline field validation prevents invalid requests');
 await p.locator('#name').fill('TEST ONLY');await p.locator('#phone').fill('٠١٠٠٠٠٠٠٠٠٠');assert.equal(await p.locator('#phone').inputValue(),'01000000000');
 await p.locator('#submit').click();await p.locator('.success').waitFor();
 let sub=await p.evaluate(()=>mock.submissions[0]);assert.equal(sub.p_date,'2026-12-23');assert.equal(sub.p_hour,1);assert.equal(sub.p_venue,'shobra_big');assert.equal(sub.p_span,2);
 assert.equal(await p.evaluate(()=>mock.submissions.length),1);
 const submitted=await p.evaluate(()=>mock.events.find(e=>e.p_event_type==='booking_submitted'));assert.equal(submitted.p_hour,1);assert.equal(submitted.p_meta.calendar_date,'2026-12-23');
 assert.match(await p.locator('.success').textContent(),/في انتظار تأكيد الملعب/);
 checked('Multi-hour after-midnight request date/price and Arabic-digit normalization correct; request is not confirmation');
 await a.context.close();
 // last horizon calendar target, no invalid future call
 const b=await setup();p=b.page;await ready(p);await p.locator('[data-date="2027-01-02"]').click();await p.waitForFunction(()=>slots.length&&ymd(date)==='2027-01-02');
 assert.equal(await p.evaluate(()=>mock.calls.some(c=>c.name==='pitch_public_availability'&&c.args.p_date==='2027-01-03')),false);
 assert.ok(await p.locator('#availabilityNote').isVisible());checked('Last day of backend horizon does not request invalid next-day date');
 await b.context.close();
 const c=await setup({time:'2026-12-19T01:00:00Z'});p=c.page;await ready(p);
 assert.equal(await p.evaluate(()=>ymd(date)),'2026-12-18');assert.equal(await p.evaluate(()=>slots.every(s=>s.op_hour>=24&&s.calendar_date==='2026-12-19')),true);
 assert.equal(await p.evaluate(()=>mock.calls.some(c=>c.name==='pitch_public_availability'&&c.args.p_date==='2026-12-18')),false);
 checked('Cairo 06:00 boundary works even in a non-Cairo browser timezone');await c.context.close();
 const d=await setup({init:"window.mock.failCount=1;"});p=d.page;await p.getByText('حاول تاني',{exact:true}).waitFor();
 assert.equal(await p.evaluate(()=>slots.length),0);assert.equal(await p.evaluate(()=>mock.events.some(e=>e.p_event_type==='availability_error')),true);
 await p.getByText('حاول تاني',{exact:true}).click();await ready(p);assert.equal(await p.evaluate(()=>mock.events.some(e=>e.p_event_type==='page_ready')),true);
 checked('Failed availability shows retry, leaves no stale selectable slots, recovers');await d.context.close();
 const e=await setup({init:"window.mock.noVenues=true;"});p=e.page;await p.getByText('الحجز الأونلاين غير متاح حالياً').waitFor();assert.equal(await p.locator('.slot').count(),0);assert.equal(await p.evaluate(()=>mock.calls.some(c=>c.name==='pitch_public_availability')),false);
 checked('No publicly enabled venues: no fallback/effective exposure');await e.context.close();
 const f=await setup();p=f.page;await ready(p);await select(p,20);await p.locator('#name').fill('TEST ONLY');await p.locator('#phone').fill('01000000000');await p.evaluate(()=>{mock.submitError='NETWORK_TIMEOUT'});
 await p.locator('#submit').click();await p.getByText('مش قادرين نتأكد إن الطلب وصل.',{exact:false}).waitFor();await p.locator('#submit').click();assert.equal(await p.evaluate(()=>mock.submissions.length),1);
 assert.ok(await p.evaluate(()=>mock.events.some(e=>e.p_event_type==='booking_result_unknown')));
 checked('Ambiguous network response retains duplicate guard; no second submit');await f.context.close();
 const g=await setup();p=g.page;await ready(p);await select(p,20);await p.locator('#name').fill('TEST ONLY');await p.locator('#phone').fill('01000000000');await p.evaluate(()=>{mock.submitError='SLOT_TAKEN'});
 await p.locator('#submit').click();await p.getByText('الميعاد اتحجز حالًا.',{exact:false}).waitFor();assert.equal(await p.locator('#form').isVisible(),false);
 checked('Slot-lost response reloads availability and clears form');await g.context.close();
 // Real preview host: isolated demo, no actual Supabase client calls
 for(const width of [320,375,390,430]){
  const x=await setup({width,demo:true});p=x.page;await ready(p);assert.equal(await p.locator('#previewNotice').isVisible(),true);
  assert.equal(await p.evaluate(()=>mock.calls.length),0);
  await select(p,21);assert.equal(await p.locator('#bookingDock').isVisible(),true);
  assert.ok(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  const rects=await p.evaluate(()=>{const dock=document.querySelector('#bookingDock').getBoundingClientRect();const wa=document.querySelector('.wa-float').getBoundingClientRect();return {dock,wa}});
  assert.ok(rects.wa.bottom<=rects.dock.top+1,'floating WhatsApp overlaps dock '+width);
  if(width===390){await p.screenshot({path:'/tmp/mal3ab-preview-mobile.png',fullPage:false});await p.locator('#name').fill('TEST ONLY');await p.locator('#phone').fill('01000000000');await p.locator('#submit').click();await p.getByText('تم إرسال طلب تجريبي').waitFor();assert.equal(await p.evaluate(()=>mock.calls.length),0)}
  checked('Demo preview isolated; layout/dock at '+width+'px');await x.context.close();
 }
 assert.deepEqual(errors,[]);
 const sql=fs.readFileSync(path.resolve(__dirname,'../database/public-booking-event-allowlist.sql'),'utf8');
 const allow=sql.match(/p_event_type not in \(([^)]+)\)/)[1];
 const used=[...html.matchAll(/\bev\('([^']+)'/g)].map(x=>x[1]);for(const t of new Set(used))assert.ok(allow.includes("'"+t+"'"),'missing allowlisted '+t);
 checked('Every explicit event emitter is covered by staged SQL allowlist');
 console.log('TOTAL:',pass,'passed; ZERO real network/API writes; no uncaught JS errors');await browser.close()
})().catch(e=>{console.error(e);process.exit(1)});
