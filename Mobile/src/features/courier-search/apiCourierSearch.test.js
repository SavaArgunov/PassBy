import test from 'node:test'
import assert from 'node:assert/strict'
import { createHttpClient } from '../../api/httpClient.js'
import { createAuthSession } from '../../api/authService.js'
import { createApiCourierSearchRepository } from './services/apiCourierSearchRepository.js'
import { buildCriteria, initialManualFilters, initialFilters, ownOrderContext } from './searchModel.js'
import { buildServerSearch } from './serverSearchQuery.js'
import { createSearchPager } from './searchPager.js'
import { createDemoRepository, DEMO_ORDERS, DEMO_OWNER } from './services/courierSearchRepository.js'

const json = (data, status = 200) => new Response(JSON.stringify(data), { status, headers: { 'Content-Type':'application/json' } })
const dto = (id, patch = {}) => ({ delivererIntentId:id, startLatitude:50.45, startLongitude:30.52, endLatitude:49.84, endLongitude:24.03, departureTimeAtUtc:'2026-12-01T08:00:00Z', availableMaxWeight:null, availableMaxLength:null, availableMaxDepth:null, availableMaxHeight:null, minRewardReceived:null, maxRewardReceived:null, ...patch })
const page = (items, number = 1, hasMore = false, pageSize = 2) => ({ items, page:number, pageSize, hasMore })
const manual = patch => buildCriteria(null, { ...initialManualFilters(), ...patch }, {mode:'manual',ownerId:'local-account'})
const makeClient = options => createHttpClient({baseUrl:'http://localhost:8080',getToken:()=> 'test-token',...options})
const serverQuery = patch => buildServerSearch(null, {...initialManualFilters(),...patch}, {mode:'manual'})

test('HTTP client uses configurable base path and bearer, omits browser credentials', async () => {
  let received
  const client=makeClient({baseUrl:'http://localhost:8080/backend/',fetchImpl:async (url, options)=>{received={url:String(url),options};return json({ok:true})}})
  assert.deepEqual(await client.request('/api/example?page=2'),{ok:true})
  assert.equal(received.url,'http://localhost:8080/backend/api/example?page=2')
  assert.equal(received.options.headers.Authorization,'Bearer test-token')
  assert.equal(received.options.credentials,'omit')
  assert.equal(received.options.redirect,'error')
  for (const path of ['//outside.test/api','/https://outside.test/api','/\\outside.test/api','/../api/example']) await assert.rejects(client.request(path))
})

test('login sends actual documented password body, no authorization, returns no secret in identity', async () => {
  let request, time=1000
  const session=createAuthSession({now:()=>time})
  const client=makeClient({getToken:()=>session.getToken(),fetchImpl:async (url,options)=>{request={url:String(url),options};return json({accessToken:'test-token',expiresIn:900,refreshToken:''})}})
  const identity=await session.login(client,' Person@Example.test ','test-only-password')
  assert.deepEqual(identity,{email:'person@example.test'})
  assert.equal(request.url,'http://localhost:8080/api/auth/login')
  assert.equal(request.options.method,'POST')
  assert.deepEqual(JSON.parse(request.options.body),{emailAddress:'person@example.test',password:'test-only-password'})
  assert.equal(request.options.headers.Authorization,undefined)
  assert.equal(session.getToken(),'test-token')
  time+=900000
  assert.equal(session.getToken(),null)
})

test('missing credentials never send an authenticated request', async () => {
  let called=false
  const client=makeClient({getToken:()=>null,fetchImpl:async ()=>{called=true;return json({})}})
  await assert.rejects(client.request('/api/example'),{status:401,code:'UNAUTHORIZED'})
  assert.equal(called,false)
})

test('401 invalidates matching session, 403 preserves it; server body never reaches displayed error', async () => {
  for (const status of [401,403,500]) {
    let cleared=null
    const client=makeClient({onUnauthorized:token=>{cleared=token},fetchImpl:async()=>json({message:'private-server-detail'},status)})
    await assert.rejects(client.request('/api/example'),error=>error.status===status && !error.message.includes('private-server-detail'))
    assert.equal(cleared,status===401?'test-token':null)
  }
  const session=createAuthSession()
  const loginClient=makeClient({fetchImpl:async()=>json({accessToken:'new-token',expiresIn:900})})
  await session.login(loginClient,'a@example.test','test')
  session.clear('old-token')
  assert.equal(session.getToken(),'new-token')
  session.clear()
  assert.equal(session.getToken(),null)
})

