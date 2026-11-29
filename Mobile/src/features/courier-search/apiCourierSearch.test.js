import test from 'node:test'
import assert from 'node:assert/strict'
import { createHttpClient } from '../../api/httpClient.js'
import { createAuthSession } from '../../api/authService.js'
import { createApiCourierSearchRepository } from './services/apiCourierSearchRepository.js'
import { buildCriteria, initialManualFilters } from './searchModel.js'
import { filterCouriers } from './searchPredicates.js'
import { sortCouriers } from './searchSort.js'

const json = (data, status = 200) => new Response(JSON.stringify(data), { status, headers: { 'Content-Type':'application/json' } })
const dto = (id, patch = {}) => ({ delivererIntentId:id, startLatitude:50.45, startLongitude:30.52, endLatitude:49.84, endLongitude:24.03, departureTimeAtUtc:'2026-12-01T08:00:00Z', availableMaxWeight:null, availableMaxLength:null, availableMaxDepth:null, availableMaxHeight:null, minRewardReceived:null, maxRewardReceived:null, ...patch })
const page = (items, number = 1, hasMore = false, pageSize = 2) => ({ items, page:number, pageSize, hasMore })
const manual = patch => buildCriteria(null, { ...initialManualFilters(), ...patch }, {mode:'manual',ownerId:'local-account'})
const makeClient = options => createHttpClient({baseUrl:'http://localhost:8080',getToken:()=> 'test-token',...options})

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

test('all API pages are loaded using only page/pageSize, then globally filtered and sorted', async () => {
  const paths=[],progress=[]
  const pages=[page([dto(1,{minRewardReceived:700}),dto(2,{availableMaxWeight:1})],1,true),page([dto(3,{minRewardReceived:400}),dto(4,{minRewardReceived:250})],2,false)]
  const repo=createApiCourierSearchRepository({request:async path=>{paths.push(path);return pages.shift()}},{pageSize:2})
  const criteria=manual({weight:'2.5',maxPrice:'500'})
  const data=await repo.getAll({criteria,onProgress:value=>progress.push(value)})
  assert.equal(data.complete,true)
  assert.equal(data.items.length,4)
  assert.deepEqual(paths,['/api/deliverer/orders/search?page=1&pageSize=2','/api/deliverer/orders/search?page=2&pageSize=2'])
  assert.deepEqual(sortCouriers(filterCouriers(data.items,criteria),'price-asc').map(x=>x.id),['4','3'])
  assert.deepEqual(progress,[{pages:1,loaded:2},{pages:2,loaded:4}])
})

test('duplicate IDs are deduplicated without claiming a repeated page is complete', async () => {
  let calls=0
  const repo=createApiCourierSearchRepository({request:async()=>++calls===1?page([dto(1),dto(2)],1,true):page([dto(2),dto(3)],2,false)},{pageSize:2})
  assert.deepEqual((await repo.getAll()).items.map(x=>x.id),['1','2','3'])
  calls=0
  const looping=createApiCourierSearchRepository({request:async()=>page([dto(1)],++calls,true)},{pageSize:2})
  await assert.rejects(looping.getAll(),{code:'INCOMPLETE'})
})

test('later page failure, cap, malformed pagination never return partial results or false empty', async () => {
  let calls=0
  const lateFailure=createApiCourierSearchRepository({request:async()=>{if(++calls===1)return page([dto(1)],1,true);throw new Error('offline')}},{pageSize:2})
  await assert.rejects(lateFailure.getAll(),/offline/)
  const capped=createApiCourierSearchRepository({request:async()=>page([dto(1)],1,true)},{pageSize:2,maxPages:1})
  await assert.rejects(capped.getAll(),{code:'INCOMPLETE'})
  for(const invalid of [page([],1,true),page([],2),page([],1,false,20),{...page([]),hasMore:'false'},page([dto(1),dto(2),dto(3)]),page([dto(1,{startLatitude:999})]),page([dto('unsafe-id')])]) {
    await assert.rejects(createApiCourierSearchRepository({request:async()=>invalid},{pageSize:2}).getAll(),{code:'CONTRACT'})
  }
})

test('empty final page is genuine empty; abort stops loading further pages', async () => {
  const empty=await createApiCourierSearchRepository({request:async()=>page([])},{pageSize:2}).getAll()
  assert.deepEqual(empty,{items:[],complete:true})
  let calls=0
  const controller=new AbortController()
  const repo=createApiCourierSearchRepository({request:async()=>{calls++;return page([dto(1)],1,true)}},{pageSize:2})
  await assert.rejects(repo.getAll({signal:controller.signal,onProgress:()=>controller.abort()}),{name:'AbortError'})
  assert.equal(calls,1)
})

test('text route matching is explicitly unavailable rather than silently dropping all API offers', async () => {
  let called=false
  const repo=createApiCourierSearchRepository({request:async()=>{called=true;return page([])}},{pageSize:2})
  for(const criteria of [manual({routeFrom:'Київ'}),manual({routeTo:'Львів'}),{...manual(),route:{from:'київ',to:'львів'}}]) await assert.rejects(repo.getAll({criteria}),{code:'ROUTE_UNAVAILABLE'})
  assert.equal(called,false)
})
