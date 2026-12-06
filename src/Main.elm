port module Main exposing (..)

import Box
import Config as C
import Console
import Dict
import Dispatch exposing (dispatch)
import Env exposing (Env)
import Feature.Crdt as Crdt
import Feature.CrdtDef as CrdtDef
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
import Shared.Events as Events
import TopicMap.Controller as TMC
import TopicMap.TopicMap as TopicMap

import Browser
import Html exposing (Html, div, text, br)
import Html.Attributes exposing (id, style)
import Json.Decode as D
import Json.Encode as E
import String exposing (fromInt, fromFloat)



-- PORTS


port initWebsocket : String -> Cmd msg -- "docId"

port modelReady : () -> Cmd msg

port store : (String, E.Value, E.Value) -> Cmd msg -- docId, docState, doc

port storeMeta : String -> Cmd msg -- "docId"

port outgoing : E.Value -> Cmd msg


-- incoming

port incomingDoc : (E.Value -> msg) -> Sub msg

port onScroll : (Point -> msg) -> Sub msg



-- MAIN


{- State compiled from environment (local DB, URL), for handing over to Elm initialization.
-}
type alias LaunchState =
  { replicaId : String
  , docId : Maybe String            -- Not available for `Bootstrap`
  , docState : Maybe LocalDocState  -- Not available for `Server` and `ServerBootstrap`
  , doc : Maybe E.Value             -- Not available for `Server` and `ServerBootstrap`
  }


type AppState
  = Fetching String String String (List Id) -- replicaId docId hash idPool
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
    Ok {replicaId, docId, docState, doc} ->
      case (docId, docState, doc) of
        (Just docId_, Just docState_, Just ops) ->
          let
            _ = Console.info "Main.init" "1️⃣ Local doc (Id from URL) / 4️⃣ (Id from DB)"
          in
          idPool
            |> initModel replicaId docId_ docState_ ops
            |> initCmd hash
            |> performOutcome
            |> Model.map Running
        (Nothing, Nothing, Nothing) ->
          let
            _ = Console.info "Main.init" "5️⃣ Empty doc"
          in
          idPool
            |> emptyModel replicaId
            |> emptyCmd hash
            |> performOutcome
            |> Model.map Running
        (Just docId_, Nothing, Nothing) ->
          let
            _ = Console.info "Main.init" "2️⃣ Remote doc"
          in
          ( Fetching replicaId docId_ hash idPool
          , initWebsocket docId_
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
      (Error "Decoding LaunchState failed", Cmd.none)


initCmd : String -> Model -> Outcome
initCmd hash model =
  model
    |> Model.with (initWebsocket << .docId)
    |> Model.mergeCmd (modelReady ())
    |> Outcome.mapper (Nav.init hash)


emptyCmd : String -> Model -> Outcome
emptyCmd hash model =
  model
    |> initCmd hash
    |> Outcome.mergeCmd (storeMeta model.docId)
    -- |> Outcome.withDir (Directives Store NoUndo) -- TODO: pushUrl stores anyways (next frame)


remoteCmd : String -> Model -> Outcome
remoteCmd hash model =
  model
    |> Nav.init hash
    |> Outcome.mergeCmd (storeMeta model.docId)
    |> Outcome.mergeCmd (modelReady ())
    |> Outcome.mapDir (always (Directives StoreDoc NoUndo)) -- override Nav.init directives


{- Creates initial Model from database content.
Database content is passed separately: local state and synced state. ### FIXDOC
-}
initModel : String -> String -> LocalDocState -> E.Value -> List Id -> Model
initModel replicaId docId docState ops idPool =
  case CrdtDef.decodeDoc ops replicaId of
    Just (doc, docModel) ->
      let
        model = Model.init docId docState doc docModel idPool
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
doc state) has arrived from server.
-}
remoteDocument : String -> String -> E.Value -> String -> List Id -> (AppState, Cmd Msg)
remoteDocument replicaId docId ops hash idPool =
  case CrdtDef.decodeDoc ops replicaId of
    Just (doc, docModel) ->
      let
        docState = LocalDocState docModel.rootBoxId ToolDef.init -- TODO: init via query params?
        model = Model.init docId docState doc docModel idPool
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
emptyModel : String -> List Id -> Model
emptyModel replicaId idPool =
  case idPool of
    docId :: rootId :: pool ->
      let
        documentId = "d-" ++ docId
        rootBoxId = BoxId (TopicId rootId)
        _ = Console.info "Main.emptyModel"
          {replicaId = replicaId, docId = documentId, rootBoxId = rootId}
      in
      Model.empty replicaId documentId rootBoxId pool
        |> defaultContent rootBoxId
        |> TopicMap.defaultContent
    _ ->
      Console.logError "Main.emptyModel" "Not enough IDs available" errorModel


{- Creates default content for newly created empty document.
Root topic, root box, store root box ID. ### Revise?
-}
defaultContent : BoxId -> Model -> Model
defaultContent (BoxId topicId as rootBoxId) model =
  let
    -- root topic
    topicSize = TextSize (Size 0 0) (Size 0 0)
    rootTopic = Topic topicId Nothing C.rootBoxName topicSize []
    -- root box
    (itemSetId, model_) = Id.new model
    rootBox = Box rootBoxId itemSetId Dict.empty Renderer.default
  in
  model_
    |> Crdt.createTopic rootTopic -- low-level call with given ID
    |> Crdt.setRootBoxId rootBoxId
    |> Box.createItemSet (ItemSet itemSetId [])
    |> Box.create rootBox


