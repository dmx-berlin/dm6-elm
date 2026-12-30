export default { init, send }

const HEARTBEAT_INTERVAL = 25 * 1000    // interval between pings, 25s
const PORT = 8080                       // websocket port on dev machine
const LOG = false                        // switch console logging

let resolve
const ready = new Promise((_resolve, reject) => {     // ### TODO: renew promise on close?
  resolve = _resolve
})

let docId
let openHandler
let messageHandler
//
let ws
let heartbeatTimer
//
// auto-reconnect
const MIN_DELAY = 1             // in seconds
const MAX_DELAY = 32            // in seconds
let disableReconnect = false    // unexpected close (false) / intentional close (true)
let reconnectTimer              // a scheduled reconnect, used for cancellation
let delay                       // reconnect delay in seconds, doubled with each attempt
resetDelay()

function init(_docId, _openHandler, _messageHandler) {
  docId = _docId
  openHandler = _openHandler
  messageHandler = _messageHandler
  document.addEventListener('visibilitychange', onVisibilityChange)
  connect()
}

/**
 * Sends a message to the server.
 * If only `message` is given a *text* frame is sent.
 * If `blob` is given too, both the message and the blob are packed together and sent as one 
 * *binary* frame.
 *
 * @param   message   mandatory, will be serialized as JSON.
 * @param   blob      optional, will be sent together with the message as one binary frame.
 */
async function send(message, blob) {
  await ready
  LOG && console.log('🔸 ws.send', message)
  const jsonStr = JSON.stringify(message)
  let env
  if (blob) {
    const header = Uint16Array.of(jsonStr.length)
    env = new Blob([header, jsonStr, blob])
  } else {
    env = jsonStr
  }
  ws.send(env)
}

function onVisibilityChange() {
  LOG && console.log('🔸 ws.onVisibilityChange', document.visibilityState, new Date())
  if (document.visibilityState === 'hidden') {
    // don't use any resources when in background
    clearTimeout(reconnectTimer)    // cancel an already scheduled reconnect
    disableReconnect = true         // disable auto-reconnect for this intentional close
    close()
  } else {
    disableReconnect = false
    connect()
  }
}

function connect() {
  const url = wsUrl()
  LOG && console.log('🔸 ws.connect', url)
  ws = new WebSocket(url)
  ws.onopen = async e => {
    LOG && console.log('🔸 ws.onopen')
    resolve()
    startHeartbeat()
    openHandler(docId)
    resetDelay()
  }
  // Note: for text/binary messages the browser's WebSocket passes String/Blob respectively.
  // A binary message as sent by DM6 Elm relay server has 3 parts: 1) a 16-bit field: length
  // of metadata, 2) JSON metadata, 3) binary payload e.g. image data.
  ws.onmessage = async e => {
    let jsonStr
    let binary
    if (e.data instanceof Blob) {
      const buffer = await e.data.arrayBuffer()
      // Note: we interpret the 16-bit "length" field in little-endian order.
      // The original message might be created at two spots:
      // - Client-side, see send() above (as called by image.js when the user picks an image).
      // - Server-side, see pushAllImages() (as part of initial document push).
      // Both spots use Uint16Array directly, not `DataView`, so byte order is platform
      // dependent. As all relevant platforms use little-endian, we set the `littleEndian` flag
      // explicitly (default is false, the Network byte order).
      const jsonLength = new DataView(buffer).getUint16(0, true)    // true=little-endian
      const jsonBuffer = new Uint8Array(buffer, 2, jsonLength)
      jsonStr = new TextDecoder().decode(jsonBuffer)
      binary = new Uint8Array(buffer, 2 + jsonLength)
    } else {
      jsonStr = e.data
    }
    const env = JSON.parse(jsonStr)
    LOG && console.log('🔸 ws.onmessage', env)
    messageHandler(env, binary)
  }
  ws.onclose = e => {
    LOG && console.log('🔸 ws.onclose, reason: %s', e.reason)
    cleanup()
    reconnect()
  }
  ws.onerror = e => {
    LOG && console.warn('🔸 ws.onerror, readyState: %d', e.target.readyState)
  }
}

/**
 * Schedules a reconnect, unless disabled.
 */
function reconnect() {
  if (disableReconnect) {
    LOG && console.log('🔸 ws.reconnect disabled')
  } else {
    if (delay < MAX_DELAY) {
      delay = 2 * delay
    }
    const _delay = delay * Math.random()    // add jitter
    LOG && console.log('🔸 ws.reconnect in %s seconds ...', _delay.toFixed(1))
    reconnectTimer = setTimeout(connect, 1000 * _delay)
  }
}

function wsUrl() {
  const { protocol, hostname } = location
  let u
  if (hostname === 'localhost') {
    u = `ws://127.0.0.1:${PORT}`
  } else {
    const p = protocol === 'https:' ? 'wss:' : 'ws:'
    u = `${p}//${hostname}/ws`
  }
  const params = new URLSearchParams({docId})
  return `${u}?${params}`
}

function resetDelay() {
  delay = MIN_DELAY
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
