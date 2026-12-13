import {FormEvent,KeyboardEvent as ReactKeyboardEvent,useEffect,useLayoutEffect,useRef,useState} from 'react'
import type {User} from '@supabase/supabase-js'
import {Smile} from 'lucide-react'
import {supabase} from '../lib/supabase'
import {calculateCompatibilityScore} from '../lib/profileCompatibility.js'
import {ProfileDialog} from './ProfileDialog'
import {ReportDialog} from './ReportDialog'
import type {ViewableProfile} from './ProfileDialog'
import type {CompatibilityCandidate,CompatibilityProfile} from '../lib/profileCompatibility.js'

type Match={id:string;other_user_id:string;other_first_name:string;other_photo_url:string|null;shared_place_id:string|null;shared_place_name:string|null;unread_count:number}
type MatchSocialLinks={facebook_url:string|null;instagram_url:string|null;tiktok_url:string|null}
type Message={id:number;match_id:string;sender_id:string;body:string;created_at:string}
const messagePageSize=50
const chatEmojis=[
  '😊','😂','😍','🥰','😘','😎',
  '🙂','😅','😮','😭','😡','🤔',
  '👍','👏','🙌','🎉','❤️','🔥',
]

function MatchAvatar({url,name,size}:{url:string|null;name:string;size:'list'|'header'}){
  const [imageError,setImageError]=useState(false)
  useEffect(()=>setImageError(false),[url])
  return <span className={`match-avatar match-avatar-${size}`} aria-hidden="true">
    {url&&!imageError?<img src={url} alt="" onError={()=>setImageError(true)}/>:name.trim().charAt(0).toUpperCase()}
  </span>
}

const openingLineOptions=[
  'What do you like doing when you have a free afternoon?',
  'What is your ideal low-key hangout?',
  'What is something you have been excited about lately?',
  'Coffee, a walk, or trying somewhere new—which sounds best?',
  'What song have you had on repeat lately?',
  'What is a place around town you would recommend to a friend?',
  'What would your perfect weekend afternoon look like?',
  'What kind of food do you never get tired of?',
  'What hobby would you like to spend more time on?',
  'How do you like discovering new places?',
  'Are you more into cozy cafes, outdoor walks, or lively spots?',
  'What is something fun you would like to try for the first time?',
  'What little thing can instantly make your day better?',
  'How do you like to unwind after a busy week?',
  'What is a memorable day out you have had recently?',
]

function chooseOpeningLines(){
  const shuffled=[...openingLineOptions]
  for(let index=shuffled.length-1;index>0;index--){
    const swapIndex=Math.floor(Math.random()*(index+1))
    const current=shuffled[index]
    shuffled[index]=shuffled[swapIndex]
    shuffled[swapIndex]=current
  }
  return shuffled.slice(0,3)
}

