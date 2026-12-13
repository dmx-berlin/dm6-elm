port module Feature.Nav exposing (sub, init, toBox, toDoc, update)

import Console
import Env exposing (Env)
import Feature.NavDef as NavDef
import Model exposing (Model, Msg(..))
import ModelBase exposing (..)
import Outcome exposing (..)
import TopicMap.TopicMap as TopicMap

import Browser.Dom as Dom
import Task



-- PORTS


port setHash : Id -> Cmd msg

port onHashChange : (String -> msg) -> Sub msg

port reload : () -> Cmd msg



-- SUBSCRIPTIONS


sub : Sub Msg
sub =
  onHashChange (Nav << NavDef.HashChanged)



-- NAVIGATION


type Hash
  = Box BoxId
  | Doc DocId
  | NoHash


init : String -> Model -> Outcome
init hash model =
  let
    _ = Console.info "Feature.Nav.init" hash
  in
  case readHash hash of
    Doc docId ->
      let
        _ =
          if docId /= model.docId then
            Console.logError "Feature.Nav.init" "docId from URL does not match model" ""
          else
            ""
      in
      model
        |> navToBox
    Box boxId ->
      model
        |> setScreen boxId
    NoHash ->
      model
        |> navToBox


{- Pushes a new box-URL. This results in rendering the given box fullscreen.
Eventually the model.boxId will be updated, as a *result* of the route change.
-}
toBox : BoxId -> Cmd Msg
toBox boxId =
  to (toBoxId boxId)


toDoc : DocId -> Cmd Msg
toDoc (DocId id) =
  to id


to : Id -> Cmd Msg
to id =
  let
    _ = Console.info "Feature.Nav.to" id
  in
  setHash id



-- UPDATE


update : NavDef.Msg -> Env -> Outcome
update msg env =
  case msg of
    NavDef.HashChanged hash ->
      env
        |> hashChanged hash


hashChanged : String -> Env -> Outcome
hashChanged hash ({model} as env) =
  case readHash hash of
    Doc docId ->
      model
        |> Outcome.withCmd (reload ())
    Box boxId ->
      let
        _ = Console.info "Feature.Nav.hashChanged" boxId
      in
      env
        |> switchScreen boxId
    NoHash ->
      let
        _ = Console.info "Feature.Nav.hashChanged"
          ("No hash -> redirect to " ++ toBoxId model.boxId)
      in
      model
        |> navToBox


navToBox : Model -> Outcome
navToBox model =
  model
    |> Model.with (toBox << .boxId)
    |> Outcome.from


switchScreen : BoxId -> Env -> Outcome
switchScreen boxId env =
  env.model
    |> setScreen boxId
    |> \{model, cmd, directives} ->
        env
          |> Env.map (always model)
          |> Env.autoSize -- TODO: move to setScreen? TopicMap rect padding?
          |> Env.withCmd (Model.sendMessage (Cancel Nothing))
          |> Model.mergeCmd cmd
          |> Outcome.fromDir directives -- ### FIXME: add "UndoReset" directive (not existent)
       

setScreen : BoxId -> Model -> Outcome
setScreen boxId model =
  if boxId == model.boxId then
    let
      _ = Console.info "Feature.Nav.setScreen"
        ("boxId matches model (" ++ toBoxId model.boxId ++ ") -> setViewport only")
    in
    model
      |> Model.with setViewport
      |> Outcome.from
  else
    let
      _ = Console.info "Feature.Nav.setScreen"
        ("boxId is different from model (which is " ++ toBoxId model.boxId ++ ")")
    in
    model
      |> Model.setBoxId boxId
      |> Model.with setViewport
      -- no send required, boxId is LocalDocState
      |> Outcome.fromDir (Directives StoreOnly NoUndo)


setViewport : Model -> Cmd Msg
setViewport model =
  case TopicMap.fullscreen model of -- FIXME: dispatch instead
    Just topicMap ->
      let
        _ = Console.info "Feature.Nav.setViewport" topicMap.scroll
      in
      Dom.setViewportOf "main" (toFloat topicMap.scroll.x) (toFloat topicMap.scroll.y)
        |> Task.attempt
          (\result ->
            case result of
              Ok () -> NoOp
              Err e -> Console.logError "Feature.Nav.setViewport" (Console.toString e) NoOp
          )
    Nothing ->
      Console.fail "Feature.Nav.setViewport" model.boxId Cmd.none


readHash : String -> Hash
readHash hash =
  if String.isEmpty hash then
    NoHash
  else
    if String.startsWith "#" hash then
      let
        id = String.dropLeft 1 hash
      in
      if String.startsWith "d-" id then
        Doc (DocId id)
      else
        Box (BoxId (TopicId id))
    else
      Console.logError "Feature.Nav.readHash" ("\"" ++ hash ++ "\" is not a hash")
        NoHash
