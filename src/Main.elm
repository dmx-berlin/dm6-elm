port module Main exposing (..)

import Box
import Config as C
import Console
import Dict
import Dispatch exposing (dispatch)
import Env exposing (Env)
import Feature.Crdt as Crdt
import Feature.Icon as Icon
import Feature.Id as Id
import Feature.Mouse as Mouse
import Feature.MouseDef as MouseDef
import Feature.Nav as Nav
import Feature.Search as Search
import Feature.Sel as Sel
import Feature.Text as Text
import Feature.Tool as Tool
import Feature.ToolDef as ToolDef
import Model exposing (Model, Msg(..), LocalDocState)
import ModelBase exposing (..)
import Outcome exposing (..)
import Renderer
import TopicMap.Controller as TMC
import TopicMap.TopicMap as TopicMap
import View

import Crdt.Doc as Doc

import Browser
import Html exposing (pre, text)
import Json.Decode as D
import Json.Encode as E
import String exposing (fromInt)



-- PORTS


port initWebsocket : Id -> Cmd msg -- docId

port modelReady : () -> Cmd msg

port store : (Id, E.Value, E.Value) -> Cmd msg -- docId, docState, doc

port storeLastDocId : Id -> Cmd msg -- docId

port outgoing : E.Value -> Cmd msg


-- incoming

port incomingDoc : (E.Value -> msg) -> Sub msg

port onScroll : (Point -> msg) -> Sub msg



-- MAIN


{- State collected from JS environment (local DB, URL), for handing over to Elm initialization.
-}
type alias LaunchState =
  { replicaId : String
  , docId : Maybe DocId             -- Nothing for 3️⃣ "Empty doc"
  , docState : Maybe LocalDocState  -- Nothing for 3️⃣ "Empty doc" and 2️⃣ "Remote doc"
  , doc : Maybe E.Value             -- Nothing for 3️⃣ "Empty doc" and 2️⃣ "Remote doc"
  , docList : DocList
  }


type AppState
  = Fetching String DocId String DocList (List Id) -- replicaId docId hash docList idPool
  | Running Model
  | Error String -- message


main : Program (E.Value, String, List Id) AppState Msg
main =
  Browser.document
    { init = init
    , view = view
    , update = update
    , subscriptions = always
        ( Sub.batch
            [ Crdt.sub, Text.sub, Nav.sub, Id.sub
            , incomingDoc GotDocument
            , onScroll Scrolled
            ]
        )
    }


init : (E.Value, String, List Id) -> (AppState, Cmd Msg)
init (launchState, hash, idPool) =
  case decode launchState of
    Ok {replicaId, docId, docState, doc, docList} ->
      case (docId, docState, doc) of
        (Just docId_, Just docState_, Just ops) ->
          let
            _ = Console.info "Main.init" "1️⃣ Local doc"
          in
          idPool
            |> initModel replicaId docId_ docState_ ops docList
            |> initCmd hash
            |> performOutcome
            |> Model.map Running
        (Nothing, Nothing, Nothing) ->
          let
            _ = Console.info "Main.init" "3️⃣ Empty doc"
          in
          idPool
            |> emptyModel replicaId docList
            |> emptyCmd hash
            |> performOutcome
            |> Model.map Running
        (Just docId_, Nothing, Nothing) ->
          let
            _ = Console.info "Main.init" "2️⃣ Remote doc"
          in
          ( Fetching replicaId docId_ hash docList idPool
          , initWebsocket (fromDocId docId_)
          )
        _ ->
          let
            _ = Console.logError "Main.init" "Unexpected LaunchState" (docId, docState, doc)
          in
          (Error "Unexpected LaunchState", Cmd.none)
    Err e ->
      let
        _ = Console.logError "Main.init" "Decoding LaunchState failed" e
      in
      (Error ("Decoding LaunchState failed: " ++ D.errorToString e), Cmd.none)


-- The commands for the "1️⃣ Local doc" case
initCmd : String -> Model -> Outcome
initCmd hash model =
  let
    docId = fromDocId model.docId
  in
  model
    |> Model.cmd (storeLastDocId docId)
    |> Model.mergeCmd (initWebsocket docId)
    |> Model.mergeCmd (modelReady ())
    |> Model.mapMerge restoreViewport
    |> Outcome.mapper (Nav.init hash)


-- The commands for the "3️⃣ Empty doc" case
emptyCmd : String -> Model -> Outcome
emptyCmd hash model =
  model
    |> initCmd hash
    -- Store just created empty doc, override Nav.init directive (possibly NoStore).
    -- For sending rely on WebSocket handshake ("initial send").
    -- ### FIXME: store/fetch-send synchronization?
    |> Outcome.mapDir (always (Directives StoreOnly NoUndo))


-- The commands for the "2️⃣ Remote doc" case
remoteCmd : String -> Model -> Outcome
remoteCmd hash model =
  model
    |> Nav.init hash
    |> Outcome.mergeCmd (storeLastDocId (fromDocId model.docId))
    |> Outcome.mergeCmd (modelReady ())
    |> Outcome.with restoreViewport
    -- Store just received doc, override Nav.init directive (possibly NoStore).
    -- Sending to server not required as just received from server.
    |> Outcome.mapDir (always (Directives StoreOnly NoUndo))


