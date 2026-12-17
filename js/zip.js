import { zip, unzip, strToU8, strFromU8 } from 'fflate'
import { u8, setHash } from './util'
import store from './store'
import image from './image'

export default {
  init
}

function init(app) {
  setupImportPort(app)
  setupExportPort(app)
}

// Import Document (from zip file)

function setupImportPort(app) {
  const input = document.createElement('input')
  input.type = 'file'
  input.accept = '.zip'
  input.style.display = 'none'
  input.addEventListener('change', async () => {
    const zipData = await u8(input.files[0])
    const content = await readZipFile(zipData)
    const meta = content.meta
    const docId = meta.docId
    await store.put(docId, meta.docState, content.doc)
    await Promise.all(
      content.images.map(
        ({id, blob}) => image.storeImage(docId, id, blob)   // TODO: create single tx?
      )
    )
    setHash(docId)
  })
  document.body.appendChild(input)
  app.ports.importDoc.subscribe(() => {
    input.value = ''    // allow re-selecting same file
    input.click()
  })
}

// Reads a zip file and returns a representation of its contents, that is a promise for an
// object {meta, doc, images: [{id, blob}]}
function readZipFile(zipData) {
  return new Promise((resolve, reject) => {
    unzip(zipData, (err, entries) => {
      if (err) {
        reject(err)
        return
      }
      const content = {images: []}
      Object.entries(entries).forEach(([path, data]) => {
        if (path === 'meta.json') {
          content.meta = JSON.parse(strFromU8(data))
        } else if (path === 'doc.json') {
          content.doc = JSON.parse(strFromU8(data))
        } else {
          const filename = path.split('/').pop()
          if (filename) {   // zip has folder entry "images/", filename is empty then
            const imageId = filename.split('.')[0]
            const blob = new Blob([data], {type: getMimeType(filename)})
            content.images.push({id: imageId, blob})
          }
        }
      })
      if (content.meta && content.doc) {
        resolve(content)
      } else {
        reject('❌ Wrong ZIP: meta.json or doc.json missing -> import aborted')
      }
    })
  })
}

// Export Document (to zip file)

function setupExportPort(app) {
  const anchor = document.createElement('a')
  anchor.download = 'dm6-elm-export.zip'
  anchor.style.display = 'none'
  document.body.appendChild(anchor)
  app.ports.exportDoc.subscribe(async docId => {
    const zipBlob = await createZip(docId)
    const url = URL.createObjectURL(zipBlob)
    anchor.href = url
    anchor.click()
    URL.revokeObjectURL(url)
  })
}

async function createZip(docId) {
  const meta = {
    docId,
    docState: await store.getMeta(docId)
  }
  const metaStr = JSON.stringify(meta)
  const docStr = JSON.stringify(await store.getDoc(docId))
  const content = {
    'meta.json': [strToU8(metaStr), {level: 6}],        // only compress the json
    'doc.json': [strToU8(docStr), {level: 6}],          // only compress the json
    'images': await imagesToZip(docId)
  }
  const zipData = await new Promise((resolve, reject) => {
    zip(content, {level: 0}, (err, data) => {           // don't compress the images
      if (err) reject(err)
      else resolve(data)
    })
  })
  return new Blob([zipData], {type: 'application/zip'})
}

// Loads all images of a doc and transforms them into {filename: imageU8} object,
// ready for being zipped. Returns a promise for that object.
async function imagesToZip(docId) {
  const keys = await image.getAllImageKeys(docId)
  const files = await Promise.all(
    keys.map(imageToZipEntry)
  )
  const images = files.reduce(
    (acc, [filename, imageU8]) => {
      acc[filename] = imageU8
      return acc
    }, {}
  )
  return images
}

async function imageToZipEntry([docId, imageId]) {
  const blob = await image.fetchImage(docId, imageId)
  const filename = imageId + '.' + mimeToExt(blob.type)
  console.log('🔸 zip.imageToZipEntry', blob.type, '->', filename)
  return [filename, await u8(blob)]
}

function getMimeType(filename) {
  return 'image/' + getExtension(filename)
}

function getExtension(filename) {
  const i = filename.lastIndexOf('.')
  return i > 0 ? filename.slice(i + 1) : ''
}

function mimeToExt(mimeType) {
  return mimeType.split('/')[1]
}
