import { createClient } from 'npm:@supabase/supabase-js@2'

const chunkSize = 100

function jsonResponse(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

function constantTimeEqual(left: string, right: string) {
  const leftBytes = new TextEncoder().encode(left)
  const rightBytes = new TextEncoder().encode(right)
  let difference = leftBytes.length ^ rightBytes.length
  const length = Math.max(leftBytes.length, rightBytes.length)
  for (let index = 0; index < length; index += 1) {
    difference |= (leftBytes[index] || 0) ^ (rightBytes[index] || 0)
  }
  return difference === 0
}

async function collectObjectPaths(client: ReturnType<typeof createClient>, bucket: string, userId: string) {
  const paths: string[] = []
  const folders = [userId]
  while (folders.length) {
    const folder = folders.pop()!
    let offset = 0
    while (true) {
      const { data, error } = await client.storage.from(bucket).list(folder, {
        limit: 100,
        offset,
        sortBy: { column: 'name', order: 'asc' },
      })
      if (error) throw new Error(`${bucket} storage listing failed: ${error.message}`)
      const entries = data || []
      for (const entry of entries) {
        const path = `${folder}/${entry.name}`
        if (entry.id === null) folders.push(path)
        else paths.push(path)
      }
      if (entries.length < 100) break
      offset += entries.length
    }
  }
  return paths
}

async function removeUserObjects(client: ReturnType<typeof createClient>, bucket: string, userId: string) {
  const paths = await collectObjectPaths(client, bucket, userId)
  for (let offset = 0; offset < paths.length; offset += chunkSize) {
    const { error } = await client.storage.from(bucket).remove(paths.slice(offset, offset + chunkSize))
    if (error) throw new Error(`${bucket} storage removal failed: ${error.message}`)
  }
}

Deno.serve(async (request: Request) => {
  if (request.method !== 'POST') return jsonResponse(405, { error: 'Use POST.' })
  const configuredSecret = Deno.env.get('ACCOUNT_DELETION_WORKER_SECRET') || ''
  const providedSecret = request.headers.get('x-worker-secret') || ''
  if (configuredSecret.length < 32) {
    return jsonResponse(500, { error: 'Worker secret is not configured securely.' })
  }
  if (!configuredSecret || !providedSecret || !constantTimeEqual(configuredSecret, providedSecret)) {
    return jsonResponse(401, { error: 'Unauthorized.' })
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse(500, { error: 'Worker is not configured.' })
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  })
  const { data: claimed, error: claimError } = await supabase.rpc('claim_account_deletions', {
    batch_size: 20,
  })
  if (claimError) return jsonResponse(500, { error: 'Unable to claim deletion requests.' })

  let completed = 0
  let failed = 0
  for (const requestRow of claimed || []) {
    const requestId = requestRow.request_id as string
    const userId = requestRow.user_id as string | null
    const claimToken = requestRow.claim_token as string
    try {
      if (userId) {
        await removeUserObjects(supabase, 'profile-photos', userId)
        await removeUserObjects(supabase, 'identity-documents', userId)

        const { error: prepareError } = await supabase.rpc('prepare_account_deletion', {
          target_request_id: requestId,
          target_claim_token: claimToken,
        })
        if (prepareError) throw new Error(`Evidence anonymization failed: ${prepareError.message}`)

        const { error: deleteError } = await supabase.auth.admin.deleteUser(userId)
        if (deleteError && !/\b(not found|does not exist|user not found)\b/i.test(deleteError.message)) {
          throw new Error(`Auth account deletion failed: ${deleteError.message}`)
        }
      }

      const { data: didComplete, error: completeError } = await supabase.rpc('complete_account_deletion', {
        target_request_id: requestId,
        target_claim_token: claimToken,
      })
      if (completeError || didComplete !== true) {
        throw new Error(`Completion could not be recorded${completeError ? `: ${completeError.message}` : '.'}`)
      }
      completed += 1
    } catch (error) {
      const message = error instanceof Error ? error.message : 'Deletion attempt failed.'
      try {
        const { error: failureRecordError } = await supabase.rpc('mark_account_deletion_failed', {
          target_request_id: requestId,
          target_claim_token: claimToken,
          failure_message: message,
        })
        if (failureRecordError) console.error('Unable to record a deletion worker failure.')
      } catch {
        console.error('Unable to reach the deletion failure recorder.')
      }
      failed += 1
    }
  }

  return jsonResponse(200, { claimed: (claimed || []).length, completed, failed })
})
