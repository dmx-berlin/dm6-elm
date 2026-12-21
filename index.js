import { Elm } from './src/Main.elm'
import image from './js/image'
import store from './js/store'
import { setHash } from './js/util'
import ws from './js/ws'
import zip from './js/zip'
import { openDB } from 'idb'

// ID Generator

const ID_LENGTH = 12
const POOL_SIZE = 20    // should correspond with src/Config.elm `idPoolSize`
const ALPHA = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_."

// IndexedDB

const dbName = 'dm6-elm'
const dbPromise = openDB(dbName, 1, {
  upgrade(db) {
    image.upgrade(db)
    store.upgrade(db)
  }
})

// Init Elm app

store.init(dbPromise)
const launchState = await getLaunchState()

const app = Elm.Main.init({
  flags: [
    launchState,
    location.hash,
    idGenerator()
  ]
})

image.init(app, dbPromise, launchState.docId)
zip.init(app)

async function getLaunchState() {
  let replicaId = sessionStorage.getItem('replica-id')
  if (!replicaId) {
    replicaId = 'r-' + randomId()
    sessionStorage.setItem('replica-id', replicaId)
  }
  //
  // docId from URL has precedence
  const docIdFromUrl = getDocId(location.hash)              // may be undefined
  const docIdFromDB = await store.getMeta('last-doc-id')    // may be null
  const docId = docIdFromUrl || docIdFromDB                 // may be null
  const docState = docId && await store.getMeta(docId)      // may be null
  const doc = docState && await store.getDoc(docId)         // may be null
  const docList = await store.getDocList()
  //
  // can pass null to Elm, but not undefined
  return {
    replicaId, docId, docState, doc, docList
  }
}

// returns docId (string) or undefined
function getDocId(hash) {
  const val = hash.substr(1)
  if (val.startsWith('d-')) {
    return val
  }
}

// Storage

app.ports.store.subscribe(([docId, docState, doc]) => {
  store.put(docId, docState, doc)
})

app.ports.storeLastDocId.subscribe(docId => {
  store.putLastDocId(docId)
})

// Documents

app.ports.newDoc.subscribe(newDoc)

app.ports.shareDoc.subscribe(docId => {
  const url = location.origin + '/#' + docId
  navigator.clipboard.writeText(url)
  showToast()
})

app.ports.deleteDoc.subscribe(async docId => {
  store.deleteMeta(docId)
  store.deleteDoc(docId)
  image.deleteDoc(docId)
  const docList = await store.getDocList()
  console.log('------->', docList)
  if (docList.length) {
    const altDocId = docList[0].id    // navigate to first best alternative document
    console.log('--->', altDocId)
    setHash(altDocId)
  } else {
    console.log('---> newDoc')
    newDoc()
  }
})

function newDoc() {
  store.deleteMeta('last-doc-id')     // force next launch into "3️⃣ Empty doc"
  location = '/'                      // relaunch without any (docId) hash
}

function showToast() {
  const toast = document.createElement('div')
  toast.textContent = 'URL copied!'
  Object.assign(toast.style, {
    position: 'absolute',
    top: '92px',
    left: '60px',
    backgroundColor: 'black',
    color: 'white',
    padding: '5px 10px 5px',
    borderRadius: '7px'
  })
  document.getElementById('tool-menu').appendChild(toast)
  toast.animate(
    {opacity: 0},
    {delay: 800, duration: 200}
  ).onfinish = () => toast.remove()
}

// WebSocket

let docId     // TODO: revise?

app.ports.initWebsocket.subscribe(_docId => {
  docId = _docId
  ws.init(_docId, initialSync, handleMessage)
})

async function initialSync(docId) {
  // send full document including images
  ws.send(await store.getDoc(docId))
  sendAllImages(docId)
}

async function sendAllImages(docId) {
  const keys = await image.getAllKeys(docId)
  console.log('🔸 sendAllImages: %d', keys.length)
  keys.forEach(async ([docId, imageId]) => {
    const blob = await image.get(docId, imageId)
    const env = {kind: 'img', imageId, type: blob.type}
    ws.send(env, blob)
  })
}

// `binary`: only passed for messages with a binary part, `Uint8Array`
function handleMessage(env, binary) {
  if (env.kind === 'ops') {
    app.ports.incoming.send(env)
  } else if (env.kind === 'doc') {
    env.kind = 'ops'
    app.ports.incomingDoc.send(env)
  } else if (env.kind === 'img') {
    const imageId = env.imageId
    const blob = new Blob([binary], {type: env.type})
    image.store(docId, imageId, blob)
    image.resolve(imageId, blob, app)
  } else {
    throw `❌ Invalid incoming message (kind="${env.kind}")`
  }
}

// Sync

app.ports.outgoing.subscribe(doc => {
  if (doc.kind !== 'ops') {
    throw '❌ outgoing: invalid doc'
  }
  ws.send(doc)
})

// Model-ready

app.ports.modelReady.subscribe(() => {
  requestAnimationFrame(registerScrollHandler)
})

function registerScrollHandler() {
  const main = document.getElementById('main')
  let timer
  main.addEventListener('scroll', () => {
    clearTimeout(timer)
    timer = setTimeout(() => {
      app.ports.onScroll.send({
        x: Math.round(main.scrollLeft),
        y: Math.round(main.scrollTop)
      })
    }, 200)   // debounce 200ms
  }, {passive: true})
}

// Navigation

window.addEventListener('hashchange', () => {
  app.ports.onHashChange.send(location.hash)
})

app.ports.setHash.subscribe(setHash)

app.ports.reload.subscribe(() => {
  location.reload()
})

// ID Generator

app.ports.idGenerator.subscribe(idCount => {
  app.ports.gotIds.send(
    idGenerator(idCount)
  )
})

function idGenerator(idCount = POOL_SIZE) {
  return Array.from({length: idCount}, randomId)
}

function randomId() {
  const bytes = crypto.getRandomValues(new Uint8Array(ID_LENGTH))
  return Array.from(bytes, b => ALPHA[b & 63]).join("")
}
