module Outcome exposing (Outcome, Directives, Storage(..), Undo(..), default, withCmd, withDir,
  from, fromDir, mapper, map, mapDir, mergeCmd)

import Model exposing (Model, Msg)



type alias Outcome =
  { model : Model
  , cmd : Cmd Msg
  , directives : Directives
  }


type alias Directives =
  { storage : Storage
  , undo : Undo
  }


type Storage
  = Store -- store delta and send it to relay server
  | StoreOnly -- store delta, don't send anything
  | NoStore -- default


type Undo
  = MarkSingle
  | MarkBegin
  | MarkEnd
  | NoUndo -- default



-- PIPE GLUE


-- Construct Outcome

default : Model -> Outcome
default model =
  Outcome model Cmd.none (Directives NoStore NoUndo)


withCmd : Cmd Msg -> Model -> Outcome
withCmd cmd model =
  Outcome model cmd (Directives NoStore NoUndo)


withDir : Directives -> Model -> Outcome
withDir directives model =
  Outcome model Cmd.none directives


from : (Model, Cmd Msg) -> Outcome
from (model, cmd) =
  Outcome model cmd (Directives NoStore NoUndo)


fromDir : Directives -> (Model, Cmd Msg) -> Outcome
fromDir directives (model, cmd) =
  Outcome model cmd directives


-- not used
with : (Model -> Cmd Msg) -> Directives -> Model -> Outcome
with toCmd directives model =
  Outcome model (toCmd model) directives


mapper : (Model -> Outcome) -> (Model, Cmd Msg) -> Outcome
mapper toOutcome (model, cmd) =
  model
    |> toOutcome
    |> mergeCmd cmd


-- Transform Outcome

map : (Model -> Model) -> Outcome -> Outcome
map transform out =
  { out | model = transform out.model }


mapDir : (Directives -> Directives) -> Outcome -> Outcome
mapDir transform out =
  { out | directives = transform out.directives }


mergeCmd : Cmd Msg -> Outcome -> Outcome
mergeCmd cmd out =
  { out | cmd = Cmd.batch [out.cmd, cmd] }


-- not used
mapMerge : (Model -> (Model, Cmd Msg)) -> Outcome -> Outcome
mapMerge toMct out =
  let
    (model, cmd) = toMct out.model
  in
  out
    |> map (always model)
    |> mergeCmd cmd
