port module Feature.Id exposing (new, requestIds, update, sub)

import Config as C
import Console
import Env exposing (Env)
import Feature.IdDef as IdDef
import Model exposing (Model, Msg(..))
import ModelBase exposing (..)
import Outcome exposing (Outcome)



-- PORTS

port idGenerator : (Int, Int) -> Cmd msg -- (poolSize, idLength)

port gotIds : (List Id -> msg) -> Sub msg



-- SUBSCRIPTIONS


sub : Sub Msg
sub =
  gotIds (Id << IdDef.GotIds)


--

{- Take an ID from the pool.
-}
new : Model -> (Id, Model)
new model =
  case model.id.pool of
    id :: ids -> (id, { model | id = { pool = ids }})
    [] ->
      let
        _ = Console.logError "Id.new" "ID pool is empty" model.id.pool
      in
      ("### ID ERROR", model) -- ### TODO


{- Request fill-up if pool runs short.
-}
requestIds : Model -> Cmd Msg
requestIds model =
  let
    length = List.length model.id.pool
  in
  if length < C.idPoolThreshold then
    idGenerator (C.idPoolSize - length, C.idLength)
  else
    Cmd.none



-- UPDATE


update : IdDef.Msg -> Env -> Outcome
update msg ({model} as env) =
  case msg of
    IdDef.GotIds ids ->
      model
        |> fillPool ids
        |> Outcome.default -- ### TODO?


fillPool : List Id -> Model -> Model
fillPool ids ({id} as model) =
  { model | id = { id | pool = id.pool ++ ids }}
