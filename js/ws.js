import store from './store'
import image from './image'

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
 * If only `message` is given a *text* frame is sent.
 * If `blob` is given too, both the message and the blob are packed together and sent as one 
 * *binary* frame.
 *
 * @param   message   mandatory, will be serialized as JSON.
 * @param   blob      optional, will be sent together with the message as one binary frame.
 */
async function send(message, blob) {
  await ready
  DEV && console.log('🔸 ws.send', message)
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
    send(await store.getDoc(docId))
    sendAllImages(docId)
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
    DEV && console.log('🔸 ws.onmessage', env)
    messageHandler(env, binary)
  }
  ws.onclose = e => {
    DEV && console.log('🔸 ws.onclose, reason:', e.reason)
    cleanup()
  }
  ws.onerror = e => {
    DEV && console.warn('🔸 ws.onerror', e)
  }
}

async function sendAllImages(docId) {
  const keys = await image.getAllKeys(docId)
  console.log('🔸 ws.sendAllImages: %d', keys.length)
  keys.forEach(async ([docId, imageId]) => {
    const blob = await image.get(docId, imageId)
    const env = {kind: 'img', imageId, type: blob.type}
    send(env, blob)
  })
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
