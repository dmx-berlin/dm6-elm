
Storage
=======

ops
---

["d-jh23", 45, "r-u56f"]  | ...
...


local
-----

"last-doc-id" | "d-jh23"

"d-jh23"      | { "boxId": "5845",                    \ represented in
                  "tool": {"lineStyle": "Cornered"}   / running Model
                }

"d-k4i6"      | { "boxId": ...
...


Logic
=====

Launch
------

URL w/ docId
  Doc exists locally 1️⃣
    -> Elm.init <- replicaId ☑️, docId ☑️ (read from hash), doc ☑️
    -> init model (replicaId, docId, doc)
    -> store model (docId)❓
    -> RUNNING
  Doc does not exist locally 2️⃣
    -> Elm.init <- replicaId ☑️, docId ☑️ (read from hash), doc ❌
    -> init model (replicaId, docId, empty doc❗️)
    -> store model (docId)❓
    -> FETCHING -> doc populated through initial server push ☑️
URL w/o docId
  DB exists 4️⃣
    -> Elm.init <- replicaId ☑️, docId ☑️ (read from local DB), doc ☑️
    -> init model (replicaId, docId, doc)
    -> RUNNING
  No DB 3️⃣
    -> Elm.init <- replicaId ☑️, ❌, ❌
    -> BOOTSTRAPPING (wait for IDs)
      -> replicaId ☑️, docId ☑️
      -> create default doc ☑️
      -> store model❓
      -> RUNNING

                                     LocalDocState
                 LaunchState         -------------
                 --------------------------------------
1️⃣ Local doc     replicaId   docId   boxId   tool   ops
2️⃣ Remote doc    replicaId   docId   *       *      -       # ops initial server push
3️⃣ Empty doc     replicaId   -       -       -      -       # ops default document

                                     * could initialize boxId/tool from query params


