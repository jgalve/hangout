import { createClient } from 'npm:@supabase/supabase-js@2'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Content-Type': 'application/json',
}
const recentAuthWindowSeconds = 15 * 60

function respond(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders })
}

function getBearerToken(request: Request) {
  const authorization = request.headers.get('authorization') || ''
  const match = authorization.match(/^Bearer\s+(.+)$/i)
  return match?.[1] || null
}

function decodeJwtPayload(token: string): Record<string, unknown> | null {
  try {
    const encoded = token.split('.')[1]
    if (!encoded) return null
    const base64 = encoded.replace(/-/g, '+').replace(/_/g, '/')
    const padded = base64.padEnd(Math.ceil(base64.length / 4) * 4, '=')
    const payload = JSON.parse(atob(padded))
    return typeof payload === 'object' && payload !== null ? payload : null
  } catch {
    return null
  }
}

Deno.serve(async (request: Request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  if (request.method !== 'POST') return respond(405, { error: 'Use POST.' })

  const token = getBearerToken(request)
  if (!token) return respond(401, { error: 'Sign in to continue.' })

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !serviceRoleKey) {
    return respond(500, { error: 'Account deletion is not configured.' })
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  })
  const { data: userData, error: authError } = await supabase.auth.getUser(token)
  if (authError || !userData.user) return respond(401, { error: 'Your session is invalid. Sign in again.' })
  const userId = userData.user.id

  let payload: unknown
  try {
    payload = await request.json()
  } catch {
    return respond(400, { error: 'Request must be valid JSON.' })
  }
  if (typeof payload !== 'object' || payload === null || Array.isArray(payload)) {
    return respond(400, { error: 'Request must be a JSON object.' })
  }
  const action = (payload as { action?: unknown }).action
  if (action !== 'request' && action !== 'status') {
    return respond(400, { error: 'Choose request or status.' })
  }

  if (action === 'request') {
    const claims = decodeJwtPayload(token)
    const authTime = Number(claims?.auth_time)
    const now = Math.floor(Date.now() / 1000)
    if (
      !Number.isFinite(authTime)
      || !Number.isInteger(authTime)
      || claims?.sub !== userId
      || authTime > now + 60
      || now - authTime > recentAuthWindowSeconds
    ) {
      return respond(401, { error: 'For security, sign out and sign in again before continuing.' })
    }
  }

  if (action === 'request') {
    const { data, error } = await supabase.rpc('request_account_deletion', {
      target_user_id: userId,
    })
    if (error) return respond(400, { error: error.message })
    const result = Array.isArray(data) ? data[0] : null
    return respond(200, {
      requestId: result?.request_id,
      state: result?.state,
      scheduledFor: result?.scheduled_for,
    })
  }

  const { data, error } = await supabase.rpc('get_account_deletion_status', {
    target_user_id: userId,
  })
  if (error) return respond(400, { error: error.message })
  const result = Array.isArray(data) ? data[0] : null
  return respond(200, {
    requestId: result?.request_id ?? null,
    state: result?.state ?? null,
    requestedAt: result?.requested_at ?? null,
    scheduledFor: result?.scheduled_for ?? null,
    completedAt: result?.completed_at ?? null,
  })
})
