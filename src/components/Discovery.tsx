import {useEffect,useState} from 'react'
import {RefreshCw} from 'lucide-react'
import {supabase} from '../lib/supabase'
import {calculateCompatibilityScore} from '../lib/profileCompatibility.js'
import {pinProfilePlace} from '../lib/profilePlaces'
import {getCustomPersonalityLabels,getPersonalityLabels,PersonalityIcon,ProfileDialog} from './ProfileDialog'
import {FeaturedHangoutCard} from './FeaturedHangoutCard'
import {DiscoveryShare} from './DiscoveryShare'
import type {FeaturedHangout} from './FeaturedHangoutCard'
import type {FeaturedPinState} from './FeaturedHangoutCard'
import type {ViewableProfile} from './ProfileDialog'
import type {CompatibilityProfile} from '../lib/profileCompatibility.js'
type RankedHangout={category:'popular'|'trending';ranking_position:number;place_id:string;place_name:string;user_count:number}
type PinnedPlace={place_id:string;position:number}
type SwipeLimitStatus={used_count:number;limit_count:number;remaining_count:number;reset_at:string}
type Candidate=ViewableProfile

export function Discovery({onMatch,userId}:{onMatch:()=>void;userId:string}){
  const [items,setItems]=useState<Candidate[]>([])
  const [msg,setMsg]=useState('')
  const [compatibilityProfile,setCompatibilityProfile]=useState<CompatibilityProfile|null>(null)
  const [compatibilityLoading,setCompatibilityLoading]=useState(true)
  const [compatibilityError,setCompatibilityError]=useState('')
  const [selected,setSelected]=useState<Candidate|null>(null)
  const [selectedPlace,setSelectedPlace]=useState('')
  const [rankings,setRankings]=useState<RankedHangout[]>([])
  const [rankingsLoading,setRankingsLoading]=useState(true)
  const [rankingsError,setRankingsError]=useState('')
  const [featuredHangout,setFeaturedHangout]=useState<FeaturedHangout|null>(null)
  const [featuredLoading,setFeaturedLoading]=useState(true)
  const [featuredError,setFeaturedError]=useState('')
  const [pinnedPlaces,setPinnedPlaces]=useState<PinnedPlace[]>([])
  const [pinnedPlacesLoading,setPinnedPlacesLoading]=useState(true)
  const [pinnedPlacesError,setPinnedPlacesError]=useState('')
  const [pinningPlaceId,setPinningPlaceId]=useState<string|null>(null)
  const [pinFeedback,setPinFeedback]=useState<{message:string;isError:boolean}|null>(null)
  const [swipeLimit,setSwipeLimit]=useState<SwipeLimitStatus|null>(null)
  const [swipeLimitLoading,setSwipeLimitLoading]=useState(true)
  const [swipeLimitError,setSwipeLimitError]=useState('')
  const [swipingPersonId,setSwipingPersonId]=useState<string|null>(null)
  const sharedPlaces=Array.from(new Map(items.flatMap(person=>person.shared_places).map(place=>[place.id,place])).values())
  const visibleItems=selectedPlace
    ?items.filter(person=>person.shared_places.some(place=>place.id===selectedPlace))
    :items

  async function load(){
    const {data,error}=await supabase!.rpc('discover_candidates',{limit_count:20})
    setItems(data||[])
    setMsg(error?.message||(!(data||[]).length?'No new people yet. Pin popular places or check back later.':''))
  }

  async function loadCompatibilityProfile(){
    setCompatibilityLoading(true)
    setCompatibilityProfile(null)
    setCompatibilityError('')
    const {data,error}=await supabase!.from('profiles')
      .select('birth_date,hangout_personality,custom_hangout_personality,dating_intention')
      .eq('id',userId)
      .maybeSingle()
    if(error){
      setCompatibilityProfile(null)
      setCompatibilityError(error.message)
      setCompatibilityLoading(false)
      return
    }
    if(!data){
      setCompatibilityProfile(null)
      setCompatibilityError('Your profile details could not be found.')
      setCompatibilityLoading(false)
      return
    }
    setCompatibilityProfile({
      birth_date:data.birth_date,
      hangout_personality:data.hangout_personality||[],
      custom_hangout_personality:data.custom_hangout_personality,
      dating_intention:data.dating_intention,
    })
    setCompatibilityLoading(false)
  }

  async function loadRankings(){
    setRankingsLoading(true)
    setRankingsError('')
    const {data,error}=await supabase!.rpc('discover_hangout_rankings')
    if(error){
      setRankings([])
      setRankingsError(error.message)
      setRankingsLoading(false)
      return
    }
    setRankings((data||[]) as RankedHangout[])
    setRankingsLoading(false)
  }

  async function loadPinnedPlaces(){
    setPinnedPlacesLoading(true)
    setPinnedPlacesError('')
    const {data,error}=await supabase!.from('profile_places')
      .select('place_id,position')
      .eq('profile_id',userId)
      .order('position')
    if(error){
      setPinnedPlaces([])
      setPinnedPlacesError(error.message)
      setPinnedPlacesLoading(false)
      return
    }
    setPinnedPlaces((data||[]) as PinnedPlace[])
    setPinnedPlacesLoading(false)
  }

  async function loadSwipeLimit(){
    setSwipeLimitLoading(true)
    setSwipeLimitError('')
    try{
      const {data,error}=await supabase!.rpc('get_swipe_daily_status')
      if(error){
        setSwipeLimit(null)
        setSwipeLimitError(error.message)
        return
      }
      setSwipeLimit(((data||[]) as SwipeLimitStatus[])[0]||null)
    }catch(error){
      setSwipeLimit(null)
      setSwipeLimitError(error instanceof Error?error.message:'Unable to check your daily action limit.')
    }finally{
      setSwipeLimitLoading(false)
    }
  }

  async function loadFeaturedHangout(){
    setFeaturedLoading(true)
    setFeaturedError('')
    try{
      const {data,error}=await supabase!.rpc('get_featured_hangout')
      if(error){
        setFeaturedHangout(null)
        setFeaturedError(error.message)
        return
      }
      const rows=(data||[]) as FeaturedHangout[]
      setFeaturedHangout(rows[0]||null)
    }catch(error){
      setFeaturedHangout(null)
      setFeaturedError(error instanceof Error?error.message:'Unable to load the featured hangout.')
    }finally{
      setFeaturedLoading(false)
    }
  }

  async function pinHangoutPlace(placeId:string,placeName:string){
    setPinningPlaceId(placeId)
    setPinFeedback(null)
    try{
      const result=await pinProfilePlace(userId,placeId)
      if(result.error!==null){
        setPinFeedback({message:result.error,isError:true})
        await loadPinnedPlaces()
        return
      }
      setPinnedPlaces(current=>[...current,{place_id:placeId,position:result.position}])
      setPinFeedback({message:`${placeName} pinned to your hangout places.`,isError:false})
    }catch(error){
      setPinFeedback({
        message:error instanceof Error?error.message:'Unable to pin this hangout.',
        isError:true,
      })
      await loadPinnedPlaces()
    }finally{
      setPinningPlaceId(null)
    }
  }

  async function pinRankedPlace(place:RankedHangout){
    await pinHangoutPlace(place.place_id,place.place_name)
  }

  async function pinFeaturedHangout(){
    if(!featuredHangout?.place_id)return
    await pinHangoutPlace(featuredHangout.place_id,featuredHangout.venue_name)
  }

  function renderRanking(category:'popular'|'trending',title:string,description:string,emptyMessage:string){
    const places=rankings.filter(place=>place.category===category).sort((a,b)=>a.ranking_position-b.ranking_position)
    return <section className="hangout-ranking" aria-labelledby={`hangout-ranking-${category}`}>
      <div className="hangout-ranking-heading">
        <div>
          <h3 id={`hangout-ranking-${category}`}>{title}</h3>
          <p>{description}</p>
        </div>
      </div>
      {rankingsLoading?<p className="fine" role="status">Loading hangouts…</p>
        :rankingsError?<p className="hangout-ranking-error" role="alert">Unable to load hangout rankings: {rankingsError}</p>
        :places.length>0?<ol className="hangout-ranking-list" aria-label={`Top 5 ${title.toLowerCase()}`}>
          {places.map(place=>{
            const alreadyPinned=pinnedPlaces.some(pinned=>pinned.place_id===place.place_id)
            const pinDisabled=pinnedPlacesLoading||Boolean(pinnedPlacesError)||pinningPlaceId!==null||pinnedPlaces.length>=5
            const pinLabel=pinningPlaceId===place.place_id?'Pinning…'
              :pinnedPlacesLoading?'Checking…'
                :pinnedPlacesError?'Unavailable'
                  :pinnedPlaces.length>=5?'Limit reached':'Pin hangout'
            const mapUrl=`https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(place.place_name)}`
            return <li key={place.place_id}>
            <div className="hangout-ranking-row">
              <span className="hangout-ranking-position">{place.ranking_position}</span>
              <a
                className="hangout-ranking-place-name"
                href={mapUrl}
                target="_blank"
                rel="noopener noreferrer"
                aria-label={`View ${place.place_name} on Google Maps (opens in a new tab)`}
              >{place.place_name}</a>
              <span className="hangout-ranking-count">{place.user_count} {place.user_count===1?'user':'users'}</span>
              {alreadyPinned?<span className="hangout-ranking-pinned">Pinned</span>
                :<button className="secondary hangout-ranking-pin" type="button" disabled={pinDisabled}
                  aria-label={`Pin ${place.place_name} to your hangout places`}
                  onClick={()=>{void pinRankedPlace(place)}}>{pinLabel}</button>}
            </div>
          </li>})}
        </ol>:<p className="fine">{emptyMessage}</p>}
    </section>
  }

  useEffect(()=>{void load();void loadCompatibilityProfile();void loadRankings();void loadPinnedPlaces();void loadFeaturedHangout();void loadSwipeLimit()},[userId])

  const featuredPinState:FeaturedPinState|undefined=featuredHangout?.place_id
    ?pinnedPlaces.some(place=>place.place_id===featuredHangout.place_id)?'pinned'
      :pinningPlaceId===featuredHangout.place_id?'pinning'
        :pinningPlaceId?'busy'
          :pinnedPlacesLoading?'checking'
            :pinnedPlacesError?'unavailable'
              :pinnedPlaces.length>=5?'limit':'available'
    :undefined

  async function swipe(person:Candidate,choice:'like'|'pass'){
    if(swipeLimitLoading||swipeLimitError||swipingPersonId||swipeLimit?.remaining_count===0)return
    setSwipingPersonId(person.id)
    const {data,error}=await supabase!.rpc('record_swipe',{target:person.id,choice})
    if(error){
      setMsg(error.message)
      await loadSwipeLimit()
    }else{
      setItems(current=>current.filter(candidate=>candidate.id!==person.id))
      await loadSwipeLimit()
      if(data){
        setMsg(`It is a match with ${person.first_name}!`)
        onMatch()
      }else{
        setMsg(choice==='like'?`Interested in ${person.first_name}.`:'Skipped this profile.')
      }
    }
    setSwipingPersonId(null)
  }

  return <section className="panel">
    <div className="discover-header">
      <div className="discover-heading">
        <h2>Discover</h2>
        <p>People near shared places and interests</p>
      </div>
      {items.length>0&&<div className="discover-filter">
        <label className="sr-only" htmlFor="discover-place-filter">Filter by shared place</label>
        <div className="discover-filter-control">
          <svg className="discover-filter-pin" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
            <path d="M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 1 1 16 0Z"/><circle cx="12" cy="10" r="2.5"/>
          </svg>
          <select id="discover-place-filter" value={selectedPlace} onChange={event=>setSelectedPlace(event.target.value)}>
            <option value="">All places</option>
            {sharedPlaces.map(place=><option key={place.id} value={place.id}>{place.name}</option>)}
          </select>
          <svg className="discover-filter-chevron" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
            <path d="m4 6 4 4 4-4"/>
          </svg>
        </div>
      </div>}
    </div>
    <section className="discover-highlights" aria-label="Popular, featured, and trending hangouts">
      {featuredLoading&&<p className="fine" role="status">Loading featured hangout…</p>}
      {featuredError&&<p className="hangout-ranking-error" role="alert">Unable to load the featured hangout: {featuredError}</p>}
      {featuredHangout&&<FeaturedHangoutCard
        hangout={featuredHangout}
        pinState={featuredPinState}
        onPin={()=>{void pinFeaturedHangout()}}
      />}
      <div className="hangout-rankings">
        {renderRanking('popular','Popular hangouts','Most pinned by active users.','No pinned hangouts yet.')}
        {renderRanking('trending','Trending hangouts','Most pinned in the last 7 days.','No new pins in the last 7 days yet.')}
      </div>
    </section>
    {pinnedPlacesError&&<p className="hangout-ranking-error" role="alert">Unable to check your pinned hangouts: {pinnedPlacesError}</p>}
    {pinFeedback&&<p className={pinFeedback.isError?'hangout-ranking-error':'fine'} role={pinFeedback.isError?'alert':'status'}>{pinFeedback.message}</p>}
    {swipeLimitLoading&&<p className="fine" role="status">Checking today’s action limit…</p>}
    {swipeLimitError&&<p className="hangout-ranking-error" role="alert">Unable to check today’s action limit: {swipeLimitError}</p>}
    {swipeLimit&&!swipeLimitLoading&&<p className={swipeLimit.remaining_count===0?'swipe-limit-reached':'swipe-limit-status'} role="status">
      {swipeLimit.remaining_count===0
        ?`Today’s 20 actions are used. You can swipe again after midnight UTC.`
        :`${swipeLimit.remaining_count} of 20 daily actions remaining.`}
    </p>}
    {compatibilityError&&<p className="hangout-ranking-error" role="alert">Compatibility estimates are unavailable: {compatibilityError}</p>}
    {compatibilityLoading&&items.length>0&&<p className="fine" role="status">Calculating compatibility estimates…</p>}
    {items.length>0?visibleItems.length>0?<div className="candidate-grid">
      {visibleItems.map((person,index)=>{
        const compatibilityScore=compatibilityProfile
          ?calculateCompatibilityScore(compatibilityProfile,person)
          :null
        const customPersonalityLabels=getCustomPersonalityLabels(person)
        return <article className="candidate" key={person.id}>
        <button className="candidate-open" type="button" onClick={()=>setSelected(person)} aria-label={`View ${person.first_name}'s full profile`}>
          <span className="sr-only">View {person.first_name}'s full profile</span>
        </button>
        <div className="candidate-media">
          {person.photo_url
            ?<img src={person.photo_url} alt={`${person.first_name}'s profile`} loading={index===0?'eager':'lazy'} decoding="async"/>
            :<div className="candidate-avatar" aria-hidden="true">{person.first_name.slice(0,1)}</div>}
          <h3>{person.first_name}</h3>
        </div>
        {person.additional_photo_urls?.filter((url):url is string=>Boolean(url)).length>0&&
          <div className="candidate-gallery" aria-label={`${person.first_name}'s additional photos`}>
            {person.additional_photo_urls.filter((url):url is string=>Boolean(url)).map((url,index)=><img src={url} alt={`${person.first_name}'s additional photo ${index+1}`} key={url} loading="lazy" decoding="async"/>)}
          </div>}
        <span className="candidate-profile-hint">View full profile</span>
        {person.is_verified&&<span className="verification-badge" aria-label="Verified: a HangOut admin or moderator reviewed a government-issued photo ID">Verified</span>}
        <div className="compatibility-summary">
          <div className="compatibility-heading">
            <span>Compatibility</span>
            <strong>{compatibilityLoading?'Calculating…':compatibilityScore===null?'Unavailable':`${compatibilityScore}%`}</strong>
          </div>
          {compatibilityScore!==null&&<div
            className="compatibility-meter"
            role="meter"
            aria-label={`Compatibility estimate with ${person.first_name}`}
            aria-valuemin={0}
            aria-valuemax={100}
            aria-valuenow={compatibilityScore}
            aria-valuetext={`${compatibilityScore} percent; zodiac is for fun`}
          >
            <span className="compatibility-meter-fill" style={{width:`${compatibilityScore}%`}}/>
          </div>}
        </div>
        {getPersonalityLabels(person).length>0&&<ul className="interest-chips" aria-label={`${person.first_name}'s hangout personality`}>{getPersonalityLabels(person).map(personality=><li key={personality}>
          <PersonalityIcon personality={personality} isCustom={customPersonalityLabels.includes(personality)}/>
          <span>{personality}</span>
        </li>)}</ul>}
        <ul className="shared-places" aria-label={`Places shared with ${person.first_name}`}>
          {person.shared_places.map(place=><li className="candidate-place" key={place.id}>
            <div className="candidate-place-name">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                <path d="M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 1 1 16 0Z"/><circle cx="12" cy="10" r="2.5"/>
              </svg>
              <strong>{place.name}</strong>
            </div>
          </li>)}
        </ul>
        <div className="actions">
          <button
            className="secondary notNow"
            onClick={()=>void swipe(person,'pass')}
            disabled={swipeLimitLoading||Boolean(swipeLimitError)||swipeLimit?.remaining_count===0||swipingPersonId!==null}
          >{swipingPersonId===person.id?'Saving…':'Not now'}</button>
          <button
            className="primary"
            onClick={()=>void swipe(person,'like')}
            disabled={swipeLimitLoading||Boolean(swipeLimitError)||swipeLimit?.remaining_count===0||swipingPersonId!==null}
          >{swipingPersonId===person.id?'Saving…':'Interested'}</button>
        </div>
      </article>})}
    </div>:<p>No discoverable people in this list share this place. Choose another place or select “All places.”</p>:<p>{msg||'Loading candidates…'}</p>}
    
    {/* {visibleItems.length>0&&<p className="compatibility-note">
      Compatibility estimate uses personality overlap (45%), dating intention (15%), shared places (10%), and zodiac pairing points scaled to 30% (for fun). It does not affect discovery order or matching.
    </p>} */}
    
    <button className="link discover-refresh" type="button" onClick={()=>{void load();void loadCompatibilityProfile();void loadRankings();void loadPinnedPlaces();void loadFeaturedHangout();void loadSwipeLimit()}}>
      <RefreshCw className="discover-refresh-icon" size={18} aria-hidden="true"/>
      Refresh candidates
    </button>
    <p className="status">{msg}</p>
    <DiscoveryShare/>
    {selected&&<ProfileDialog person={selected} onClose={()=>setSelected(null)}/>}
  </section>
}