test('rejected and malformed logins do not establish a session', async () => {
  for(const response of [json({},401),json({},403),json({accessToken:'',expiresIn:900}),json({accessToken:'test',expiresIn:0})]) {
    const session=createAuthSession()
    await assert.rejects(session.login(makeClient({fetchImpl:async()=>response}),'a@example.test','test'))
    assert.equal(session.getToken(),null)
  }
  const session=createAuthSession()
  await session.login(makeClient({fetchImpl:async()=>json({accessToken:'previous-account-token',expiresIn:900})}),'a@example.test','test')
  await assert.rejects(session.login(makeClient({fetchImpl:async()=>json({},401)}),'b@example.test','test'))
  assert.equal(session.getToken(),null)
})

test('network errors, invalid JSON, timeout and caller cancellation remain distinct', async () => {
  await assert.rejects(makeClient({fetchImpl:async()=>{throw new TypeError('sensitive internal detail')}}).request('/api/test'),{code:'NETWORK'})
  await assert.rejects(makeClient({fetchImpl:async()=>new Response('<html>bad</html>')}).request('/api/test'),{code:'CONTRACT'})
  const hanging=async (_url,{signal})=>new Promise((_,reject)=>signal.addEventListener('abort',()=>reject(new DOMException('abort','AbortError')),{once:true}))
  await assert.rejects(makeClient({fetchImpl:hanging,timeoutMs:5}).request('/api/test'),{code:'TIMEOUT'})
  const slowBody=async (_url,{signal})=>({ok:true,status:200,json:()=>new Promise((_,reject)=>signal.addEventListener('abort',()=>reject(new DOMException('abort','AbortError')),{once:true}))})
  await assert.rejects(makeClient({fetchImpl:slowBody,timeoutMs:5}).request('/api/test'),{code:'TIMEOUT'})
  const controller=new AbortController()
  const request=makeClient({fetchImpl:hanging}).request('/api/test',{signal:controller.signal})
  controller.abort()
  await assert.rejects(request,{name:'AbortError'})
})

test('cancelled login cannot install a late token even when transport ignores abort', async () => {
  const session=createAuthSession(), controller=new AbortController()
  const client={request:async()=>{controller.abort();return {accessToken:'late-token',expiresIn:900}}}
  await assert.rejects(session.login(client,'a@example.test','test',{signal:controller.signal}),{name:'AbortError'})
  assert.equal(session.getToken(),null)
})

test('server query omits blank criteria/default sorting, never sends route or account identifiers', async () => {
  const query=serverQuery({routeFrom:'Київ',routeTo:'Львів',minPrice:' ',weight:''})
  assert.deepEqual(query,{})
  let path
  const repo=createApiCourierSearchRepository({request:async value=>{path=value;return page([],1,false,20)}})
  await repo.getPage({query:{...query,routeFrom:'Київ',userId:42,sortBy:''}})
  assert.equal(path,'/api/deliverer/orders/search?page=1&pageSize=20')
})

test('query maps every supported filter and exact server sort values', () => {
  const query=serverQuery({weight:'2,5',length:'40',depth:'30',height:'10',minPrice:'0',maxPrice:'450.00',timeMode:'interval',fromTime:'2026-12-01T10:00',toTime:'2026-12-02T12:00',sort:'price-asc'})
  assert.deepEqual(query,{weight:'2.5',length:'40',depth:'30',height:'10',minReward:'0',maxReward:'450',departureFrom:new Date(2026,11,1,10).toISOString(),departureTo:new Date(2026,11,2,12).toISOString(),sortBy:'rewardAsc'})
  assert.equal(serverQuery({sort:'price-desc'}).sortBy,'rewardDesc')
  assert.equal(serverQuery({sort:'departure'}).sortBy,'departureSoonest')
  for(const sort of ['',null,'unknown','rewardAsc']) assert.throws(()=>serverQuery({sort}))
})

