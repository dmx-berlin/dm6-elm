port module Feature.Nav exposing (sub, init, toBox, toDoc, update)

import Console
import Env exposing (Env)
import Feature.NavDef as NavDef
import Model exposing (Model, Msg(..))
import ModelBase exposing (..)
import Outcome exposing (..)
import Topic
import TopicMap.TopicMap as TopicMap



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
    Doc docId -> navToBox model
    Box boxId ->
      case viewBox boxId model of
        Just out -> out
        Nothing -> navToBox model
    NoHash -> navToBox model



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
      env
        |> switchScreen boxId
    NoHash ->
      model
        |> navToBox


switchScreen : BoxId -> Env -> Outcome
switchScreen boxId env =
  case viewBox boxId env.model of
    Just {model, cmd, directives} ->
      env
        |> Env.map (always model)
        |> Env.autoSize -- TODO: move to viewBox? Store model change? TopicMap rect padding?
        |> Env.withCmd (Model.sendMessage (Cancel Nothing))
        |> Model.mergeCmd cmd
        |> Outcome.fromDir directives -- ### FIXME: add "UndoReset" directive (not existent)
    Nothing ->
      navToBox env.model
       

{- Make the given box appear fullscreen and restore its viewport (update model's `boxId` field
and update DOM based on TopicMap model's `scroll` value). Returns a `StoreOnly` directive to let
the application store the updated model.
Precondition: the browser URL reflects that box alreday.
If the given box is displayed fullscreen already this is a no-op. In this case a `NoStore`
directive is returned.
If the given box is invalid (no such box exists in current document) `Nothing` is returned.
In this case its up to the caller to navigate the browser to a valid box then (typically model's
`boxId`).
-}
viewBox : BoxId -> Model -> Maybe Outcome
viewBox (BoxId topicId as boxId) model =
  if boxId == model.boxId then
    Just (Outcome.default model) -- no-op
  else
    if Topic.isBox topicId model then
      model
        |> Model.setBoxId boxId
        -- ### TODO: make restoreViewport a hook, or move "scroll" field to Box type
        |> Model.with TopicMap.restoreViewport
        -- no send required, boxId is LocalDocState
        |> Just << Outcome.fromDir (Directives StoreOnly NoUndo)
    else
      let
        _ = Console.info "Feature.Nav.viewBox" "Hash REJECTED"
      in
      Nothing


navToBox : Model -> Outcome
navToBox model =
  model
    |> Model.with (toBox << .boxId)
    |> Outcome.from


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