restoreViewport : Model -> Cmd Msg
restoreViewport =
  TopicMap.restoreViewport -- ### TODO: make it a hook, or move "scroll" field to Box type


{- Creates initial Model from database content.
Database content is passed separately: local state and synced state. ### FIXDOC
-}
initModel : String -> DocId -> LocalDocState -> E.Value -> DocList -> List Id -> Model
initModel replicaId docId docState ops docList idPool =
  case Crdt.decodeDoc ops replicaId of
    Just (doc, docModel, _) ->
      let
        lastStored = Doc.version doc
        model = Model.init docId docState doc docModel lastStored docList idPool
        bytes = model |> Console.toString |> String.length |> fromInt
        _ = Console.info "Main.initModel" ("decoded model: " ++ bytes ++ " bytes")
      in
      model
    Nothing ->
      let
        _ = Console.fail "Main.initModel" "Decoding CRDT document failed" ""
      in
      errorModel -- decoding failed -> creating local bootstrap model


{- GotDocument message handler: a document which does not yet exist locally (no ops, not local
doc state) has arrived from server. ### FIXDOC
-}
remoteDocument : String -> DocId -> E.Value -> String -> DocList -> List Id
                                                                          -> (AppState, Cmd Msg)
remoteDocument replicaId docId ops hash docList idPool =
  case Crdt.decodeDoc ops replicaId of
    Just (doc, docModel, version) ->
      let
        docState = LocalDocState docModel.rootBoxId ToolDef.init -- TODO: init via query params?
        docInfo = DocInfo docId docModel.name
        model = Model.init docId docState doc docModel version (docInfo :: docList) idPool
        bytes = model |> Console.toString |> String.length |> fromInt
        _ = Console.info "Main.remoteDocument" ("decoded model: " ++ bytes ++ " bytes")
      in
      model
        |> remoteCmd hash
        |> performOutcome
        |> Model.map Running
    Nothing ->
      let
        _ = Console.fail "Main.remoteDocument" "Decoding CRDT document failed" ""
      in
      (Error "Decoding CRDT document failed", Cmd.none)


{- Create initial Model when no database exists.
Populate it with default content, that is root topic/box + renderer specific model.
-}
emptyModel : String -> DocList -> List Id -> Model
emptyModel replicaId docList idPool =
  case idPool of
    docId_ :: rootId :: pool ->
      let
        docId = DocId ("d-" ++ docId_)
        docName = "Instance " ++ fromInt (List.length docList + 1)
        docInfo = DocInfo docId docName
        rootBoxId = BoxId (TopicId rootId)
        _ = Console.info "Main.emptyModel"
          {replicaId = replicaId, docId = docId, docName = docName, rootBoxId = rootId}
      in
      Model.empty replicaId docInfo rootBoxId (docInfo :: docList) pool
        |> defaultContent docName rootBoxId
        |> TopicMap.defaultContent
    _ ->
      Console.logError "Main.emptyModel" "Not enough IDs available" errorModel


{- Creates default content for newly created empty document.
Root topic, root box, store root box ID. ### Revise?
-}
defaultContent : String -> BoxId -> Model -> Model
defaultContent docName (BoxId topicId as rootBoxId) model =
  let
    -- root topic
    topicSize = TextSize (Size 0 0) (Size 0 0)
    rootTopic = Topic topicId Nothing C.rootBoxName topicSize []
    -- root box
    (itemSetId, model_) = Id.new model
    rootBox = Box rootBoxId itemSetId Dict.empty Renderer.default
  in
  model_
    |> Crdt.setName docName
    |> Crdt.setRootBoxId rootBoxId
    |> Crdt.createTopic rootTopic -- low-level call with given ID
    |> Box.createItemSet (ItemSet itemSetId [])
    |> Box.create rootBox


-- TODO: drop
errorModel : Model
errorModel =
  let
    docInfo = DocInfo (DocId "### ID") "### Name"
  in
  Model.empty "### ID" docInfo (BoxId (TopicId "### ID")) [] []



-- VIEW


view : AppState -> Browser.Document Msg
view appState =
  Browser.Document
    "DM6 Elm"
    ( case appState of
        Fetching _ _ _ _ _ ->
          []
        Running model ->
          View.running model
        Error message ->
          [ pre []
              [ text ("ERROR: " ++ message) ]
          ]
    )



-- UPDATE


