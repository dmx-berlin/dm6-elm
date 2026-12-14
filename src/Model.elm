module Model exposing (Model, Msg(..), LocalDocState, empty, init, setBoxId, sendMessage, cmd,
  with, map, mergeCmd)

import DocModel exposing (DocModel)
import ModelBase exposing (..)
-- box renderers
import TopicList.TopicListDef as TopicListDef
import TopicMap.TopicMapDef as TopicMapDef
-- feature modules
import Feature.CrdtDef as CrdtDef
import Feature.IconDef as IconDef
import Feature.IdDef as IdDef
import Feature.MouseDef as MouseDef
import Feature.NavDef as NavDef
import Feature.SearchDef as SearchDef
import Feature.SelDef as SelDef
import Feature.TextDef as TextDef
import Feature.ToolDef as ToolDef

import Crdt.Doc exposing (Doc, Version)

import Json.Encode as E
import Task



{- Local state, not synced. ### FIXDOC
A certain portion is persistent (see `encodeDocState` below), the remainder is transient.
Additionally holds a materialized form (`cache`) of the synced state.
-}
type alias Model =
  { cache : DocModel -- the materialized CRDT document, for reading
  , docList : DocList -- all locally known documents
  , docId : DocId -- ID of the active document
  , boxId : BoxId -- the active document's box that is displayed fullscreen
  -- box renderers
  , topicMap : TopicMapDef.Model
  , topicList : TopicListDef.Model
  -- feature modules
  , id : IdDef.Model
  , crdt : CrdtDef.Model
  , tool : ToolDef.Model
  , text : TextDef.Model
  , mouse : MouseDef.Model
  , search : SearchDef.Model
  , icon : IconDef.Model
  , selection : SelDef.Model
  }


{- Create a Model for an empty document.
-}
empty : String -> DocInfo -> BoxId -> DocList -> List Id -> Model
empty replicaId docInfo rootBoxId docList idPool =
  { cache = DocModel.empty docInfo.name rootBoxId
  , docList = docList
  , docId = docInfo.id
  , boxId = rootBoxId
  -- box renderers
  , topicMap = TopicMapDef.init
  , topicList = TopicListDef.init
  -- feature modules
  , id = IdDef.init idPool
  , crdt = CrdtDef.empty replicaId
  , tool = ToolDef.init
  , text = TextDef.init
  , mouse = MouseDef.init
  , search = SearchDef.init
  , icon = IconDef.init
  , selection = SelDef.init
  }


{- Create a Model from document content. -}
init : DocId -> LocalDocState -> Doc DocModel -> DocModel -> Version -> DocList
                                                                             -> List Id -> Model
init docId docState doc docModel lastStored docList idPool =
  { cache = docModel
  , docList = docList
  , docId = docId
  , boxId = docState.boxId
  -- box renderers
  , topicMap = TopicMapDef.init
  , topicList = TopicListDef.init
  -- feature modules
  , id = IdDef.init idPool
  , crdt = CrdtDef.init doc lastStored
  , tool = docState.tool
  , text = TextDef.init
  , mouse = MouseDef.init
  , search = SearchDef.init
  , icon = IconDef.init
  , selection = SelDef.init
  }


type Msg
  -- box renderers
  = TopicMap TopicMapDef.Msg
  -- feature modules
  | Crdt CrdtDef.Msg
  | Tool ToolDef.Msg
  | Text TextDef.Msg
  | Mouse MouseDef.Msg
  | Search SearchDef.Msg
  | Icon IconDef.Msg
  | Nav NavDef.Msg
  | Id IdDef.Msg
  --
  | GotDocument E.Value
  | Scrolled Point
  | Cancel (Maybe Target)
  | NoOp


-- Note: relies on ToolDef, so can not be part of ModelBase
type alias LocalDocState =
  { boxId : BoxId
  , tool : ToolDef.Model
  }



-- SWITCH SCREEN


setBoxId : BoxId -> Model -> Model
setBoxId boxId model =
  { model | boxId = boxId }



-- SEND MESSAGE


sendMessage : msg -> Cmd msg
sendMessage msg =
  Task.succeed ()
    |> Task.perform (always msg)



-- PIPE GLUE


-- Construct Model-Cmd tuple

cmd : Cmd Msg -> Model -> (Model, Cmd Msg)
cmd cmd_ model =
  (model, cmd_)


with : (Model -> Cmd Msg) -> Model -> (Model, Cmd Msg)
with toCmd model =
  (model, toCmd model)


-- Transform Model-Cmd tuple

map : (Model -> a) -> (Model, Cmd Msg) -> (a, Cmd Msg)
map transform (model, cmd_) =
  (transform model, cmd_)


mergeCmd : Cmd Msg -> (Model, Cmd Msg) -> (Model, Cmd Msg)
mergeCmd cmd__ (model, cmd_) =
  (model, Cmd.batch [cmd_, cmd__])


-- not used
mapMerge : (Model -> Cmd Msg) -> (Model, Cmd Msg) -> (Model, Cmd Msg)
mapMerge toCmd ((model, _) as mct) =
  mergeCmd (toCmd model) mct
