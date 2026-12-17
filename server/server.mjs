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

const dbPromise = openDB(dbName, 1, {
  upgrade(db) {
    console.log('🔸 Creating object store "%s"', docsStore)
    db.createObjectStore(docsStore)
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

  // Note: register message handler *before* initial full document push (see below).
  // Otherwise the server might miss the full document as pushed by *client*.
  socket.on('message', data => {
    const env = JSON.parse(data)      // "envelope"
    if (env.kind === 'ops') {
      console.log('🔸 Incoming <- %d ops (%s)', env.ops.length, docId)
      store(docId, env.ops)
      broadcastExcept(socket, docId, data)
    } else if (env.kind === 'ping') {
      console.log('🔸 Incoming <- %o (%s)', env, docId)
      // no-op
    } else {
      throw `❌ Invalid incoming message (kind="${env.kind}")`
    }
  })

  socket.on('close', () => {
    console.log(`🔸 Peer disconnected (${wss.clients.size} total)`)
  })

  // synchronization: initial full document push
  const doc = await getDoc(docId)
  socket.send(JSON.stringify(doc))    // payload is String (not Buffer), force TEXT not required
})

server.listen(PORT, HOST, () => {
  console.log(`dm6-elm relay server listening on ws://${HOST}:${PORT}`)
})

function broadcastExcept(sender, docId, payload) {
  let p = 0
  for (const socket of wss.clients) {
    if (socket !== sender && getDocId(socket) === docId && socket.readyState === socket.OPEN) {
      // Force a TEXT frame. The `ws` library picks the frame type from the
      // value: a Buffer (what the `message` event gives us) would go out as a
      // BINARY frame, which the browser then delivers as a Blob — and our
      // JSON-only protocol chokes on `JSON.parse("[object Blob]")`. Sending a
      // string makes it a text frame, delivered to the browser as a string.
      socket.send(payload, {binary: false})
      p++
    }
  }
  console.log(`🔸 Sending to ${p}/${wss.clients.size} peers`)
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
  const range = IDBKeyRange.bound(
    [docId],        // Our key format: ["docId", seqNr, "replicaId"]. In IndexedDB key order
    [docId, []]     // numbers are lower than arrays, so every seqNr is lower than [].
  )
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
  // use `put` (instead `add`) for idempotent persistence
  ops.forEach(op => tx.store.put(op, [docId, op.id[0], op.id[1]]))
  return tx.done
}
