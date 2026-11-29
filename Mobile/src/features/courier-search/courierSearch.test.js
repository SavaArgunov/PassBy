import test from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { buildCriteria, formatMoney, getEligibleContexts, initialFilters, initialManualFilters, normalizeApiCourier, normalizeLocalCourier, normalizePlace, optionalMoney, optionalNumber, ownOrderContext, parseLocalDateTime, parseUtcDateTime } from './searchModel.js'
import { capacityMatches, cityRouteMatches, filterCouriers, rangesOverlap, timeMatches } from './searchPredicates.js'
import { sortCouriers } from './searchSort.js'
import { createDemoRepository, DEMO_ORDERS, DEMO_OWNER, demoOffers } from './services/courierSearchRepository.js'
import { readLocalOrderData } from './services/localOrderReader.js'

const context = ownOrderContext(DEMO_ORDERS.orders[0], DEMO_ORDERS.parcels, DEMO_OWNER)
const criteria = () => buildCriteria(context, initialFilters(context))
const offer = (overrides = {}) => ({ id: 'a', ownerId: 'courier-a', isAvailable: true, route: context.route, capacity: { weight: 10, length: 80, depth: 50, height: 40 }, reward: { min: 30000, max: 50000 }, departureMs: 2000, ...overrides })

test('city strings normalize case, whitespace, city prefix and comma-separated addresses', () => {
  for (const text of ['Київ', '  КИЇВ ', 'м. Київ', 'М.Київ', 'місто Київ', 'Київ, вул. Хрещатик, 22']) assert.equal(normalizePlace(text), 'київ')
  assert.equal(normalizePlace('  Біла   Церква '), 'біла церква')
  assert.equal(normalizePlace(null), '')
})

test('route direction matters and no coordinate matching is invented', () => {
  assert.ok(cityRouteMatches(context.route, context.route))
  assert.equal(cityRouteMatches({ from: 'львів', to: 'київ' }, context.route), false)
  assert.equal(cityRouteMatches({ from: 'одеса', to: 'львів' }, context.route), false)
  assert.equal(cityRouteMatches(null, context.route), false)
})

test('absent numeric values never become zero; form strings and decimal commas normalize', () => {
  for (const empty of [null, undefined, '', '  ']) assert.equal(optionalNumber(empty), null)
  assert.equal(optionalNumber('2,5'), 2.5)
  assert.equal(optionalNumber('0'), 0)
  assert.equal(optionalMoney('0'), 0)
  assert.equal(optionalMoney('300.15'), 30015)
  assert.equal(optionalMoney('90071992547409.90'), 9007199254740990)
  assert.throws(() => optionalMoney('90071992547409.92'))
  assert.equal(formatMoney(45030), '450,30 грн')
  for (const invalid of ['bad', '-1', 'Infinity', '1e3', '3.1234']) assert.throws(() => optionalNumber(invalid))
  assert.throws(() => optionalNumber(0, { positive: true }))
  assert.throws(() => optionalMoney('300.001'))
})

test('weight below and equal to capacity fits, above does not', () => {
  for (const weight of [2, 2.5]) assert.ok(capacityMatches({ weight: 2.5 }, { weight }))
  assert.equal(capacityMatches({ weight: 2.5 }, { weight: 3 }), false)
})

for (const dimension of ['length', 'depth', 'height']) {
  test(`${dimension}: each dimension independently rejects excess and accepts equality`, () => {
    const parcel = { weight: 2.5, length: 40, depth: 30, height: 10 }
    assert.ok(capacityMatches({ ...parcel }, parcel))
    assert.equal(capacityMatches({ ...parcel, [dimension]: parcel[dimension] - 1 }, parcel), false)
  })
}

test('all dimensions AND weight apply, no volume-only or rotation substitution', () => {
  const parcel = { weight: 5, length: 40, depth: 30, height: 10 }
  assert.equal(capacityMatches({ weight: 10, length: 30, depth: 40, height: 10 }, parcel), false)
  assert.ok(capacityMatches({ weight: 5, length: 40, depth: 30, height: 10 }, parcel))
  assert.ok(capacityMatches({ weight: null, length: undefined, depth: 30, height: null }, parcel))
})

