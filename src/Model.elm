module Model exposing (Model, Msg(..), LaunchState, LocalDocState, bootstrap, encode, decode,
  init, cmd, with, map, mergeCmd, mapMerge, sendMessage)

import ModelBase exposing (..)
import SyncModel exposing (SyncModel)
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

import Crdt.Doc exposing (Doc)

import Json.Decode as D
import Json.Encode as E
import Task



{- Local state, not synced. ### FIXDOC
A certain portion is persistent (see `encode` below), the remainder is transient.
Additionally holds a materialized form (`cache`) of the synced state.
-}
type alias Model =
  { cache : SyncModel -- the materialized CRDT document, for reading
  , docId : String -- ID of the CRDT document being edited
  , boxId : BoxId -- the box rendered fullscreen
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


{- Creates the initial empty Model when no DB exists.
-}
bootstrap : String -> String -> BoxId -> List Id -> Model
bootstrap replicaId docId rootBoxId idPool =
  { cache = SyncModel.bootstrap rootBoxId
  , docId = docId
  , boxId = rootBoxId
  -- box renderers
  , topicMap = TopicMapDef.init
  , topicList = TopicListDef.init
  -- feature modules
  , id = IdDef.init idPool
  , crdt = CrdtDef.bootstrap replicaId
  , tool = ToolDef.init
  , text = TextDef.init
  , mouse = MouseDef.init
  , search = SearchDef.init
  , icon = IconDef.init
  , selection = SelDef.init
  }


{- Creates the initial Running model -}
init : String -> LocalDocState -> Doc SyncModel -> SyncModel -> List Id -> Model
init docId docState doc docModel idPool =
  Model
    docModel
    docId
    docState.boxId
    -- box renderers
    TopicMapDef.init
    TopicListDef.init
    -- feature modules
    (IdDef.init idPool)
    (CrdtDef.init doc)
    docState.tool
    TextDef.init
    MouseDef.init
    SearchDef.init
    IconDef.init
    SelDef.init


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


{- State compiled from environment (local DB, URL), for handing over to Elm initialization.
-}
type alias LaunchState =
  { replicaId : String
  , docId : Maybe String            -- Not available for `Bootstrap`
  , docState : Maybe LocalDocState  -- Not available for `Server` and `ServerBootstrap`
  , doc : Maybe E.Value             -- Not available for `Server` and `ServerBootstrap`
  }


type alias LocalDocState =
  { boxId : BoxId
  , tool : ToolDef.Model
  }



-- JSON


{- Encodes the Model portion to be stored in the "local" object store.
-}
encode : Model -> E.Value
encode model =
  E.object
    [ ("docId", E.string model.docId)
    , ("boxId", encodeBoxId model.boxId)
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


mapMerge : (Model -> Cmd Msg) -> (Model, Cmd Msg) -> (Model, Cmd Msg)
mapMerge toCmd ((model, _) as mct) =
  mergeCmd (toCmd model) mct


-- Send message

sendMessage : msg -> Cmd msg
sendMessage msg =
  Task.succeed ()
    |> Task.perform (always msg)
