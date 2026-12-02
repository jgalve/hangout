import {useEffect,useRef,useState} from 'react'

type TurnstileOptions={
  sitekey:string
  size?:'compact'|'flexible'|'normal'
  appearance?:'always'|'execute'|'interaction-only'
  callback:(token:string)=>void
  'expired-callback'?:()=>void
  'error-callback'?:(errorCode:string|number)=>boolean
}

type TurnstileApi={
  render:(container:HTMLElement,options:TurnstileOptions)=>string
  remove:(widgetId:string)=>void
}

declare global {
  interface Window {
    turnstile?:TurnstileApi
  }
}

let turnstileScriptPromise:Promise<TurnstileApi>|null=null

function loadTurnstileScript(){
  if(window.turnstile)return Promise.resolve(window.turnstile)
  if(turnstileScriptPromise)return turnstileScriptPromise

  const script=document.createElement('script')
  script.src='https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit'
  script.async=true
  script.defer=true

  const pending=new Promise<TurnstileApi>((resolve,reject)=>{
    script.addEventListener('load',()=>{
      if(window.turnstile)resolve(window.turnstile)
      else{
        script.remove()
        reject(new Error('Turnstile did not initialize.'))
      }
    },{once:true})
    script.addEventListener('error',()=>{
      script.remove()
      reject(new Error('Turnstile could not load.'))
    },{once:true})
    document.head.appendChild(script)
  })

  turnstileScriptPromise=pending.catch(error=>{
    turnstileScriptPromise=null
    throw error
  })
  return turnstileScriptPromise
}

function getTurnstileErrorMessage(errorCode:string|number){
  const code=String(errorCode)
  if(['110100','110110','400020','400070'].includes(code)){
    return `The security check is misconfigured (error ${code}). Please contact support.`
  }
  if(code==='110200'){
    return `This website is not authorized for the security check (error ${code}). Please contact support.`
  }
  if(code==='400021'){
    return `The security check region does not match this website (error ${code}). Please contact support.`
  }
  if(code==='200500'){
    return `The security check could not load (error ${code}). Check your connection or browser settings, then retry.`
  }
  if(code==='110600'||code==='110620'){
    return `The security check timed out (error ${code}). Please retry it.`
  }
  if(code.startsWith('300')||code.startsWith('600')){
    return `The security check could not be completed (error ${code}). Try disabling browser extensions or using another network, then retry.`
  }
  return `The security check encountered an error (${code}). Please try again or reload the page.`
}

export function TurnstileCaptcha({
  siteKey,
  resetKey,
  onTokenChange,
  onRetry,
}:{siteKey:string;resetKey:number;onTokenChange:(token:string)=>void;onRetry:()=>void}){
  const containerRef=useRef<HTMLDivElement>(null)
  const [error,setError]=useState('')

  useEffect(()=>{
    if(!siteKey)return
    let active=true
    let widgetId:string|undefined
    setError('')

    void loadTurnstileScript().then(turnstile=>{
      if(!active||!containerRef.current)return
      widgetId=turnstile.render(containerRef.current,{
        sitekey:siteKey,
        size:'compact',
        appearance:'interaction-only',
        callback:token=>{
          if(!active)return
          setError('')
          onTokenChange(token)
        },
        'expired-callback':()=>{
          if(!active)return
          onTokenChange('')
          setError('The security check expired. Please retry it.')
        },
        'error-callback':errorCode=>{
          if(!active)return true
          onTokenChange('')
          setError(getTurnstileErrorMessage(errorCode))
          return true
        },
      })
    }).catch(()=>{
      if(!active)return
      onTokenChange('')
      setError('The security check could not load. Check your connection and try again.')
    })

    return ()=>{
      active=false
      if(widgetId)window.turnstile?.remove(widgetId)
    }
  },[siteKey,resetKey,onTokenChange])

  if(!siteKey)return null

  return <div className="turnstile-captcha">
    <div ref={containerRef}/>
    {error&&<>
      <div>
        <p className="turnstile-captcha-status" role="status">{error}</p>
        <button type="button" className="auth-link" onClick={onRetry}>Retry security check</button>
      </div>
    </>}
  </div>
}