test('decimal query validation matches precision/ranges, accepts trailing zeroes, preserves largest price exactly', () => {
  assert.equal(serverQuery({weight:'999999999.9990000'}).weight,'999999999.999')
  assert.equal(serverQuery({minPrice:'9999999999999999.99000'}).minReward,'9999999999999999.99')
  assert.equal(serverQuery({maxPrice:'0001.00000'}).maxReward,'1')
  for(const key of ['weight','length','depth','height']) {
    assert.equal(serverQuery({[key]:'1.0000'})[key],'1')
    for(const value of ['0','-1','0.0001','1000000000','1.0001','bad','Infinity']) assert.throws(()=>serverQuery({[key]:value}))
  }
  for(const value of ['-1','1.001','10000000000000000','9999999999999999.991']) assert.throws(()=>serverQuery({minPrice:value}))
  assert.throws(()=>serverQuery({minPrice:'1.01',maxPrice:'1'}))
})

test('day search includes the whole local day to 100ns, including DST; blank time is omitted', () => {
  const previous=process.env.TZ
  try {
    process.env.TZ='Europe/Kyiv'
    const query=serverQuery({timeMode:'day',day:'2026-03-29'})
    assert.equal(query.departureFrom,'2026-03-28T22:00:00.000Z')
    assert.equal(query.departureTo,'2026-03-29T20:59:59.9999999Z')
  } finally { if(previous===undefined) delete process.env.TZ; else process.env.TZ=previous }
  assert.deepEqual(serverQuery({timeMode:'day',day:''}),{})
  assert.deepEqual(serverQuery({timeMode:'interval',fromTime:'',toTime:''}),{})
  assert.throws(()=>serverQuery({timeMode:'day',day:'2026-02-30'}))
  assert.throws(()=>serverQuery({timeMode:'interval',fromTime:'2026-12-02T12:00',toTime:'2026-12-01T12:00'}))
})

test('order mode inherits parcel axes and intersects budget without mutating local orders', () => {
  const before=JSON.stringify(DEMO_ORDERS)
  const context=ownOrderContext(DEMO_ORDERS.orders[0],DEMO_ORDERS.parcels,DEMO_OWNER,{server:true})
  assert.deepEqual(buildServerSearch(context,{...initialFilters(context),minPrice:'350',maxPrice:'900'}),{weight:'2.5',length:'40',depth:'30',height:'10',minReward:'350',maxReward:'450'})
  assert.throws(()=>buildServerSearch(context,{...initialFilters(context),minPrice:'600',maxPrice:'800'}))
  assert.throws(()=>buildServerSearch(null,initialFilters()))
  assert.equal(JSON.stringify(DEMO_ORDERS),before)
  const huge=ownOrderContext({...DEMO_ORDERS.orders[0],minPrice:'9999999999999999.99',maxPrice:''},DEMO_ORDERS.parcels,DEMO_OWNER,{server:true})
  assert.equal(buildServerSearch(huge,initialFilters(huge)).minReward,'9999999999999999.99')
})

test('one API action loads one requested page with encoded ISO zone and no prefetch', async () => {
  const paths=[]
  const repo=createApiCourierSearchRepository({request:async path=>{paths.push(path);return page([dto(3),dto(1)],2,true)}},{pageSize:2})
  const data=await repo.getPage({query:{weight:'2.5',departureFrom:'2026-12-01T12:00:00+02:00',sortBy:'rewardDesc'},page:2})
  assert.equal(paths.length,1)
  const url=new URL(paths[0],'http://localhost')
  assert.deepEqual([...url.searchParams.keys()],['departureFrom','weight','sortBy','page','pageSize'])
  assert.ok(paths[0].includes('%2B02%3A00'))
  assert.deepEqual(data.items.map(x=>x.id),['3','1'])
  assert.equal(data.hasMore,true)
  assert.equal(data.page,2)
})

