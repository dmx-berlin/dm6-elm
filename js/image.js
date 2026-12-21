import ws from './ws'
import { docKeyRange } from './store'
import { u8 } from './util'

export default {
  init, upgrade, getAllKeys, get, store, resolve, deleteDoc
}

let dbPromise

function init(app, _dbPromise, docId) {
  dbPromise = _dbPromise
  setupImagePickerPort(app)
  if (docId) {    // for launch case 3️⃣ "Empty doc" docId is null
    resolveAllImages(docId, app)
  }
}

// Image File Picker

function setupImagePickerPort(app) {
  const input = document.createElement('input')
  input.type = 'file'
  input.accept = 'image/*'
  input.style.display = 'none'
  input.addEventListener('change', async () => {
    const file = input.files[0]
    // Note: when populating the DB by import from zip file, there will be sole Blobs stored,
    // not Files. At the other hand when user inserts an image via file picker, it will give us
    // a File object. We want uniformly have Blobs in the DB. So we explicitly create a Blob
    // from File.
    const blob = await blobFromFile(file)
    const docId = input.dataset.docId
    const topicId = input.dataset.topicId
    const imageId = input.dataset.imageId
    app.ports.onImageFilePicked.send({topicId, imageId})
    store(docId, imageId, blob)         // don't need to wait for completion
    resolve(imageId, blob, app)
    ws.send({kind: 'img', imageId, type: blob.type}, blob)
  })
  document.body.appendChild(input)
  // ctx is a {docId, topicId, imageId} object
  app.ports.openImagePicker.subscribe(ctx => {
    console.log('🔸 image.openImagePicker', 'topicId', ctx.topicId, 'imageId', ctx.imageId)
    Object.assign(input.dataset, ctx)   // update value before clicking
    input.value = ''                    // allow re-selecting same file
    input.click()
  })
}

async function blobFromFile(file) {
  return new Blob([await u8(file)], {type: file.type})
}

// IndexedDB

const imagesStore = 'images'

function upgrade(db) {
  console.log('🔸 image.createObjectStore "%s"', imagesStore)
  db.createObjectStore(imagesStore)
}

/**
 * Returns a promise resolved once storage is complete.
 */
async function store(docId, imageId, blob) {
  console.log('🔸 image.store', imageId, blob)
  const db = await dbPromise
  return db.put(imagesStore, blob, [docId, imageId])
}

async function resolveAllImages(docId, app) {   // TODO: resolve selectively
  const keys = await getAllKeys(docId)
  console.log('🔸 image.resolveAllImages', keys)
  keys.forEach(async ([docId, imageId]) => {
    const blob = await get(docId, imageId)
    resolve(imageId, blob, app)
  })
}

/**
 * Returns a promise for an image Blob. It's type is the image's MIME type.
 */
async function get(docId, imageId) {
  const db = await dbPromise
  return db.get(imagesStore, [docId, imageId])
}

/**
 * Returns an array of [docId, imageId] arrays.
 */
async function getAllKeys(docId) {
  const range = docKeyRange(docId)
  const db = await dbPromise
  return db.getAllKeys(imagesStore, range)
}

/**
 * Sends a (imageId, blobURL) tupel through the `onImageUrlResolved` port.
 */
function resolve(imageId, blob, app) {
  app.ports.onImageUrlResolved.send(
    [imageId, URL.createObjectURL(blob)]
  )
}

async function deleteDoc(docId) {
  console.log('🔸 image.deleteDoc', docId)
  const db = await dbPromise
  const tx = db.transaction(imagesStore, 'readwrite')
  const keys = await tx.store.getAllKeys(docKeyRange(docId))
  keys.forEach(key => {
    tx.store.delete(key)
  })
}