test('local model maps width to depth and empty capacity to null', () => {
  const normalized = normalizeLocalCourier({ id: 'c', role: 'courier', status: 'published', visibility: 'private', from: 'Київ', to: 'Львів', date: '', weight: '', length: undefined, width: '30', height: null, minPrice: '', maxPrice: '450' }, 'owner')
  assert.deepEqual(normalized.capacity, { weight: null, length: null, depth: 30, height: null })
  assert.equal(normalized.departureMs, null)
  assert.equal(normalized.isAvailable, false)
  assert.deepEqual(normalized.reward, { min: null, max: 45000 })
})

test('API mapping preserves null limits, UTC and coordinates without inventing city labels', () => {
  const normalized = normalizeApiCourier({ delivererIntentId: 11, startLatitude: 50.45, startLongitude: 30.52, endLatitude: 49.84, endLongitude: 24.03, departureTimeAtUtc: '2026-12-01T08:00:00Z', availableMaxWeight: null, availableMaxDepth: '30.000', minRewardReceived: 100, maxRewardReceived: null })
  assert.equal(normalized.id, '11')
  assert.equal(normalized.route, null)
  assert.equal(normalized.capacity.depth, 30)
  assert.equal(normalized.capacity.weight, null)
  assert.equal(normalized.departureMs, Date.parse('2026-12-01T08:00:00Z'))
})

test('overlapping reward intervals and included endpoints match, disjoint intervals do not', () => {
  const budget = { min: 30000, max: 45000 }
  assert.ok(rangesOverlap({ min: 40000, max: 70000 }, budget))
  assert.ok(rangesOverlap({ min: 45000, max: 70000 }, budget))
  assert.ok(rangesOverlap({ min: null, max: 30000 }, budget))
  assert.ok(rangesOverlap({ min: null, max: null }, budget))
  assert.equal(rangesOverlap({ min: 60000, max: 80000 }, budget), false)
  assert.equal(rangesOverlap({ min: 50000, max: 20000 }, budget), false)
})

test('additional budget narrows mandatory order budget; reversed ranges reject', () => {
  const filters = { ...initialFilters(context), minPrice: '100', maxPrice: '350' }
  assert.deepEqual(buildCriteria(context, filters).budget, { min: 30000, max: 35000 })
  assert.equal(filterCouriers([offer()], buildCriteria(context, { ...filters, minPrice: '500', maxPrice: '600' })).length, 0)
  assert.throws(() => buildCriteria(context, { ...filters, minPrice: '500', maxPrice: '300' }))
})

test('UTC offsets identify the same instant and UTC dates require a valid timezone', () => {
  assert.equal(parseUtcDateTime('2026-12-01T10:00:00+02:00'), parseUtcDateTime('2026-12-01T08:00:00Z'))
  for (const value of ['2026-12-01T08:00', 'invalid', '2026-02-30T08:00:00Z']) assert.throws(() => parseUtcDateTime(value))
  assert.equal(parseUtcDateTime(null), null)
  assert.throws(() => parseLocalDateTime('2026-02-30T08:00'))
  assert.throws(() => parseLocalDateTime('2026-12-01T24:00'))
})

test('datetime-local is converted in the device timezone, including a 23-hour DST day', () => {
  const moduleUrl = new URL('./searchModel.js', import.meta.url).href
  const script = `import {parseLocalDateTime,buildCriteria,initialFilters} from ${JSON.stringify(moduleUrl)}; console.log(parseLocalDateTime('2026-12-01T10:00'));`
  const run = timezone => Number(execFileSync(process.execPath, ['--input-type=module', '-e', script], { encoding: 'utf8', env: { ...process.env, TZ: timezone } }).trim())
  assert.equal(run('UTC') - run('Europe/Kyiv'), 2 * 3600000)
  const dstScript = `import {parseLocalDateTime} from ${JSON.stringify(moduleUrl)}; console.log(parseLocalDateTime('2026-03-30T00:00')-parseLocalDateTime('2026-03-29T00:00'));`
  assert.equal(Number(execFileSync(process.execPath, ['--input-type=module', '-e', dstScript], { encoding:'utf8', env: { ...process.env, TZ: 'Europe/Kyiv' } }).trim()), 23 * 3600000)
})