test('pagination contract errors/invalid DTO never masquerade as empty results', async () => {
  for(const invalid of [page([],1,true),page([],2),page([],1,false,20),{...page([]),hasMore:'false'},page([dto(1),dto(2),dto(3)]),page([dto(1,{startLatitude:999})]),page([dto('unsafe-id')])]) {
    await assert.rejects(createApiCourierSearchRepository({request:async()=>invalid},{pageSize:2}).getPage(),{code:'CONTRACT'})
  }
  for(const pageSize of [0,101,1.5]) assert.throws(()=>createApiCourierSearchRepository({}, {pageSize}))
  for(const number of [0,1000001,1.5]) await assert.rejects(createApiCourierSearchRepository({}).getPage({page:number}))
})

test('server results retain server order and membership, load more only while hasMore', async () => {
  const paths=[]
  const repo=createApiCourierSearchRepository({request:async path=>{
    paths.push(path)
    return paths.length===1?page([dto(3,{availableMaxWeight:1,minRewardReceived:700}),dto(1,{minRewardReceived:100})],1,true):page([dto(1),dto(2)],2,false)
  }},{pageSize:2})
  let state
  const pager=createSearchPager(repo,value=>{state=value})
  await pager.search(serverQuery({weight:'5',maxPrice:'500',sort:'price-asc'}))
  // Deliberately incompatible/out-of-order fixture: the client must trust the server.
  assert.deepEqual(state.items.map(x=>x.id),['3','1'])
  assert.equal(paths.length,1)
  await pager.loadMore()
  assert.deepEqual(state.items.map(x=>x.id),['3','1','2'])
  assert.equal(state.page,2)
  assert.equal(state.hasMore,false)
  assert.equal(state.total,undefined)
  await pager.loadMore()
  assert.equal(paths.length,2)
})

test('reset/new criteria and sorting restart at page 1 and discard old records', async () => {
  const calls=[]
  let state
  const pager=createSearchPager({getPage:async request=>{calls.push(request);return {items:[{id:String(calls.length)}],page:request.page,hasMore:true}}},value=>{state=value})
  await pager.search(serverQuery({weight:'1'}))
  await pager.loadMore()
  pager.reset()
  assert.equal(state.page,0)
  assert.equal(state.status,'idle')
  assert.deepEqual(state.items,[])
  await pager.search(serverQuery({weight:'2',sort:'price-desc'}))
  assert.deepEqual(calls.map(x=>x.page),[1,2,1])
  assert.equal(calls[2].query.sortBy,'rewardDesc')
  assert.equal(calls[2].query.weight,'2')
  assert.deepEqual(state.items.map(x=>x.id),['3'])
})

test('late responses and concurrent load-more clicks cannot duplicate pages or resurrect reset results', async () => {
  let resolveOld,resolveMore,state,calls=0
  const pager=createSearchPager({getPage:async request=>{
    calls++
    if(calls===1) return new Promise(resolve=>{resolveOld=resolve})
    if(request.page===2) return new Promise(resolve=>{resolveMore=resolve})
    return {items:[{id:'new'}],page:1,hasMore:true}
  }},value=>{state=value})
  const old=pager.search({weight:'1'})
  await pager.search({weight:'2'})
  resolveOld({items:[{id:'old'}],page:1,hasMore:false})
  await old
  assert.deepEqual(state.items.map(x=>x.id),['new'])
  const more=pager.loadMore()
  await pager.loadMore()
  assert.equal(calls,3)
  pager.reset()
  resolveMore({items:[{id:'late-more'}],page:2,hasMore:false})
  await more
  assert.deepEqual(state.items,[])
  assert.equal(state.page,0)
})

test('later-page errors keep loaded items and retry the same page; empty last page terminates normally', async () => {
  let state,fail=true
  const numbers=[]
  const pager=createSearchPager({getPage:async ({page})=>{
    numbers.push(page)
    if(page===1) return {items:[{id:'one'}],page,hasMore:true}
    if(fail) throw new Error('offline')
    return {items:[],page,hasMore:false}
  }},value=>{state=value})
  await pager.search({})
  await pager.loadMore()
  assert.equal(state.moreError,true)
  assert.equal(state.page,1)
  assert.deepEqual(state.items,[{id:'one'}])
  fail=false
  await pager.loadMore()
  assert.deepEqual(numbers,[1,2,2])
  assert.equal(state.status,'success')
  assert.equal(state.hasMore,false)
  const empty=createSearchPager({getPage:async()=>({items:[],page:1,hasMore:false})},value=>{state=value})
  await empty.search({})
  assert.equal(state.status,'empty')
})

