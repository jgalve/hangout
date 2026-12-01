import type {GeoapifyPlace} from '../types'

function isRecord(value:unknown):value is Record<string,unknown>{
  return typeof value==='object'&&value!==null&&!Array.isArray(value)
}

function getCoordinate(value:unknown,min:number,max:number){
  const coordinate=typeof value==='number'?value:typeof value==='string'?Number(value):NaN
  return Number.isFinite(coordinate)&&coordinate>=min&&coordinate<=max?coordinate:null
}

function normalizeResult(value:unknown):GeoapifyPlace{
  if(!isRecord(value))throw new Error('Place lookup returned an invalid result.')
  const placeId=typeof value.place_id==='string'?value.place_id.trim():''
  const displayName=typeof value.formatted==='string'?value.formatted.trim():''
  const lat=getCoordinate(value.lat,-90,90)
  const lon=getCoordinate(value.lon,-180,180)
  if(!placeId||!displayName||lat===null||lon===null)throw new Error('Place lookup returned an incomplete result.')

  const dataSource=isRecord(value.datasource)?value.datasource:null
  const raw=dataSource&&isRecord(dataSource.raw)?dataSource.raw:null
  const rawOsmType=raw&&typeof raw.osm_type==='string'?raw.osm_type:null
  const rawOsmId=raw&&(typeof raw.osm_id==='string'||typeof raw.osm_id==='number')?String(raw.osm_id):null
  let provider:GeoapifyPlace['provider']='geoapify'
  let providerPlaceId=placeId
  let osmType:string|null=null
  let osmId:string|null=null
  if(dataSource?.sourcename==='openstreetmap'&&rawOsmType&&rawOsmId&&/^(node|way|relation)$/.test(rawOsmType)&&/^\d+$/.test(rawOsmId)){
    provider='openstreetmap'
    providerPlaceId=`osm:${rawOsmType}:${rawOsmId}`
    osmType=rawOsmType
    osmId=rawOsmId
  }
  const firstLine=typeof value.address_line1==='string'?value.address_line1.trim():''
  const resultName=typeof value.name==='string'?value.name.trim():''

  return {
    provider,
    provider_place_id:providerPlaceId,
    osm_type:osmType,
    osm_id:osmId,
    name:resultName||firstLine||displayName.split(',')[0].trim(),
    display_name:displayName,
    lat,
    lon,
  }
}

function getApiKey(){
  const apiKey=import.meta.env.VITE_GEOAPIFY_API_KEY?.trim()
  if(!apiKey)throw new Error('Place search is not configured. Please contact support.')
  return apiKey
}

async function requestPlaces(path:string,params:URLSearchParams,errorMessage:string){
  const url=new URL(path,'https://api.geoapify.com')
  params.set('apiKey',getApiKey())
  url.search=params.toString()
  const response=await fetch(url,{headers:{Accept:'application/json'}})
  if(!response.ok)throw new Error(errorMessage)
  const payload:unknown=await response.json()
  if(!isRecord(payload)||!Array.isArray(payload.results))throw new Error('Place lookup returned an invalid response.')
  return payload.results.map((result:unknown)=>normalizeResult(result))
}

export function searchGeoapifyPlaces(query:string){
  const params=new URLSearchParams({text:query,limit:'6',format:'json',lang:'en'})
  return requestPlaces('/v1/geocode/search',params,'Place search is unavailable. Try again later.')
}

export async function reverseGeoapifyPlace(lat:number,lon:number){
  const params=new URLSearchParams({
    lat:String(lat),
    lon:String(lon),
    type:'amenity',
    limit:'1',
    format:'json',
    lang:'en',
  })
  const results=await requestPlaces('/v1/geocode/reverse',params,'Nearby place lookup is unavailable. Try searching by name instead.')
  if(results.length===0)throw new Error('No nearby named place was found. Try searching by name instead.')
  return results[0]
}