test('date filters are half-open, datetime intervals include endpoints and allow open boundaries', () => {
  const day = buildCriteria(context, { ...initialFilters(context), timeMode: 'day', day: '2026-12-01' })
  assert.ok(timeMatches(day.timeFrom, day))
  assert.ok(timeMatches(day.timeTo - 1, day))
  assert.equal(timeMatches(day.timeTo, day), false)
  assert.equal(timeMatches(null, day), false)
  const interval = buildCriteria(context, { ...initialFilters(context), timeMode:'interval',fromTime:'2026-12-01T08:00',toTime:'2026-12-01T10:00' })
  assert.ok(timeMatches(interval.timeTo, interval))
  assert.throws(() => buildCriteria(context, { ...initialFilters(context), timeMode:'interval' }))
  assert.throws(() => buildCriteria(context, { ...initialFilters(context), timeMode:'interval',fromTime:'2026-12-01T10:00',toTime:'2026-12-01T08:00' }))
  const open = buildCriteria(context, { ...initialFilters(context), timeMode:'interval',fromTime:'2026-12-01T08:00' })
  assert.equal(open.timeTo, null)
})

test('all filters combine with AND and mandatory availability/ownership cannot be disabled', () => {
  const good = offer()
  const candidates = [good, offer({id:'own',ownerId:DEMO_OWNER}),offer({id:'private',isAvailable:false}),offer({id:'price',reward:{min:60000,max:null}}),offer({id:'route',route:{from:'львів',to:'київ'}}),offer({id:'weight',capacity:{weight:1}})]
  assert.deepEqual(filterCouriers(candidates, criteria()).map(item=>item.id), ['a'])
  const timed = { ...criteria(), timeFrom:2001 }
  assert.equal(filterCouriers(candidates,timed).length,0)
})

test('disabled time filters ignore stale optional values', () => {
  const filtered = buildCriteria(context, { ...initialFilters(context), timeMode:'any', day:'invalid', fromTime:'invalid', toTime:'invalid' })
  assert.equal(filtered.timeFrom, null)
  assert.equal(filtered.timeTo, null)
  assert.ok(timeMatches(null, filtered))
})

test('no invented 100 UAH minimum is imposed on an unconstrained order', () => {
  const unbounded = ownOrderContext(DEMO_ORDERS.orders[1], DEMO_ORDERS.parcels, DEMO_OWNER)
  const lowReward = offer({route:unbounded.route,reward:{min:0,max:5000}})
  assert.equal(filterCouriers([lowReward],buildCriteria(unbounded,initialFilters(unbounded))).length,1)
})

test('sort both price directions by minimum; null last in both; stable ID tie break; no mutation', () => {
  const offers=[offer({id:'b'}),offer({id:'n',reward:{min:null,max:20000}}),offer({id:'a'}),offer({id:'cheap',reward:{min:10000,max:20000}})]
  assert.deepEqual(sortCouriers(offers,'price-asc').map(item=>item.id),['cheap','a','b','n'])
  assert.deepEqual(sortCouriers(offers,'price-desc').map(item=>item.id),['a','b','cheap','n'])
  assert.deepEqual(sortCouriers(offers).map(item=>item.id),['b','n','a','cheap'])
  assert.deepEqual(offers.map(item=>item.id),['b','n','a','cheap'])
})

test('nearest departure places future first, past explicitly after future, missing last', () => {
  const offers=[offer({id:'past',departureMs:900}),offer({id:'missing',departureMs:null}),offer({id:'later',departureMs:3000}),offer({id:'next',departureMs:2000})]
  assert.deepEqual(sortCouriers(offers,'departure',1000).map(item=>item.id),['next','later','past','missing'])
})

test('reset restores selected order criteria and default sorting', () => {
  assert.deepEqual(initialFilters(context),{timeMode:'any',day:'',fromTime:'',toTime:'',minPrice:'300',maxPrice:'450',sort:'default'})
  const other=ownOrderContext(DEMO_ORDERS.orders[1],DEMO_ORDERS.parcels,DEMO_OWNER)
  assert.equal(buildCriteria(other,initialFilters(other)).route.from,'одеса')
  assert.equal(initialFilters(other).minPrice,'')
})

