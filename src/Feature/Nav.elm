port module Feature.Nav exposing (sub, init, pushUrl, update)

import Box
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


port setHash : String -> Cmd msg

port onHashChange : (String -> msg) -> Sub msg



-- SUBSCRIPTIONS


sub : Sub Msg
sub =
  onHashChange (Nav << NavDef.HashChanged)



-- NAVIGATION


init : String -> Model -> (Model, Cmd Msg)
init hash model =
  let
    _ = Console.info "Main.initNav" hash
  in
  case boxIdFromHash hash of
    Just boxId ->
      if boxId == model.boxId then
        model
          |> Model.with setViewport
      else
        let
          _ = Console.info "Main.initNav"
            ("Launch boxId is different from model: " ++ toBoxId model.boxId)
        in
        model
          |> setScreen boxId
    Nothing ->
      model
        |> Model.with (pushUrl << .boxId)


{- Pushes a new box-URL. This results in rendering the given box fullscreen.
Eventually the model.boxId will be updated, as a *result* of the route change.
-}
pushUrl : BoxId -> Cmd Msg
pushUrl boxId =
  let
    _ = Console.info "Feature.Nav.pushUrl" boxId
  in
  setHash ("#" ++ toBoxId boxId)



-- UPDATE


update : NavDef.Msg -> Env -> Outcome
update msg env =
  case msg of
    NavDef.HashChanged hash ->
      env
        |> hashChanged hash


hashChanged : String -> Env -> Outcome
hashChanged hash ({model} as env) =
  case boxIdFromHash hash of
    Just boxId ->
      let
        _ = Console.info "Feature.Nav.hashChanged" boxId
      in
      env
        |> switchScreen boxId
        |> Outcome.fromDir (Directives Store NoUndo) -- ### TODO: was "Reset"
    Nothing ->
      let
        _ = Console.info "Feature.Nav.hashChanged"
          ("No hash -> redirect to " ++ toBoxId model.boxId)
      in
      env
        |> Env.outcomeCmd (pushUrl model.boxId)


switchScreen : BoxId -> Env -> (Model, Cmd Msg)
switchScreen boxId ({model} as env) =
  model
    |> setScreen boxId
    |> \(model_, cmd) ->
        env
          |> Env.map (always model_)
          |> Env.autoSize
          |> Env.withCmd (Model.sendMessage (Cancel Nothing))
          |> Model.mergeCmd cmd
       

setScreen : BoxId -> Model -> (Model, Cmd Msg)
setScreen boxId model =
  model
    |> Box.setFullscreen boxId -- ### FIXME: Store model
    |> Model.with setViewport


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


boxIdFromHash : String -> Maybe BoxId
boxIdFromHash hash =
  if String.isEmpty hash then
    Nothing
  else
    if String.startsWith "#" hash then
      let
        boxId = String.dropLeft 1 hash
      in
      Just (BoxId (TopicId boxId))
    else
      Console.logError "Feature.Nav.boxIdFromHash" ("\"" ++ hash ++ "\" is not a hash")
        Nothing
