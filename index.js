import { Elm } from './src/Main.elm'
import image from './js/image'
import store from './js/store'
import ws from './js/ws'
import zip from './js/zip'
import { openDB } from 'idb'

// ID generator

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

const app = Elm.Main.init({
  flags: [
    await launchState(),
    location.hash,
    idGenerator()
  ]
})

image.init(app, dbPromise)
zip.init(app)

async function launchState() {
  const docIdFromUrl = getDocId(location.hash)
  const docIdFromDB = await store.getLocal('last-doc-id')

  let replicaId = sessionStorage.getItem('replica-id')
  if (!replicaId) {
    replicaId = 'r-' + randomId()
    sessionStorage.setItem('replica-id', replicaId)
  }
  const docId = docIdFromUrl || docIdFromDB     // may be null
  const docState = docId ? await store.getLocal(docId) : null
  const doc = docState ? await store.getDoc(docId) : null
  const docList = await store.getDocList()

  return {
    replicaId, docId, docState, doc, docList
  }
}

// Storage

app.ports.store.subscribe(([docId, docState, doc]) => {
  if (doc.kind !== 'ops') {
    throw '❌ store: invalid doc'
  }
  store.put(docId, docState, doc)
})

app.ports.storeLastDocId.subscribe(docId => {
  store.putLastDocId(docId)
})

// Documents

app.ports.newDoc.subscribe(() => {
  store.deleteLastDocId()   // forces "5️⃣ Empty doc" launch
  location = '/'            // relaunches without any (docId) hash
})

app.ports.shareDoc.subscribe(docId => {
  const url = location.origin + '/#' + docId
  navigator.clipboard.writeText(url)
  showToast()
})

function showToast() {
  const toast = document.createElement('div')
  toast.textContent = 'Copied!'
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

app.ports.initWebsocket.subscribe(docId => {
  ws.init(docId, messageHandler)
})

function messageHandler(env) {
  if (env.kind === 'ops') {
    app.ports.incoming.send(env)
  } else if (env.kind === 'doc') {
    env.kind = 'ops'
    app.ports.incomingDoc.send(env)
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

app.ports.setHash.subscribe(hash => {
  location.hash = hash    // creates browser history entry
})

app.ports.reload.subscribe(() => {
  location.reload()
})

// returns docId (string) or undefined
function getDocId(hash) {
  const val = hash.substr(1)
  if (val.startsWith('d-')) {
    return val
  }
}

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
