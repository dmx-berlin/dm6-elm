export default { init, upgrade, getMeta, getDoc, getDocList, put, putLastDocId, deleteMeta,
  deleteDoc }
export { docKeyRange }

const metaStore = 'meta'
const docsStore = 'docs'

let dbPromise

function init(_dbPromise) {
  dbPromise = _dbPromise
}

function upgrade(db) {
  console.log('🔸 store.createObjectStore "%s", "%s"', metaStore, docsStore)
  db.createObjectStore(metaStore)
  db.createObjectStore(docsStore)
}

// returns value from `meta` store or null
async function getMeta(key) {
  const db = await dbPromise
  return await db.get(metaStore, key) || null
}

async function getDoc(docId) {
  const db = await dbPromise
  const doc = {
    kind: 'ops',
    ops: await db.getAll(docsStore, docKeyRange(docId))
  }
  console.log('🔸 store.getDoc', docId, doc)
  return doc
}

async function getDocList() {
  const db = await dbPromise
  const tx = db.transaction(metaStore)
  const range = IDBKeyRange.bound('d-', 'd-|')
  const docIds = await tx.store.getAllKeys(range)
  return Promise.all(docIds.map(
    async docId => ({
      id: docId,
      name: (await tx.store.get(docId)).name
    })
  ))
}

async function put(docId, docState, doc) {
  console.log('🔸 store.put', doc, docState)
  if (doc.kind !== 'ops') {
    throw '❌ store.put: invalid doc'
  }
  const db = await dbPromise
  //
  // store doc state
  db.put(metaStore, docState, docId)
  //
  // store doc
  const tx = db.transaction(docsStore, 'readwrite')
  doc.ops.forEach(op => {
    const key = [docId, op.id[0], op.id[1]]
    tx.store.put(op, key)     // using `put` (instead `add`) for idempotent persistence
  })
  return tx.done
}

async function putLastDocId(docId) {
  console.log('🔸 store.putLastDocId', docId)
  const db = await dbPromise
  db.put(metaStore, docId, 'last-doc-id')
}

async function deleteMeta(key) {
  console.log('🔸 store.deleteMeta', key)
  const db = await dbPromise
  db.delete(metaStore, key)
}

async function deleteDoc(docId) {
  console.log('🔸 store.deleteDoc', docId)
  const db = await dbPromise
  const tx = db.transaction(docsStore, 'readwrite')
  const keys = await tx.store.getAllKeys(docKeyRange(docId))
  keys.forEach(key => {
    tx.store.delete(key)
  })
}

function docKeyRange(docId) {
  return IDBKeyRange.bound(
    [docId],       // Our key format: ["docId", seqNr, "replicaId"]. In IndexedDB key order ...
    [docId, []]    // numbers are lower than arrays, so every seqNr is lower than [].
  )
}