update : Msg -> AppState -> (AppState, Cmd Msg)
update msg appState =
  let
    _ =
      case msg of
        Mouse (MouseDef.Move _) -> msg
        _ -> Console.infoGroup msg
  in
  case appState of
    Fetching replicaId docId hash docList idPool ->
      case msg of
        GotDocument doc ->
          remoteDocument replicaId docId doc hash docList idPool
        _ ->
          let
            _ = Console.logError "Main.update" "Unexpected message" msg
          in
          (Error "Unexpected message", Cmd.none)
    Running model ->
      let
        env = Env model dispatch
        outcome =
          case msg of
            -- box renderers
            TopicMap msg_ -> TMC.update msg_ env
            -- feature modules
            Crdt msg_ -> Crdt.update msg_ env
            Tool msg_ -> Tool.update msg_ env
            Text msg_ -> Text.update msg_ env
            Mouse msg_ -> Mouse.update msg_ env
            Search msg_ -> Search.update msg_ env
            Icon msg_ -> Icon.update msg_ env
            Nav msg_ -> Nav.update msg_ env
            Id msg_ -> Id.update msg_ env
            --
            GotDocument doc ->
              model
                |> Crdt.decodeDelta doc
            Scrolled pos ->
              model
                |> setScroll pos
                |> Outcome.withDir (Directives Store NoUndo)
            Cancel maybeTarget ->
              env
                |> cancelUI maybeTarget
            NoOp ->
              model
                |> Outcome.default
      in
      outcome
        |> Outcome.mergeCmd (Id.requestIds outcome.model)
        |> performOutcomeWith model
        |> Model.map Running
    Error _ ->
      (appState, Cmd.none)


{- Perform the directives described in an outcome.
Only used for bootstrap when there is no previous model (no undo possible).
-}
performOutcome : Outcome -> (Model, Cmd Msg)
performOutcome outcome =
  performOutcomeWith outcome.model outcome


{- Perform the directives described in an outcome.
In case of an Undo directive the previous model marks the begin of an undoable action.
-}
performOutcomeWith : Model -> Outcome -> (Model, Cmd Msg)
performOutcomeWith prevModel {model, cmd, directives} =
  let
    performUndo : Model -> Model
    performUndo model_ =
      case directives.undo of
        MarkSingle -> Crdt.markUndoSingle prevModel model_
        MarkBegin -> Crdt.markUndoBegin prevModel model_
        MarkEnd -> Crdt.markUndoEnd model_
        NoUndo -> model_


    performStorage : Model -> (Model, Cmd Msg)
    performStorage model_ =
      case directives.storage of
        Store -> store_ model_ True
        StoreOnly -> store_ model_ False
        NoStore -> (model_, cmd)


    store_ : Model -> Bool -> (Model, Cmd Msg)
    store_ model_ shouldSend =
      let
        (doc, model__) = Crdt.encodeDelta model_
      in
      ( model__
      , Cmd.batch
          [ cmd
          , store (fromDocId model__.docId, encodeDocState model__, doc)
          , if shouldSend then outgoing doc else Cmd.none
          ]
      )
  in
  model
    |> performUndo
    |> performStorage


--

cancelUI : Maybe Target -> Env -> Outcome
cancelUI maybeTarget env =
  env
    |> Env.map Icon.closePicker
    |> Env.map Search.closeMenu
    |> Env.map Tool.closeMenu
    |> cancelUIWith maybeTarget


cancelUIWith : Maybe Target -> Env -> Outcome
cancelUIWith maybeTarget ({model} as env) =
  let
    isTargeted =
      case maybeTarget of
        Just (T topicId as itemId, boxPath) ->
          Sel.isSelected itemId boxPath model ||
          Mouse.isHovered topicId boxPath model
        Just (A _ as itemId, boxPath) ->
          Sel.isSelected itemId boxPath model
        _ -> False
  in
  if isTargeted then
    env
      |> Env.outcome -- keep selection, hover state, and edit mode
  else
    env
      |> Env.map Sel.clear
      |> Env.map Mouse.clearHover -- TODO: needed?
      |> Text.leaveEdit


setScroll : Point -> Model -> Model
setScroll pos model =
  TopicMap.setScroll model.boxId pos model



-- JSON


{- Encodes the Model's LocalDocState to be stored in the `local` store.
-}
encodeDocState : Model -> E.Value
encodeDocState model =
  E.object
    [ ("name", E.string model.cache.name)
    , ("boxId", encodeBoxId model.boxId)
    -- feature modules
    , ("tool", ToolDef.encode model.tool)
    ]


decode : E.Value -> Result D.Error LaunchState
decode launchState =
  let
    launchStateDecoder =
      D.map5 LaunchState
        (D.field "replicaId" D.string)
        (D.field "docId" (D.nullable docIdDecoder))
        (D.field "docState" (D.nullable docStateDecoder))
        (D.field "doc" (D.nullable D.value))
        (D.field "docList" (D.list docInfoDecoder))


    docInfoDecoder : D.Decoder DocInfo
    docInfoDecoder =
      D.map2 DocInfo
        (D.field "id" docIdDecoder)
        (D.field "name" D.string)


    docStateDecoder : D.Decoder LocalDocState
    docStateDecoder =
      D.map2 LocalDocState
        (D.field "boxId" boxIdDecoder)
        (D.field "tool" ToolDef.decoder)


    docIdDecoder : D.Decoder DocId
    docIdDecoder =
      D.map DocId D.string
  in
  launchState
    |> D.decodeValue launchStateDecoder
