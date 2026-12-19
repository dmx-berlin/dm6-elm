import { createServer } from 'node:http'
import { WebSocketServer } from 'ws'
import { openDB } from 'idb'
import setGlobalVars from 'indexeddbshim/src/node.js'

// import { builtinModules } from 'node:module'
// console.log(builtinModules)

/* IndexedDB */

globalThis.location = {origin: 'dmx.berlin'}  // IndexedDB relies on `location` for security
setGlobalVars()                               // defines global `indexedDB` variable, for `idb`

const dbName = 'dm6-elm'
const docsStore = 'docs'
const imagesStore = 'images'

const dbPromise = openDB(dbName, 1, {
  upgrade(db) {
    console.log('🔸 Creating object stores "%s", "%s"', docsStore, imagesStore)
    db.createObjectStore(docsStore)
    db.createObjectStore(imagesStore)
  }
})

/* WebSocketServer */

const PORT = process.env.PORT || 8080
const HOST = '127.0.0.1'

const server = createServer()
const wss = new WebSocketServer({server})

wss.on('connection', async (socket, request) => {
  const docId = new URL(request.url, 'http://localhost').searchParams.get('docId')
  console.log(`🔸 Peer connected (${wss.clients.size} total)`, docId)

  socket.docId = docId                // associate socket with document

  // Note: message handler is registered *before* initial full document push (see below).
  // Otherwise the server might miss the full document as pushed by *client*.
  socket.on('message', (data, isBinary) => {
    // Note: "data" as passed by `ws` library is always a Node.js Buffer
    let jsonStr
    let blob      // only initialized for binary messages
    if (isBinary) {
      const jsonLength = data.readUInt16LE()
      jsonStr = data.subarray(2, 2 + jsonLength)
      blob = data.subarray(2 + jsonLength)    // ### FIXME: create real Blob and set type
    } else {
      jsonStr = data
    }
    if (handle(docId, jsonStr, blob)) {
      broadcastExcept(socket, data, isBinary)
    }
  })

  socket.on('close', () => {
    console.log(`🔸 Peer disconnected (${wss.clients.size} total)`)
  })

  // synchronization: initial full document push
  initialPush(socket)
})

server.listen(PORT, HOST, () => {
  console.log(`dm6-elm relay server listening on ws://${HOST}:${PORT}`)
})

function handle(docId, jsonStr, blob) {
  // Note: if JSON.parse argument is not a String JS applies toString(). Node.js's Buffer
  // implements toString() and interprets the bytes as UTF-8 encoded string.
  const env = JSON.parse(jsonStr)      // "envelope"
  if (env.kind === 'ops') {
    console.log('🔸 Incoming <- %d ops (%s)', env.ops.length, docId)
    store(docId, env.ops)
    return true
  } else if (env.kind === 'img') {
    console.log('🔸 Incoming <- image %s (%s)', env.imageId, docId)
    storeImage(docId, env.imageId, blob)
    return true
  } else if (env.kind === 'ping') {
    console.log('🔸 Incoming <- %o (%s)', env, docId)
    // no-op
  } else {
    throw `❌ Invalid incoming message (kind="${env.kind}")`
  }
}

function broadcastExcept(sender, data, isBinary) {
  const docId = getDocId(sender)
  let p = 0
  for (const socket of wss.clients) {
    if (socket !== sender && getDocId(socket) === docId && socket.readyState === socket.OPEN) {
      // Force a TEXT frame. The `ws` library picks the frame type from the value: a Buffer
      // (what the `message` event gives us) would go out as a BINARY frame, which the browser
      // then delivers as a Blob — and our JSON-only protocol chokes on
      // `JSON.parse("[object Blob]")`. Sending a string makes it a text frame, delivered to the
      // browser as a string. ### FIXDOC
      socket.send(data, {binary: isBinary})
      p++
    }
  }
  console.log(`🔸 Broadcasting to ${p}/${wss.clients.size} peers`)
}

async function initialPush(socket) {
  const docId = getDocId(socket)
  const doc = await getDoc(docId)
  console.log('🔸 Pushing full document %s (%d ops)', docId, doc.ops.length)
  socket.send(JSON.stringify(doc))    // payload is String (not Buffer), force TEXT not required
  //
  pushAllImages(socket)
}

async function pushAllImages(socket) {
  const docId = getDocId(socket)
  const keys = await getAllImageKeys(docId)
  console.log('🔸 Pushing %d images', keys.length)
  keys.forEach(async ([docId, imageId]) => {
    const imgBlob = await fetchImage(docId, imageId)
    const env = {kind: 'img', imageId}
    const jsonStr = JSON.stringify(env)
    const header = Uint16Array.of(jsonStr.length)
    const blob = new Blob([header, jsonStr, imgBlob])
    socket.send(blob)   // ### FIXME: add blob type to JSON metadata
  })
}

function getDocId(socket) {
  const docId = socket.docId
  if (!docId) {
    throw '❌ No "docId" in socket'
  }
  return docId
}

/* DB */

async function getDoc(docId) {
  const range = docKeyRange(docId)
  const db = await dbPromise
  const doc = {
    kind: 'doc',    // for document bootstrapping a dedicated payload kind is needed
    ops: await db.getAll(docsStore, range)
  }
  console.log('🔸 Fetching document %s (%d ops)', docId, doc.ops.length)
  return doc
}

async function store(docId, ops) {
  console.log('🔸 Storing %d ops', ops.length)
  const db = await dbPromise
  const tx = db.transaction(docsStore, 'readwrite')
  // using `put` (instead `add`) for idempotent persistence
  ops.forEach(op => tx.store.put(op, [docId, op.id[0], op.id[1]]))
  return tx.done
}

// Returns a promise for an image blob
async function fetchImage(docId, imageId) {
  const db = await dbPromise
  return db.get(imagesStore, [docId, imageId])
}

// Returns an array of [docId, imageId] arrays
async function getAllImageKeys(docId) {
  const range = docKeyRange(docId)
  const db = await dbPromise
  return db.getAllKeys(imagesStore, range)
}

async function storeImage(docId, imageId, blob) {
  console.log('🔸 Storing image')
  const db = await dbPromise
  db.put(imagesStore, blob, [docId, imageId])
}

function docKeyRange(docId) {
  return IDBKeyRange.bound(
    [docId],       // Our key format: ["docId", seqNr, "replicaId"]. In IndexedDB key order ...
    [docId, []]    // numbers are lower than arrays, so every seqNr is lower than [].
  )
}
