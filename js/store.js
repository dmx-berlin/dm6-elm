export default {
  init, upgrade, getLocal, getDoc, getDocList, put, putLastDocId, deleteLocal, deleteDoc,
  clear
}

const localStore = 'local'
const opsStore = 'ops'

let dbPromise

function init(_dbPromise) {
  dbPromise = _dbPromise
}

function upgrade(db) {
  console.log('🔸 store.createObjectStore', localStore, opsStore)
  db.createObjectStore(localStore)
  db.createObjectStore(opsStore)
}

// returns value from `local` store or null
async function getLocal(key) {
  const db = await dbPromise
  return await db.get(localStore, key) || null
}

async function getDoc(docId) {
  const db = await dbPromise
  const doc = {
    kind: 'ops',
    ops: await db.getAll(opsStore, keyRange(docId))
  }
  console.log('🔸 store.getDoc', docId, doc)
  return doc
}

async function getDocList() {
  const db = await dbPromise
  const tx = db.transaction(localStore)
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
  const db = await dbPromise
  //
  // store local state
  db.put(localStore, docState, docId)
  //
  // store doc
  const tx = db.transaction(opsStore, 'readwrite')
  doc.ops.forEach(op => {
    const key = [docId, op.id[0], op.id[1]]
    tx.store.put(op, key)     // use `put` (instead `add`) for idempotent persistence
  })
  return tx.done
}

async function putLastDocId(docId) {
  console.log('🔸 store.putLastDocId', docId)
  const db = await dbPromise
  db.put(localStore, docId, 'last-doc-id')
}

async function deleteLocal(key) {
  console.log('🔸 store.deleteLocal', key)
  const db = await dbPromise
  db.delete(localStore, key)
}

async function deleteDoc(docId) {
  console.log('🔸 store.deleteDoc', docId)
  const db = await dbPromise
  const tx = db.transaction(opsStore, 'readwrite')
  const keys = await tx.store.getAllKeys(keyRange(docId))
  keys.forEach(key => {
    tx.store.delete(key)
  })
}

function keyRange(docId) {
  return IDBKeyRange.bound(
    [docId],       // Our key format: ["docId", seqNr, "replicaId"]. In IndexedDB key order ...
    [docId, []]    // numbers are lower than arrays, so every seqNr is lower than [].
  )
}

async function clear() {
  const db = await dbPromise
  db.clear(localStore)
  db.clear(opsStore)
  db.clear('images')    // TODO: modularization
}
