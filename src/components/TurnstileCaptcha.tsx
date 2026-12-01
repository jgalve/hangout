import {useEffect,useRef,useState} from 'react'

type TurnstileOptions={
  sitekey:string
  size?:'compact'|'flexible'|'normal'
  appearance?:'always'|'execute'|'interaction-only'
  callback:(token:string)=>void
  'expired-callback'?:()=>void
  'error-callback'?:()=>void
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
        'error-callback':()=>{
          if(!active)return
          onTokenChange('')
          setError('The security check encountered an error. Please try again.')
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
