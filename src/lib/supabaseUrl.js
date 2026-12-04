const LOCAL_HOSTS = new Set(['localhost', '127.0.0.1', '[::1]'])

export function isAllowedSupabaseUrl(value) {
  try {
    const url = new URL(value)
    return url.protocol === 'https:' ||
      (url.protocol === 'http:' && LOCAL_HOSTS.has(url.hostname))
  } catch {
    return false
  }
}
