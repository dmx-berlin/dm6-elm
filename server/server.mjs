import { createServer } from 'node:http'
import { WebSocketServer } from 'ws'
import { openDB } from 'idb'
import setGlobalVars from 'indexeddbshim/src/node.js'

// import { builtinModules } from 'node:module'
// console.log(builtinModules)

/* IndexedDB */

const dbDir = process.env.DB_DIR
const dbName = 'dm6-elm'
const docsStore = 'docs'
const imagesStore = 'images'

globalThis.location = {origin: 'dmx.berlin'}  // IndexedDB relies on `location` for security
setGlobalVars(globalThis, {                   // defines global `indexedDB` variable, for `idb`
  databaseBasePath: dbDir                     // defaults to current working dir if undefined
})

const dbPromise = openDB(dbName, 1, {
  upgrade(db) {
    console.log('🔷 Creating object stores "%s", "%s"', docsStore, imagesStore)
    db.createObjectStore(docsStore)
    db.createObjectStore(imagesStore)
  }
})

/* WebSocketServer */

const port = process.env.PORT || 8080
const host = '127.0.0.1'
const server = createServer()
const wss = new WebSocketServer({server})

wss.on('connection', async (socket, request) => {
  const docId = new URL(request.url, 'http://localhost').searchParams.get('docId')
  console.log(`🔷 Peer connected (${wss.clients.size} total)`, docId)

  socket.docId = docId                // associate socket with document

  // Note: message handler is registered *before* initial full document push (see below).
  // Otherwise the server might miss the full document as pushed by *client*.
  socket.on('message', (data, isBinary) => {
    // Note: "data" as passed by `ws` library is always a Node.js Buffer
    let jsonStr
    let binary    // only initialized for binary messages, a `Buffer`
    if (isBinary) {
      const jsonLength = data.readUInt16LE()
      jsonStr = data.subarray(2, 2 + jsonLength)
      binary = data.subarray(2 + jsonLength)
    } else {
      jsonStr = data
    }
    // Note: if JSON.parse argument is not a String JS applies toString(). Node.js's Buffer
    // implements toString() and interprets the bytes as UTF-8 encoded string.
    const env = JSON.parse(jsonStr)      // "envelope"
    if (handle(docId, env, binary)) {
      broadcastExcept(socket, data, isBinary)
    }
  })

  socket.on('close', () => {
    console.log(`🔷 Peer disconnected (${wss.clients.size} total)`)
  })

  // synchronization: push full document initially
  initialPush(socket)
})

server.listen(port, host, () => {
  console.log('🔷 dm6-elm relay server listening on ws://%s:%d', host, port)
  console.log('🔷 database files are stored in %s', dbDir || process.cwd())
})

// env: the message envelope, a {kind, ...} Object.
// binary: optional, a Buffer
function handle(docId, env, binary) {
  if (env.kind === 'ops') {
    console.log('🔸 Incoming <- %d ops (%s)', env.ops.length, docId)
    store(docId, env.ops)
    return true
  } else if (env.kind === 'img') {
    console.log('🔸 Incoming <- image %s %s (%s)', env.imageId, env.type, docId)
    storeImage(docId, env.imageId, env.type, binary)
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
      // The `ws` library picks the frame type from the value: a Buffer (what the `message`
      // event gives us) would go out as a BINARY frame, which the browser then delivers as
      // a Blob — and our JSON-only protocol chokes on `JSON.parse("[object Blob]")`.
      // Sending a string on the other hand makes it a text frame, delivered to the browser
      // as a String. Anyways, our broadcast passes the received data as is (always a Buffer),
      // so we explicitly restore the received `isBinary` flag as well.
      socket.send(data, {binary: isBinary})
      p++
    }
  }
  console.log(`🔸 Broadcasting to ${p}/${wss.clients.size} peers`)
}

async function initialPush(socket) {
  const docId = getDocId(socket)
  const doc = {
    kind: 'doc',    // for the full document a dedicated payload kind is needed ### explain
    ops: await getDoc(docId)
  }
  console.log('🔸 Pushing full document %s (%d ops)', docId, doc.ops.length)
  socket.send(JSON.stringify(doc))    // payload is String, will send TEXT frame
  //
  pushAllImages(socket)
}

async function pushAllImages(socket) {
  const docId = getDocId(socket)
  const keys = await getAllImageKeys(docId)
  console.log('🔸 Pushing %d images', keys.length)
  keys.forEach(async ([docId, imageId]) => {
    const blob = await getImage(docId, imageId)
    const env = {kind: 'img', imageId, type: blob.type}
    const jsonStr = JSON.stringify(env)
    const header = Uint16Array.of(jsonStr.length)
    console.log('      %s %s', imageId, env.type)
    socket.send(new Blob([header, jsonStr, blob]))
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
  const db = await dbPromise
  const ops = await db.getAll(docsStore, docKeyRange(docId))
  console.log('🔸 Fetching document %s (%d ops)', docId, ops.length)
  return ops
}

// Returns a promise for an image blob
async function getImage(docId, imageId) {
  const db = await dbPromise
  const {type, data} = await db.get(imagesStore, [docId, imageId])
  return new Blob([data], {type})
}

// Returns a promise for an array of [docId, imageId] arrays
async function getAllImageKeys(docId) {
  const db = await dbPromise
  return db.getAllKeys(imagesStore, docKeyRange(docId))
}

async function store(docId, ops) {
  console.log('🔸 Storing %d ops', ops.length)
  const db = await dbPromise
  const tx = db.transaction(docsStore, 'readwrite')
  // using `put` (instead `add`) for idempotent persistence
  ops.forEach(op => {
    tx.store.put(op, [docId, op.id[0], op.id[1]])
  })
  return tx.done
}

// type: the image's MIME type (String)
async function storeImage(docId, imageId, type, data) {
  console.log('🔸 Storing image %s %s', imageId, type)
  const db = await dbPromise
  // Note: `indexeddbshim` can't serialize a Node.js Blob, so we store the type independently
  db.put(imagesStore, {type, data}, [docId, imageId])
}

function docKeyRange(docId) {
  return IDBKeyRange.bound(
    [docId],       // Our key format: ["docId", seqNr, "replicaId"]. In IndexedDB key order ...
    [docId, []]    // numbers are lower than arrays, so every seqNr is lower than [].
  )
}