test('own selection rejects wrong roles, drafts, foreign records, active deals and broken parcels', () => {
  const base=DEMO_ORDERS.orders[0]
  for (const patch of [{role:'courier'},{status:'draft'},{ownerEmail:'other'},{activeDealCount:1},{isAvailableAsInitiator:false},{parcelId:'missing'}]) assert.equal(ownOrderContext({...base,...patch},DEMO_ORDERS.parcels,DEMO_OWNER),null)
  assert.equal(getEligibleContexts(DEMO_ORDERS,DEMO_OWNER).contexts.length,2)
  const badParcels=[{...DEMO_ORDERS.parcels[0],weight:''}]
  assert.equal(getEligibleContexts({orders:[base],parcels:badParcels},DEMO_OWNER).excluded,1)
  assert.equal(getEligibleContexts({orders:[null,base],parcels:[null,...DEMO_ORDERS.parcels]},DEMO_OWNER).contexts.length,1)
})

test('read-only integration uses exact SCRUM-57 keys and does not mutate stored data', () => {
  const map=new Map([['passby-orders:user@example.test',JSON.stringify(DEMO_ORDERS.orders)],['passby-parcels:user@example.test',JSON.stringify(DEMO_ORDERS.parcels)]])
  const before=JSON.stringify([...map])
  assert.deepEqual(readLocalOrderData('user@example.test',{getItem:key=>map.get(key)??null}),DEMO_ORDERS)
  assert.equal(JSON.stringify([...map]),before)
  assert.deepEqual(readLocalOrderData(null,{}),{orders:[],parcels:[]})
  assert.throws(()=>readLocalOrderData('x',{getItem:()=>'{broken'}),{code:'STORAGE'})
})

test('demo dataset covers adverse cases while matching result set is globally sorted before slicing', () => {
  const offers=demoOffers(Date.now())
  const matches=filterCouriers(offers,criteria())
  assert.ok(matches.length>6)
  for (const id of ['05','06','07','08','09','10','11','12','13','14','15','16']) assert.equal(matches.some(item=>item.id===id),false)
  for (const id of ['01','02','03','04']) assert.ok(matches.some(item=>item.id===id))
  assert.equal(sortCouriers(matches,'price-desc')[0].id,'01')
})

test('empty repository result and technical failure remain distinct; abort rejects obsolete work', async () => {
  const repository=createDemoRepository({delay:1})
  assert.deepEqual(await repository.getAll({scenario:'empty'}),{items:[],complete:true})
  await assert.rejects(repository.getAll({scenario:'error'}),{code:'NETWORK'})
  const controller=new AbortController()
  const obsolete=repository.getAll({signal:controller.signal})
  controller.abort()
  await assert.rejects(obsolete,{name:'AbortError'})
})

const manualCriteria = values => buildCriteria(null, { ...initialManualFilters(), ...values }, { mode:'manual', ownerId:DEMO_OWNER })

test('manual search requires no order and empty criteria do not restrict available foreign offers', () => {
  const criteria = manualCriteria()
  assert.deepEqual(criteria.route, {from:'',to:''})
  assert.deepEqual(criteria.packageSize, {weight:null,length:null,depth:null,height:null})
  assert.deepEqual(criteria.budget, {min:null,max:null})
  assert.equal(filterCouriers([offer({route:null,departureMs:null}),offer({id:'own',ownerId:DEMO_OWNER}),offer({id:'private',isAvailable:false})],criteria).length,1)
  assert.throws(()=>buildCriteria(null, initialFilters()))
  assert.throws(()=>buildCriteria(null, initialManualFilters(), {mode:'unknown'}))
})

test('manual route supports either endpoint independently, preserving direction and normalization', () => {
  assert.ok(filterCouriers([offer()],manualCriteria({routeFrom:' М.КИЇВ  '})).length)
  assert.ok(filterCouriers([offer()],manualCriteria({routeTo:' ЛЬВІВ '})).length)
  assert.equal(filterCouriers([offer()],manualCriteria({routeFrom:'Львів'})).length,0)
  assert.equal(filterCouriers([offer()],manualCriteria({routeFrom:'Львів',routeTo:'Київ'})).length,0)
  assert.equal(filterCouriers([offer({route:null})],manualCriteria({routeTo:'Львів'})).length,0)
})