test('ValidationProblemDetails is case-insensitive by field, independent of unstable messages/title', async () => {
  const client=makeClient({fetchImpl:async()=>json({title:'unstable',traceId:'not-ui',errors:{Weight:['server text'],'filters.MINREWARD':['different text'],DepartureFrom:['date error']}},400)})
  await assert.rejects(client.request('/api/test'),error=>error.status===400 && error.code==='VALIDATION' && error.fieldErrors.weight && error.fieldErrors.minreward && error.fieldErrors.departurefrom && !error.message.includes('server text'))
  const fallback=makeClient({fetchImpl:async()=>new Response('not-json',{status:400})})
  await assert.rejects(fallback.request('/api/test'),{status:400,code:'VALIDATION'})
})

test('demo retains both order/manual filtering, sorting, and its own pagination without HTTP', async () => {
  const repository=createDemoRepository({delay:0})
  const context=ownOrderContext(DEMO_ORDERS.orders[0],DEMO_ORDERS.parcels,DEMO_OWNER)
  const query={criteria:buildCriteria(context,initialFilters(context)),sort:'price-desc'}
  const first=await repository.getPage({query})
  assert.equal(first.total,13)
  assert.equal(first.items.length,6)
  assert.equal(first.items[0].id,'01')
  const second=await repository.getPage({query,page:2})
  assert.equal(second.items.length,6)
  assert.equal(second.hasMore,true)
  const manualQuery={criteria:buildCriteria(null,initialManualFilters(),{mode:'manual',ownerId:DEMO_OWNER}),sort:'default'}
  assert.equal((await repository.getPage({query:manualQuery})).total,20)
  assert.deepEqual((await repository.getPage({query,scenario:'empty'})).items,[])
  await assert.rejects(repository.getPage({query,scenario:'error'}),{code:'NETWORK'})
})

test('wire parser preserves full decimal(18,2) response money without rounding cents', async () => {
  const response='{"items":[{"delivererIntentId":1,"startLatitude":50.45,"startLongitude":30.52,"endLatitude":49.84,"endLongitude":24.03,"departureTimeAtUtc":"2026-12-01T08:00:00.1234567Z","availableMaxWeight":null,"minRewardReceived":9999999999999999.98,"maxRewardReceived":9999999999999999.99}],"page":1,"pageSize":20,"hasMore":false}'
  const repo=createApiCourierSearchRepository(makeClient({fetchImpl:async()=>new Response(response)}))
  const result=await repo.getPage()
  assert.equal(result.items[0].reward.min,'9999999999999999.98')
  assert.equal(result.items[0].reward.max,'9999999999999999.99')
  assert.equal(result.items[0].coordinates.from.latitude,50.45)
  assert.equal(result.page,1)
  const invalid=createApiCourierSearchRepository(makeClient({fetchImpl:async()=>new Response('{"items":[')}))
  await assert.rejects(invalid.getPage(),{code:'CONTRACT'})
})

test('BIGINT identifiers retain their full range and ancient valid dates do not acquire 1900', async () => {
  const response='{"items":[{"delivererIntentId":9223372036854775807,"startLatitude":0,"startLongitude":0,"endLatitude":0,"endLongitude":0,"departureTimeAtUtc":"0001-01-01T00:00:00Z","availableMaxWeight":null,"minRewardReceived":0,"maxRewardReceived":null}],"page":1,"pageSize":20,"hasMore":false}'
  const data=await createApiCourierSearchRepository(makeClient({fetchImpl:async()=>new Response(response)})).getPage()
  assert.equal(data.items[0].id,'9223372036854775807')
  assert.equal(data.items[0].reward.min,'0')
  const query=serverQuery({timeMode:'interval',fromTime:'0099-12-01T08:00'})
  assert.ok(query.departureFrom.startsWith('0099-'))
  assert.throws(()=>serverQuery({timeMode:'interval',fromTime:'0000-12-01T08:00'}))
})
