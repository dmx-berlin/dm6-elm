module Feature.ToolBase exposing (isActiveDoc, viewIconButton)

import Feature.Icon as Icon
import Feature.ToolDef as ToolDef
import Model exposing (Model, Msg(..))
import ModelBase exposing (..)
import Shared.Events as Events

import Html exposing (Html, button)
import Html.Attributes exposing (class, style, title, disabled)
import Html.Events exposing (onClick)



-- MODEL


isActiveDoc : DocId -> Model -> Bool
isActiveDoc docId model =
  docId == model.docId



-- VIEW


viewIconButton : String -> String -> Int -> ToolDef.Msg -> Bool -> Msg -> Attrs Msg -> Html Msg
viewIconButton label icon iconSize msg isDisabled downStopMsg extraStyle =
  button
    ( [ class "tool"
      , title label
      , onClick (Tool msg)
      , disabled isDisabled
      , Events.onPointerDownStop downStopMsg
      ]
      ++ iconButtonStyle
      ++ extraStyle
    )
    [ Icon.view icon iconSize [] ]


iconButtonStyle : Attrs Msg
iconButtonStyle =
  [ style "border" "none"
  , style "background-color" "transparent"
  ]