test('manual parcel fields are optional individually, with equality and unspecified courier limits supported', () => {
  assert.equal(filterCouriers([offer()],manualCriteria({weight:'10'})).length,1)
  assert.equal(filterCouriers([offer()],manualCriteria({weight:'10.001'})).length,0)
  assert.equal(filterCouriers([offer()],manualCriteria({height:'41'})).length,0)
  assert.equal(filterCouriers([offer()],manualCriteria({depth:'50',length:'80',height:'40'})).length,1)
  assert.equal(filterCouriers([offer({capacity:{weight:null}})],manualCriteria({weight:'100'})).length,1)
  assert.ok(capacityMatches({weight:1,length:1,depth:1,height:1},{weight:null,length:undefined}))
})

test('manual size values validate supplied numbers without interpreting blanks as zero', () => {
  for (const key of ['weight','length','depth','height']) {
    for (const value of ['0','-1','bad']) assert.throws(()=>manualCriteria({[key]:value}))
    for (const value of ['',null,undefined,'  ']) assert.equal(manualCriteria({[key]:value}).packageSize[key],null)
  }
  assert.equal(manualCriteria({weight:'2,5'}).packageSize.weight,2.5)
})

test('manual budget is independent of a selected order, and source objects are never mutated', () => {
  const before = JSON.stringify({context,DEMO_ORDERS})
  const filters = Object.freeze({...initialManualFilters(),minPrice:'600',maxPrice:'800',routeFrom:'Одеса'})
  const criteria = buildCriteria(context, filters, {mode:'manual',ownerId:DEMO_OWNER})
  assert.deepEqual(criteria.budget,{min:60000,max:80000})
  assert.equal(criteria.route.from,'одеса')
  assert.equal(context.route.from,'київ')
  assert.equal(JSON.stringify({context,DEMO_ORDERS}),before)
  assert.equal(filterCouriers([offer({reward:{min:60000,max:80000}})],manualCriteria({minPrice:'800'})).length,1)
  assert.throws(()=>manualCriteria({minPrice:'800',maxPrice:'600'}))
})

test('manual empty date or time interval imposes no time restriction; supplied values still validate', () => {
  for (const timeMode of ['any','day','interval']) {
    const criteria=manualCriteria({timeMode})
    assert.equal(criteria.timeFrom,null)
    assert.equal(criteria.timeTo,null)
    assert.ok(timeMatches(null,criteria))
  }
  assert.throws(()=>manualCriteria({timeMode:'day',day:'2026-02-30'}))
  assert.throws(()=>manualCriteria({timeMode:'interval',fromTime:'invalid'}))
  assert.throws(()=>manualCriteria({timeMode:'interval',fromTime:'2026-12-02T08:00',toTime:'2026-12-01T08:00'}))
  const criteria=manualCriteria({timeMode:'interval',fromTime:'2026-12-01T08:00'})
  assert.equal(criteria.timeFrom,parseLocalDateTime('2026-12-01T08:00'))
  assert.equal(criteria.timeTo,null)
})

test('manual reset clears every manual criterion and default sorting without inheriting an order', () => {
  const reset=initialManualFilters()
  assert.equal(reset.sort,'default')
  for(const key of ['routeFrom','routeTo','weight','length','depth','height','day','fromTime','toTime','minPrice','maxPrice']) assert.equal(reset[key],'')
  assert.equal(initialFilters(context).minPrice,'300')
  assert.equal(initialFilters(context).maxPrice,'450')
})

test('manual filters combine with AND, sorting covers the full matching set', () => {
  const offers=demoOffers(Date.now())
  const all=filterCouriers(offers,manualCriteria())
  assert.equal(all.length,20)
  const matching=filterCouriers(offers,manualCriteria({routeFrom:'Київ',routeTo:'Львів',weight:'2.5',length:'40',depth:'30',height:'10',minPrice:'300',maxPrice:'450'}))
  assert.equal(matching.length,13)
  assert.deepEqual(sortCouriers(matching,'price-desc').map(item=>item.id),sortCouriers(filterCouriers(offers,criteria()),'price-desc').map(item=>item.id))
})
