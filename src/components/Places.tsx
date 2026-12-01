import {FormEvent,useEffect,useState} from 'react'
import type {User} from '@supabase/supabase-js'
import {supabase} from '../lib/supabase'
import {pinProfilePlace} from '../lib/profilePlaces'
import {reverseGeoapifyPlace,searchGeoapifyPlaces} from '../lib/geoapify'
import type {GeoapifyPlace} from '../types'

type Saved={id:string;name:string;display_name:string;position:number;place_story:string|null}

export function Places({user}:{user:User}){
  const [saved,setSaved]=useState<Saved[]>([])
  const [results,setResults]=useState<GeoapifyPlace[]>([])
  const [msg,setMsg]=useState('')
  const [locationBusy,setLocationBusy]=useState(false)
  const [storyDrafts,setStoryDrafts]=useState<Record<string,string>>({})
  const [savingStoryId,setSavingStoryId]=useState<string|null>(null)

  async function load(){
    const {data,error}=await supabase!.from('profile_places')
      .select('place_id,position,place_story,places(id,name,display_name)')
      .eq('profile_id',user.id)
      .order('position')
    if(error){setMsg(error.message);return}
    const places=(data||[]).flatMap((row:any)=>row.places?[{...row.places,position:row.position,place_story:row.place_story}]:[])
    setSaved(places)
    setStoryDrafts(Object.fromEntries(places.map(place=>[place.id,place.place_story||''])))
  }

  useEffect(()=>{load()},[user.id])

  async function search(e:FormEvent<HTMLFormElement>){
    e.preventDefault()
    const query=String(new FormData(e.currentTarget).get('q')||'').trim()
    if(query.length<3){setMsg('Enter at least three characters.');return}
    setResults([])
    setMsg('Searching…')
    try{
      const places=await searchGeoapifyPlaces(query)
      setResults(places)
      setMsg(places.length?'':'No places found. Try a different search.')
    }catch(error){
      setMsg(error instanceof Error?error.message:'Place search is unavailable. Try again later.')
    }
  }

  function useCurrentLocation(){
    if(!navigator.geolocation){setMsg('Location access is not available in this browser.');return}
    setLocationBusy(true)
    setResults([])
    setMsg('Getting your location…')
    navigator.geolocation.getCurrentPosition(async position=>{
      try{
        const place=await reverseGeoapifyPlace(position.coords.latitude,position.coords.longitude)
        setResults([place])
        setMsg('Nearby place found. Select it below to pin it to your profile.')
      }catch(error){
        setMsg(error instanceof Error?error.message:'Nearby place lookup failed. Try searching by name instead.')
      }finally{
        setLocationBusy(false)
      }
    },error=>{
      setLocationBusy(false)
      if(error.code===error.PERMISSION_DENIED)setMsg('Location permission was denied. Allow location access in your browser or search by name.')
      else if(error.code===error.POSITION_UNAVAILABLE)setMsg('Your current location is unavailable. Try searching by name instead.')
      else if(error.code===error.TIMEOUT)setMsg('Location lookup timed out. Try again or search by name.')
      else setMsg('Unable to get your current location. Try searching by name instead.')
    },{enableHighAccuracy:false,maximumAge:60000,timeout:10000})
  }

  async function add(place:GeoapifyPlace){
    if(saved.length>=5){setMsg('You can save up to five places.');return}
    const name=place.name
    const {data,error}=await supabase!.from('places').upsert({
      provider:place.provider,
      provider_place_id:place.provider_place_id,
      osm_type:place.osm_type,
      osm_id:place.osm_id,
      name,
      display_name:place.display_name,
      lat:place.lat,
      lon:place.lon,
    },{onConflict:'provider,provider_place_id'}).select().single()
    if(error||!data){setMsg(error?.message||'Unable to save place.');return}
    const pinResult=await pinProfilePlace(user.id,data.id)
    if(pinResult.error){setMsg(pinResult.error);return}
    setResults([])
    setMsg(`${name} pinned.`)
    await load()
  }

  async function remove(id:string){
    const {error}=await supabase!.from('profile_places').delete().eq('profile_id',user.id).eq('place_id',id)
    if(error){setMsg(error.message);return}
    setMsg('Place removed.')
    await load()
  }

  async function saveStory(event:FormEvent<HTMLFormElement>,place:Saved){
    event.preventDefault()
    const story=(storyDrafts[place.id]||'').trim()
    setSavingStoryId(place.id)
    const {error}=await supabase!.from('profile_places')
      .update({place_story:story||null})
      .eq('profile_id',user.id)
      .eq('place_id',place.id)
    setSavingStoryId(null)
    if(error){setMsg(error.message);return}
    setSaved(current=>current.map(item=>item.id===place.id?{...item,place_story:story||null}:item))
    setMsg(story?'Place story saved.':'Place story cleared.')
  }

  return <section className="panel">
    <h2>Your hangout places <span className="count">{saved.length}/5</span></h2>
    <form className="search" onSubmit={search}>
      <label>Search places<input name="q" type="search" placeholder="e.g. Bonifacio High Street"/></label>
      <button className="primary" type="submit">Search</button>
    </form>
    <button className="link location-link" type="button" onClick={useCurrentLocation} disabled={locationBusy}>
      {locationBusy?'Finding place…':'Use current location'}
    </button>
    <p className="fine">Your browser will ask for location permission. Coordinates are sent to Geoapify to find a nearby place; only the place you choose is pinned.</p>
    {results.length>0&&<ul className="results">{results.map(place=><li key={`${place.provider}-${place.provider_place_id}`}>
      <button type="button" onClick={()=>add(place)}>
        <svg className="result-place-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 1 1 16 0Z"/><circle cx="12" cy="10" r="2.5"/>
        </svg>
        <span>{place.display_name}</span>
      </button>
    </li>)}</ul>}
    <ul className="saved">{saved.map(place=><li key={place.id}>
      <span><strong>{place.name}</strong><small>{place.display_name}</small></span>
      <button type="button" onClick={()=>remove(place.id)}>Remove</button>
      <form className="place-story-form" onSubmit={event=>saveStory(event,place)}>
        <label>Place story
          <small className="fine">Optional, up to 280 characters. Visible to people who share this place.</small>
          <textarea
            value={storyDrafts[place.id]||''}
            maxLength={280}
            rows={3}
            placeholder="Why you like it, what you do here, a favorite order or activity, the best time to visit, or a memory you’re comfortable sharing."
            onChange={event=>setStoryDrafts(current=>({...current,[place.id]:event.target.value}))}
          />
        </label>
        <button className="primary" type="submit" disabled={savingStoryId===place.id}>
          {savingStoryId===place.id?'Saving…':'Save story'}
        </button>
      </form>
    </li>)}</ul>
    <p className="status" aria-live="polite">{msg}</p>
    <p className="fine">Powered by <a href="https://www.geoapify.com/" target="_blank" rel="noopener noreferrer">Geoapify</a>. Data © <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener noreferrer">OpenStreetMap contributors</a>.</p>
  </section>
}
