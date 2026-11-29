module Feature.IdDef exposing (..)

import ModelBase exposing (..)



type alias Model =
  { pool : List Id }


init : List Id -> Model
init idPool =
  { pool = idPool }


type Msg
  = GotIds (List Id)
