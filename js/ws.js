import store from './store'

export default {
  init, send
}

const HOST = '127.0.0.1'
const PORT = 8080
const URL = `ws://${HOST}:${PORT}`
const HEARTBEAT_INTERVAL = 25 * 1000     // 25s
const DEV = true

let resolve
const ready = new Promise((_resolve, reject) => {   // ### FIXME: unset on close
  resolve = _resolve
})

let ws
let docId
let messageHandler
let heartbeatTimer

function init(_docId, _messageHandler) {
  docId = _docId
  messageHandler = _messageHandler
  document.addEventListener('visibilitychange', onVisibilityChange)
  connect()
}

/**
 * Sends a message to the server.
 *
 * @param   message   the message to be sent (arbitrary type). Will be serialized as JSON.
 * @param   blob      optional, will be sent together with message as one binary frame.
 */
async function send(message, blob) {
  await ready
  DEV && console.log('🔸 ws.send', message)
  let env
  if (blob) {
    const jsonStr = JSON.stringify(message)
    const header = Uint16Array.of(jsonStr.length)
    env = new Blob([header, jsonStr, blob])
  } else {
    env = JSON.stringify(message)
  }
  ws.send(env)
}

function onVisibilityChange() {
  DEV && console.log('🔸 ws.onVisibilityChange', document.visibilityState, new Date())
  if (document.visibilityState === 'hidden') {
    // mobile browsers often kill background sockets anyway
    close()
  } else {
    connect()
  }
}

function connect() {
  const params = new URLSearchParams({docId})
  const url = `${URL}?${params}`
  DEV && console.log('🔸 ws.connect', url)
  ws = new WebSocket(url)
  ws.onopen = async e => {
    DEV && console.log('🔸 ws.onopen')
    resolve()
    startHeartbeat()
    // synchronization: send full document initially
    const doc = await store.getDoc(docId)
    send(doc)
  }
  ws.onmessage = async e => {
    if (e.data instanceof Blob) {
      const buffer = await e.data.arrayBuffer()
      const view = new DataView(buffer)
      const jsonLength = view.getUint16(0, true)  // true=little-endian, platform default
      const jsonBuffer = new Uint8Array(buffer, 2, jsonLength)
      const jsonStr = new TextDecoder().decode(jsonBuffer)
      const env = JSON.parse(jsonStr)
      const blob = new Blob([new Uint8Array(buffer, 2 + jsonLength)]) // ### TODO: set blob type
      DEV && console.log('🔸 ws.onmessage', env, blob)
      messageHandler(env, blob)
    } else {
      const env = JSON.parse(e.data)
      DEV && console.log('🔸 ws.onmessage', env)
      messageHandler(env)
    }
  }
  ws.onclose = e => {
    DEV && console.log('🔸 ws.onclose, reason:', e.reason)
    cleanup()
  }
  ws.onerror = e => {
    DEV && console.warn('🔸 ws.onerror', e)
  }
}

function startHeartbeat() {
  heartbeatTimer = setInterval(ping, HEARTBEAT_INTERVAL)
}

function stopHeartbeat() {
  clearInterval(heartbeatTimer)
}

function ping() {
  send({kind: 'ping'})
}

function close() {
  ws.close()
}

function cleanup() {
  stopHeartbeat()
}
