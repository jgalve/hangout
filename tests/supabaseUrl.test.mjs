import assert from 'node:assert/strict'
import test from 'node:test'
import {isAllowedSupabaseUrl} from '../src/lib/supabaseUrl.js'

test('allows HTTPS Supabase endpoints and local HTTP endpoints',()=>{
  assert.equal(isAllowedSupabaseUrl('https://project.supabase.co'),true)
  assert.equal(isAllowedSupabaseUrl('http://localhost:54321'),true)
  assert.equal(isAllowedSupabaseUrl('http://127.0.0.1:54321'),true)
  assert.equal(isAllowedSupabaseUrl('http://[::1]:54321'),true)
})

test('rejects insecure non-local, unsupported, and malformed endpoints',()=>{
  assert.equal(isAllowedSupabaseUrl('http://project.supabase.co'),false)
  assert.equal(isAllowedSupabaseUrl('http://192.168.1.10:54321'),false)
  assert.equal(isAllowedSupabaseUrl('ftp://project.supabase.co'),false)
  assert.equal(isAllowedSupabaseUrl('not-a-url'),false)
})