export function MatchesChat({user,refreshKey}:{user:User;refreshKey:number}){
  const [matches,setMatches]=useState<Match[]>([])
  const [compatibilityScores,setCompatibilityScores]=useState<Record<string,number|null>>({})
  const [compatibilityError,setCompatibilityError]=useState('')
  const [active,setActive]=useState<Match|null>(null)
  const [messages,setMessages]=useState<Message[]>([])
  const [messagesLoading,setMessagesLoading]=useState(false)
  const [messagesLoadedFor,setMessagesLoadedFor]=useState<string|null>(null)
  const [hasOlderMessages,setHasOlderMessages]=useState(false)
  const [olderMessagesLoading,setOlderMessagesLoading]=useState(false)
  const [olderMessagesError,setOlderMessagesError]=useState('')
  const [socialLinks,setSocialLinks]=useState<MatchSocialLinks|null>(null)
  const [socialLinksLoading,setSocialLinksLoading]=useState(false)
  const [socialLinksError,setSocialLinksError]=useState('')
  const [matchProfile,setMatchProfile]=useState<ViewableProfile|null>(null)
  const [matchProfileLoading,setMatchProfileLoading]=useState(false)
  const [matchProfileError,setMatchProfileError]=useState('')
  const [openingLines,setOpeningLines]=useState<string[]>([])
  const [msg,setMsg]=useState('')
  const [draft,setDraft]=useState('')
  const [emojiPickerOpen,setEmojiPickerOpen]=useState(false)
  const [busy,setBusy]=useState(false)
  const [reporting,setReporting]=useState(false)
  const composerRef=useRef<HTMLInputElement>(null)
  const emojiButtonRef=useRef<HTMLButtonElement>(null)
  const emojiPickerRef=useRef<HTMLDivElement>(null)
  const messageLogRef=useRef<HTMLDivElement>(null)
  const profileRequest=useRef(0)
  const compatibilityRequest=useRef(0)
  const olderMessagesRequest=useRef(0)
  const shouldStickToBottom=useRef(true)
  const pendingScrollAdjustment=useRef<{scrollHeight:number;scrollTop:number}|null>(null)

  useLayoutEffect(()=>{
    const log=messageLogRef.current
    if(!log)return
    const previous=pendingScrollAdjustment.current
    if(previous){
      log.scrollTop=previous.scrollTop+(log.scrollHeight-previous.scrollHeight)
      pendingScrollAdjustment.current=null
      shouldStickToBottom.current=log.scrollHeight-log.scrollTop-log.clientHeight<=72
      return
    }
    if(shouldStickToBottom.current)log.scrollTop=log.scrollHeight
  },[messages,messagesLoading,active?.id])

  async function loadMatches(){
    const {data,error}=await supabase!.rpc('list_matches')
    if(error){
      setMsg(error.message)
      return
    }
    const nextMatches=(data||[]) as Match[]
    setMatches(nextMatches)
    await loadCompatibilityScores(nextMatches)
    if(active&&!nextMatches.some(match=>match.id===active.id)){
      olderMessagesRequest.current+=1
      profileRequest.current+=1
      setActive(null)
      setMessages([])
      setMessagesLoadedFor(null)
      setHasOlderMessages(false)
      setOlderMessagesLoading(false)
      setOlderMessagesError('')
      setOpeningLines([])
      setDraft('')
      setEmojiPickerOpen(false)
      setMatchProfile(null)
      setMatchProfileLoading(false)
      setMatchProfileError('')
    }
  }

  async function loadCompatibilityScores(nextMatches:Match[]){
    const requestId=++compatibilityRequest.current
    setCompatibilityScores({})
    setCompatibilityError('')
    if(!nextMatches.length)return

    const {data,error}=await supabase!.from('profiles')
      .select('birth_date,hangout_personality,custom_hangout_personality,dating_intention')
      .eq('id',user.id)
      .maybeSingle()
    if(requestId!==compatibilityRequest.current)return
    if(error){
      setCompatibilityError(error.message)
      return
    }
    if(!data){
      setCompatibilityError('Your profile details could not be found.')
      return
    }

    const viewer:CompatibilityProfile={
      birth_date:data.birth_date,
      hangout_personality:data.hangout_personality||[],
      custom_hangout_personality:data.custom_hangout_personality,
      dating_intention:data.dating_intention,
    }
    const results=await Promise.all(nextMatches.map(async match=>{
      const {data:profileData,error:profileError}=await supabase!.rpc('get_match_profile',{match_uuid:match.id})
      if(profileError)return {matchId:match.id,error:profileError.message}
      const candidate=(profileData||[])[0] as CompatibilityCandidate|undefined
      if(!candidate)return {matchId:match.id,error:`${match.other_first_name}'s compatibility details are unavailable.`}
      return {matchId:match.id,score:calculateCompatibilityScore(viewer,candidate)}
    }))
    if(requestId!==compatibilityRequest.current)return

    setCompatibilityScores(Object.fromEntries(results
      .filter((result):result is typeof result&{score:number|null}=>'score'in result)
      .map(result=>[result.matchId,result.score])))
    const errors=results.filter((result):result is typeof result&{error:string}=>'error'in result)
    if(errors.length)setCompatibilityError(errors.map(result=>result.error).join(' '))
  }

  function getMatchLocationText(match:Match){
    const location=match.shared_place_name||'Shared place'
    const score=compatibilityScores[match.id]
    if(score===undefined)return location
    return `${location} · ${score===null?'Compatibility unavailable':`${score}% compatibility`}`
  }

  function clearActiveMatch(){
    olderMessagesRequest.current+=1
    profileRequest.current+=1
    setActive(null)
    setMessages([])
    setMessagesLoading(false)
    setMessagesLoadedFor(null)
    setHasOlderMessages(false)
    setOlderMessagesLoading(false)
    setOlderMessagesError('')
    setOpeningLines([])
    setDraft('')
    setEmojiPickerOpen(false)
    setMatchProfile(null)
    setMatchProfileLoading(false)
    setMatchProfileError('')
  }

  useEffect(()=>{loadMatches()},[refreshKey])

  useEffect(()=>{
    if(!emojiPickerOpen)return
    function handlePointerDown(event:PointerEvent){
      const target=event.target as Node
      if(!emojiPickerRef.current?.contains(target)&&!emojiButtonRef.current?.contains(target)){
        setEmojiPickerOpen(false)
      }
    }
    function handleKeyDown(event:KeyboardEvent){
      if(event.key==='Escape'){
        setEmojiPickerOpen(false)
        emojiButtonRef.current?.focus()
      }
    }
    document.addEventListener('pointerdown',handlePointerDown)
    document.addEventListener('keydown',handleKeyDown)
    return ()=>{
      document.removeEventListener('pointerdown',handlePointerDown)
      document.removeEventListener('keydown',handleKeyDown)
    }
  },[emojiPickerOpen])

  useEffect(()=>{
    if(!active){
      setMessagesLoading(false)
      return
    }
    let cancelled=false
    async function loadMessages(){
      setMessagesLoading(true)
      setMessagesLoadedFor(null)
      setHasOlderMessages(false)
      setOlderMessagesError('')
      const {data,error}=await supabase!.from('messages')
        .select('*')
        .eq('match_id',active!.id)
        .order('created_at',{ascending:false})
        .order('id',{ascending:false})
        .limit(messagePageSize+1)
      if(cancelled)return
      if(error){
        setMsg(error.message)
        setMessages([])
        setMessagesLoading(false)
        return
      }
      const page=(data||[]) as Message[]
      setMessages(page.slice(0,messagePageSize).reverse())
      setHasOlderMessages(page.length>messagePageSize)
      setMessagesLoadedFor(active!.id)
      setMessagesLoading(false)
      const readResult=await supabase!.from('messages')
        .update({read_at:new Date().toISOString()})
        .eq('match_id',active!.id)
        .neq('sender_id',user.id)
        .is('read_at',null)
      if(cancelled)return
      if(readResult.error)setMsg(readResult.error.message)
      else await loadMatches()
    }
    loadMessages()
    const channel=supabase!.channel(`match:${active.id}`)
      .on('postgres_changes',{event:'INSERT',schema:'public',table:'messages',filter:`match_id=eq.${active.id}`},payload=>{
        setMessages(current=>current.some(message=>message.id===(payload.new as Message).id)
          ?current
          :[...current,payload.new as Message])
      })
      .on('postgres_changes',{event:'UPDATE',schema:'public',table:'matches',filter:`id=eq.${active.id}`},payload=>{
        const endedMatch=payload.new as {ended_at:string|null}
        if(!endedMatch.ended_at)return
        setMsg(`${active!.other_first_name} ended this match.`)
        clearActiveMatch()
        void loadMatches()
      })
      .subscribe()
    return ()=>{
      cancelled=true
      supabase!.removeChannel(channel)
    }
  },[active?.id,user.id])

  async function loadOlderMessages(){
    if(!active||!messages.length||olderMessagesLoading)return
    const oldest=messages[0]
    const matchId=active.id
    const requestId=++olderMessagesRequest.current
    setOlderMessagesLoading(true)
    setOlderMessagesError('')
    try{
      const {data,error}=await supabase!.from('messages')
        .select('*')
        .eq('match_id',matchId)
        .or(`created_at.lt.${oldest.created_at},and(created_at.eq.${oldest.created_at},id.lt.${oldest.id})`)
        .order('created_at',{ascending:false})
        .order('id',{ascending:false})
        .limit(messagePageSize+1)
      if(requestId!==olderMessagesRequest.current)return
      if(error){
        setOlderMessagesError(error.message)
        return
      }
      const page=(data||[]) as Message[]
      const older=page.slice(0,messagePageSize).reverse()
      if(older.length){
        const log=messageLogRef.current
        if(log)pendingScrollAdjustment.current={scrollHeight:log.scrollHeight,scrollTop:log.scrollTop}
        setMessages(current=>[...older,...current])
      }
      setHasOlderMessages(page.length>messagePageSize)
    }catch(error){
      if(requestId===olderMessagesRequest.current){
        setOlderMessagesError(error instanceof Error?error.message:'Unable to load older messages.')
      }
    }finally{
      if(requestId===olderMessagesRequest.current)setOlderMessagesLoading(false)
    }
  }

  function trackMessageLogScroll(){
    const log=messageLogRef.current
    if(!log)return
    shouldStickToBottom.current=log.scrollHeight-log.scrollTop-log.clientHeight<=72
  }

  useEffect(()=>{
    if(!active){
      setSocialLinks(null)
      setSocialLinksLoading(false)
      setSocialLinksError('')
      return
    }
    let cancelled=false
    async function loadSocialLinks(){
      setSocialLinksLoading(true)
      setSocialLinksError('')
      try{
        const {data,error}=await supabase!.rpc('get_match_social_links',{match_uuid:active!.id})
        if(cancelled)return
        if(error){
          setSocialLinks(null)
          setSocialLinksError(error.message)
          return
        }
        const links=(data||[])[0] as MatchSocialLinks|undefined
        if(!links){
          setSocialLinks(null)
          setSocialLinksError('Social profiles are not available for this match.')
          return
        }
        setSocialLinks(links)
      }catch(error){
        if(cancelled)return
        setSocialLinks(null)
        setSocialLinksError(error instanceof Error?error.message:'Unable to load social profiles.')
      }finally{
        if(!cancelled)setSocialLinksLoading(false)
      }
    }
    void loadSocialLinks()
    return ()=>{cancelled=true}
  },[active?.id])

  function selectMatch(match:Match){
    if(active?.id===match.id)return
    olderMessagesRequest.current+=1
    shouldStickToBottom.current=true
    pendingScrollAdjustment.current=null
    profileRequest.current+=1
    setActive(match)
    setMatchProfile(null)
    setMatchProfileLoading(false)
    setMatchProfileError('')
    setSocialLinks(null)
    setSocialLinksLoading(true)
    setSocialLinksError('')
    setMessages([])
    setMessagesLoading(true)
    setMessagesLoadedFor(null)
    setHasOlderMessages(false)
    setOlderMessagesLoading(false)
    setOlderMessagesError('')
    setOpeningLines(chooseOpeningLines())
    setDraft('')
    setEmojiPickerOpen(false)
    setMsg('')
  }

  async function viewProfile(){
    if(!active)return
    const matchId=active.id
    const requestId=++profileRequest.current
    setMatchProfile(null)
    setMatchProfileLoading(true)
    setMatchProfileError('')
    try{
      const {data,error}=await supabase!.rpc('get_match_profile',{match_uuid:matchId})
      if(requestId!==profileRequest.current)return
      if(error){
        setMatchProfileError(error.message)
        return
      }
      const profile=(data||[])[0] as ViewableProfile|undefined
      if(!profile){
        setMatchProfileError('This profile is no longer available for the match.')
        return
      }
      setMatchProfile(profile)
    }catch(error){
      if(requestId!==profileRequest.current)return
      setMatchProfileError(error instanceof Error?error.message:'Unable to load this profile.')
    }finally{
      if(requestId===profileRequest.current)setMatchProfileLoading(false)
    }
  }

  function fillComposerWithOpeningLine(line:string){
    const input=composerRef.current
    if(!input)return
    setDraft(line.slice(0,1000))
    setEmojiPickerOpen(false)
    requestAnimationFrame(()=>{
      input.focus()
      input.setSelectionRange(line.length,line.length)
    })
  }

  function insertEmoji(emoji:string){
    const input=composerRef.current
    if(!input)return
    const start=input.selectionStart??draft.length
    const end=input.selectionEnd??start
    const next=`${draft.slice(0,start)}${emoji}${draft.slice(end)}`
    if(next.length>1000)return
    setDraft(next)
    setEmojiPickerOpen(false)
    requestAnimationFrame(()=>{
      input.focus()
      const cursor=start+emoji.length
      input.setSelectionRange(cursor,cursor)
    })
  }

  function toggleEmojiPicker(){
    setEmojiPickerOpen(open=>!open)
  }

  function closeEmojiPickerAndFocusComposer(){
    setEmojiPickerOpen(false)
    requestAnimationFrame(()=>composerRef.current?.focus())
  }

  function handleComposerKeyDown(event:ReactKeyboardEvent<HTMLInputElement>){
    if(event.key==='Escape'&&emojiPickerOpen){
      event.preventDefault()
      closeEmojiPickerAndFocusComposer()
    }
  }

  async function send(e:FormEvent<HTMLFormElement>){
    e.preventDefault()
    if(!active)return
    const body=draft.trim()
    if(!body)return
    setBusy(true)
    const {error}=await supabase!.from('messages').insert({match_id:active.id,sender_id:user.id,body})
    setBusy(false)
    if(error)setMsg(error.message)
    else{
      setDraft('')
      setEmojiPickerOpen(false)
      requestAnimationFrame(()=>composerRef.current?.focus())
    }
  }

  async function block(){
    if(!active||!confirm(`Block ${active.other_first_name}? You will no longer see or message each other.`))return
    setBusy(true)
    const {error}=await supabase!.from('blocks').insert({blocker_id:user.id,blocked_id:active.other_user_id})
    setBusy(false)
    if(error){
      setMsg(error.message)
      return
    }
    setMsg(`${active.other_first_name} has been blocked.`)
    olderMessagesRequest.current+=1
    profileRequest.current+=1
    setActive(null)
    setMessages([])
    setMessagesLoadedFor(null)
    setHasOlderMessages(false)
    setOlderMessagesLoading(false)
    setOlderMessagesError('')
    setOpeningLines([])
    setDraft('')
    setEmojiPickerOpen(false)
    setMatchProfile(null)
    setMatchProfileLoading(false)
    setMatchProfileError('')
    await loadMatches()
  }

  async function unmatch(){
    if(!active||!confirm(
      `Unmatch ${active.other_first_name}? This ends your chat and meetup access. Message history is retained for safety records. You may see each other in Discover and match again later with a fresh chat.`
    ))return
    const formerMatch=active
    setBusy(true)
    const {error}=await supabase!.rpc('unmatch',{match_uuid:formerMatch.id})
    setBusy(false)
    if(error){
      setMsg(error.message)
      return
    }
    setMsg(`You unmatched ${formerMatch.other_first_name}. You may see each other in Discover again.`)
    clearActiveMatch()
    setReporting(false)
    await loadMatches()
  }

  return <section className="panel matches">
    <h2>Matches & chat</h2>
    {compatibilityError&&<p className="hangout-ranking-error" role="alert">Compatibility estimates are unavailable: {compatibilityError}</p>}
    <div className="match-layout">
      <nav aria-label="Matches"><ul>
        {matches.map(match=><li key={match.id}>
          <button className={active?.id===match.id?'selected':''} onClick={()=>selectMatch(match)}>
            <MatchAvatar url={match.other_photo_url} name={match.other_first_name} size="list"/>
            <span className="match-list-name">{match.other_first_name}</span>
            {Number(match.unread_count)>0&&<b>{match.unread_count}</b>}
            <small>{match.shared_place_name||'Shared place'}</small>
          </button>
        </li>)}
      </ul></nav>
      <div className="chat">{active?<><div className="chat-head">
        <div>
          <div className="chat-head-person">
            <MatchAvatar url={active.other_photo_url} name={active.other_first_name} size="header"/>
            <div>
              <h3>{active.other_first_name}</h3>
              <small>{getMatchLocationText(active)}</small>
            </div>
          </div>
          {socialLinksLoading&&<small className="match-social-status" role="status">Loading social profiles…</small>}
          {socialLinksError&&<small className="match-social-error" role="alert">{socialLinksError}</small>}
          {socialLinks&&!socialLinksLoading&&!socialLinksError&&(()=>{
            const links=[
              {label:'Facebook',url:socialLinks.facebook_url},
              {label:'Instagram',url:socialLinks.instagram_url},
              {label:'TikTok',url:socialLinks.tiktok_url},
            ].filter((link):link is {label:string;url:string}=>Boolean(link.url))
            return links.length
              ?<nav className="match-social-links" aria-label={`${active.other_first_name}'s social profiles`}>
                {links.map(link=><a href={link.url} key={link.label} target="_blank" rel="noopener noreferrer">{link.label}</a>)}
              </nav>
              :<small className="match-social-status">No social profiles shared.</small>
          })()}
          {matchProfileError&&<small className="match-profile-error" role="alert">{matchProfileError}</small>}
        </div>
        <div className="chat-head-actions">
          <button type="button" onClick={()=>{void viewProfile()}} disabled={matchProfileLoading}>
            {matchProfileLoading?'Loading profile…':'View profile'}
          </button>
          <button type="button" onClick={()=>setReporting(true)} disabled={busy}>Report</button>
          <button type="button" onClick={block} disabled={busy}>Block</button>
          <button type="button" onClick={unmatch} disabled={busy}>Unmatch</button>
        </div>
      </div>
      {hasOlderMessages&&<div className="message-history-control">
        <button type="button" className="secondary" onClick={()=>void loadOlderMessages()} disabled={olderMessagesLoading||messagesLoading}>
          {olderMessagesLoading?'Loading older messages…':'Load older messages'}
        </button>
      </div>}
      {olderMessagesError&&<p className="message-history-error" role="alert">{olderMessagesError}</p>}
      <div ref={messageLogRef} className="log" role="log" aria-live="polite" onScroll={trackMessageLogScroll}>
        {messagesLoading?<p role="status">Loading messages…</p>:
          messages.map(message=><p key={message.id} className={message.sender_id===user.id?'mine':''}><span>{message.body}</span></p>)}
      </div>
      {!messagesLoading&&messagesLoadedFor===active.id&&messages.length===0&&openingLines.length>0&&<div className="opening-lines" role="group" aria-label="Conversation starters">
        <p>Not sure how to start? Try one of these:</p>
        <div>
          {openingLines.map(line=><button type="button" key={line} onClick={()=>fillComposerWithOpeningLine(line)} disabled={busy}>{line}</button>)}
        </div>
      </div>}
      <form className="composer" onSubmit={send}>
        <label className="sr-only" htmlFor="body">Message</label>
        <input
          ref={composerRef}
          id="body"
          name="body"
          maxLength={1000}
          value={draft}
          onChange={event=>setDraft(event.target.value)}
          onKeyDown={handleComposerKeyDown}
          placeholder="Write a respectful message…"
          autoComplete="off"
          disabled={busy}
        />
        <div className="composer-emoji">
          <button
            ref={emojiButtonRef}
            type="button"
            className="composer-emoji-toggle"
            aria-label="Add emoji"
            aria-expanded={emojiPickerOpen}
            aria-controls="chat-emoji-picker"
            onClick={toggleEmojiPicker}
            disabled={busy}
          >
            <Smile size={20} aria-hidden="true"/>
          </button>
          {emojiPickerOpen&&<div
            ref={emojiPickerRef}
            id="chat-emoji-picker"
            className="composer-emoji-picker"
            role="dialog"
            aria-label="Choose an emoji"
          >
            <div className="composer-emoji-grid">
              {chatEmojis.map(emoji=><button
                type="button"
                key={emoji}
                aria-label={`Add ${emoji}`}
                onClick={()=>insertEmoji(emoji)}
              >{emoji}</button>)}
            </div>
          </div>}
        </div>
        <button className="primary" disabled={busy}>Send</button>
      </form></>:<p>Select a match to start chatting.</p>}</div>
    </div>
    <p className="status" aria-live="polite">{msg}</p>
    {active&&reporting&&<ReportDialog
      matchId={active.id}
      reportedUserId={active.other_user_id}
      reportedName={active.other_first_name}
      userId={user.id}
      onClose={()=>setReporting(false)}
    />}
    {matchProfile&&<ProfileDialog person={matchProfile} onClose={()=>setMatchProfile(null)}/>}
  </section>
}
