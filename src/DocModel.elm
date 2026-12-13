module DocModel exposing (DocModel, empty)

import ModelBase exposing (..)
-- box renderers
import TopicMap.TopicMapDef as TopicMapDef
import TopicList.TopicListDef as TopicListDef

import Dict exposing (Dict)



-- TYPES


type alias DocModel =
  { name : String
  , topics : Dict Id Topic
  , assocs : Dict Id Assoc
  , boxes : Dict Id Box
  , rootBoxId : BoxId
  , itemSets : Dict Id ItemSet
  -- box renderers
  , topicMap : TopicMapDef.DocModel
  , topicList : TopicListDef.DocModel
  }


empty : String -> BoxId -> DocModel
empty name rootBoxId =
  { name = name
  , topics = Dict.empty
  , assocs = Dict.empty
  , boxes = Dict.empty
  , rootBoxId = rootBoxId
  , itemSets = Dict.empty
  -- box renderers
  , topicMap = TopicMapDef.empty
  , topicList = TopicListDef.empty
  }
