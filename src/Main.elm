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
import Model exposing (Model, Msg(..), LaunchState, LocalDocState)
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


port modelReady : String -> Cmd msg -- "docId"

port store : (E.Value, E.Value) -> Cmd msg

port storeMeta : String -> Cmd msg -- "docId"

port outgoing : E.Value -> Cmd msg

port onScroll : (Point -> msg) -> Sub msg



-- MAIN


main : Program (E.Value, String, List Id) Model Msg
main =
  Browser.document
    { init = init
    , view = view
    , update = update
    , subscriptions = always
        ( Sub.batch
            [ Crdt.sub, Text.sub, Nav.sub, Id.sub
            , onScroll Scrolled
            ]
        )
    }


init : (E.Value, String, List Id) -> (Model, Cmd Msg)
init (launchState, hash, idPool) =
  let
    (model, cmd) =
      case Model.decode launchState of
        Ok {replicaId, docId, docState, doc} ->
          case (docId, docState, doc) of
            (Just docId_, Just docState_, Just ops) -> -- 1️⃣ FromUrl / 4️⃣ FromDB
              (initModel replicaId docId_ docState_ ops idPool, Cmd.none)
            (Just docId_, Nothing, Nothing) ->         -- 2️⃣ Server
              (serverModel replicaId docId_ idPool, Cmd.none)
            (Nothing, _, _) ->                         -- 5️⃣ Bootstrap (no DB exists)
              bootstrapModel replicaId idPool
            _ ->
              let
                _ = Console.logError "Main.init" "Unexpected LaunchState"
                  (docId, docState, doc)
              in
              (errorModel, Cmd.none)
        Err e ->
          let
            _ = Console.logError "Main.init" "Decoding LaunchState failed" e
          in
          (errorModel, Cmd.none) -- decoding LaunchState failed -> creating bootstrap model ###
  in
  ( model
  , Cmd.batch
      [ initNav hash model
      , modelReady model.docId
      , cmd
      ]
  )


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
        _ = Console.info "Main.initModel"
          ("1️⃣ FromUrl / 4️⃣ FromDB, decoded model: " ++ bytes ++ " bytes")
      in
      model
    _ ->
      let
        _ = Console.logError "Main.initModel" "Decoding CRDT document failed" e
      in
      errorModel -- decoding failed -> creating local bootstrap model


serverModel : String -> String -> List Id -> Model
serverModel replicaId documentId idPool =
  let
    _ = Console.info "Main.serverModel" "2️⃣ Server"
  in
  Model.bootstrap replicaId documentId (TopicId "### rootBoxId") idPool -- ### TODO


{- Create initial Model when no database exists.
Populate it with default content, that is root topic/box + renderer specific model.
-}
bootstrapModel : String -> List Id -> (Model, Cmd Msg)
bootstrapModel replicaId idPool =
  case idPool of
    docId :: rootId :: pool ->
      let
        documentId = "d-" ++ docId
        rootTopicId = TopicId rootId
        _ = Console.info "Main.bootstrapModel" "5️⃣ Bootstrap (no DB exists)"
        _ = Console.info "Main.bootstrapModel"
          {replicaId = replicaId, docId = documentId, rootTopicId = rootId}
      in
      Model.bootstrap replicaId documentId rootTopicId pool
        |> bootstrapContent rootTopicId
        |> TopicMap.bootstrapContent
        -- add commands
        |> Outcome.withDir (Directives Store NoUndo)
        |> Outcome.mergeCmd (storeMeta documentId)
        |> performOutcome
    _ ->
      Console.logError "Main.bootstrapModel" "Not enough IDs available"
        (errorModel, Cmd.none)


{- Sets up bootstrap CRDT content for newly created DB: root topic, root box, root box ID.
-}
bootstrapContent : TopicId -> Model -> Model
bootstrapContent rootTopicId model =
  let
    size = TextSize (Size 0 0) (Size 0 0)
    rootTopic = Topic rootTopicId Nothing C.rootBoxName size []
    rootBoxId = BoxId rootTopicId
  in
  model
    |> Crdt.createTopic rootTopic -- low-level call with given ID
    |> createRootBox rootBoxId
    |> Crdt.setRootBoxId rootBoxId


createRootBox : BoxId -> Model -> Model
createRootBox boxId model =
  let
    (setId, model_) = Id.new model
    rootBox = Box boxId setId Dict.empty Renderer.default
  in
  model_
    |> Box.createItemSet (ItemSet setId [])
    |> Box.create rootBox


initNav : String -> Model -> Cmd Msg
initNav hash model =
  let
    _ = Console.info "Main.initNav" hash
  in
  case Nav.boxIdFromHash hash of
    Just boxId ->
      if boxId == model.boxId then
        Nav.setViewport model
      else
        let
          _ = Console.info "Main.initNav" ("Unexpected boxId hash: " ++ toBoxId boxId ++
            " -> using boxId from model: " ++ toBoxId model.boxId)
        in
        Nav.pushUrl model.boxId
    Nothing ->
      Nav.pushUrl model.boxId


errorModel : Model
errorModel =
  Model.bootstrap "### ID" "### ID" (TopicId "### ID") [] -- TODO



-- VIEW


view : Model -> Browser.Document Msg
view model =
  Browser.Document
    "DM6 Elm"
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


update : Msg -> Model -> (Model, Cmd Msg)
update msg model =
  let
    _ =
      case msg of
        Mouse (MouseDef.Move _) -> msg
        _ -> Console.infoGroup msg
  in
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
          , store (doc, Model.encode model__)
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