errorModel : Model
errorModel =
  Model.empty "### ID" "### ID" (BoxId (TopicId "### ID")) [] -- TODO



-- VIEW


view : AppState -> Browser.Document Msg
view appState =
  Browser.Document
    "DM6 Elm"
    ( case appState of
        Fetching _ _ _ _ ->
          []
        Running model ->
          [ div
              ( Events.globalMouseHandler
                ++ appStyle
              )
              [ div
                  headerStyle
                  ( [ viewMapTitle model
                    , viewSpacer
                    ]
                    ++ Tool.viewGlobalTools model
                    ++ Search.viewSearchResult model -- TODO: move to "main" for scroll along?
                  )
              , div
                  ( [ id "main" ]
                    ++ mainStyle
                  )
                  ( [ dispatch.view model.boxId [] model ] -- boxPath = []
                    ++ Tool.viewMapTools model
                  )
              ]
          , viewMeasure model
          ]
        Error message ->
          [ text ("ERROR: " ++ message) ]
    )


appStyle : Attrs Msg
appStyle =
  [ style "display" "flex"
  , style "flex-direction" "column"
  , style "height" "100%"
  , style "font-family" C.mainFont
  , style "user-select" "none"
  , style "-webkit-user-select" "none" -- Safari still needs vendor prefix
  ]


headerStyle : Attrs Msg
headerStyle =
  [ style "display" "flex"
  , style "align-items" "center"
  , style "gap" "10px"
  , style "height" <| fromInt C.appHeaderHeight ++ "px"
  , style "padding" "0 10px"
  , style "background-color" C.toolbarColor
  ]


viewMapTitle : Model -> Html Msg
viewMapTitle model =
  div
    mapTitleStyle
    [ text <| Box.mapTitle model ]


mapTitleStyle : Attrs Msg
mapTitleStyle =
  [ style "font-size" "26px"
  , style "font-weight" "bold"
  , style "overflow" "hidden"
  , style "text-overflow" "ellipsis"
  , style "white-space" "nowrap"
  ]


viewSpacer : Html Msg
viewSpacer =
  div
  [ style "flex-grow" "1" ]
  []


mainStyle : Attrs Msg
mainStyle =
  [ style "position" "relative"
  , style "flex-grow" "1"
  , style "overflow" "auto"
  ]


viewMeasure : Model -> Html Msg
viewMeasure model =
  div
    ( [ id "measure" ]
      ++ measureStyle
    )
    [ text model.text.measure
    , br [] []
    ]


measureStyle : Attrs Msg
measureStyle =
  [ style "position" "fixed"
  , style "visibility" "hidden"
  , style "white-space" "pre-wrap"
  , style "font-family" C.editorFont
  , style "font-size" <| fromInt C.contentFontSize ++ "px"
  , style "line-height" <| fromFloat C.topicLineHeight
  , style "padding" <| fromInt C.topicDetailPadding ++ "px"
  , style "width" <| fromInt C.topicDetailMaxWidth ++ "px"
  , style "min-width" <| fromInt (C.topicSize.w - C.topicSize.h) ++ "px"
  , style "max-width" "max-content"
  , style "border-width" <| fromInt C.topicBorderWidth ++ "px"
  , style "border-style" "solid"
  , style "box-sizing" "border-box"
  ]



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
    Fetching replicaId docId hash idPool ->
      case msg of
        GotDocument doc ->
          remoteDocument replicaId docId doc hash idPool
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
              let
                _ = Console.logError "Main.update"
                  "GotDocument at Running state -> not yet implemented" ""
              in
              env
                |> Env.outcome -- ### TODO
            Scrolled pos ->
              env
                |> Env.map (setScroll pos)
                |> Env.outcomeDir (Directives Store NoUndo)
            Cancel maybeTarget ->
              env
                |> cancelUI maybeTarget
            NoOp ->
              env
                |> Env.outcome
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
        Store -> store_ model_ True True
        StoreOnly -> store_ model_ True False
        StoreDoc -> store_ model_ False False
        NoStore -> (model_, cmd)


    store_ : Model -> Bool -> Bool -> (Model, Cmd Msg)
    store_ model_ delta shouldSend =
      let
        (doc, model__) =
          if delta then
            Crdt.encodeDelta model_
          else
            (Crdt.encodeDoc model_.crdt.doc, model_)
      in
      ( model__
      , Cmd.batch
          [ cmd
          , store (model__.docId, encodeDocState model__, doc)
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
    [ ("boxId", encodeBoxId model.boxId)
    -- feature modules
    , ("tool", ToolDef.encode model.tool)
    ]


decode : E.Value -> Result D.Error LaunchState
decode launchState =
  let
    launchStateDecoder =
      D.map4 LaunchState
        (D.field "replicaId" D.string)
        (D.field "docId" (D.nullable D.string))
        (D.field "docState" (D.nullable docStateDecoder))
        (D.field "doc" (D.nullable D.value))


    docStateDecoder =
      D.map2 LocalDocState
        (D.field "boxId" boxIdDecoder)
        (D.field "tool" ToolDef.decoder)
  in
  launchState
    |> D.decodeValue launchStateDecoder
