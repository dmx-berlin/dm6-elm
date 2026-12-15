module Feature.ToolMenu exposing (view)

import Config as C
import Feature.ToolBase exposing (isActiveDoc, viewIconButton)
import Feature.ToolDef as ToolDef exposing (LineStyle(..))
import Model exposing (Model, Msg(..))
import ModelBase exposing (..)
import Shared.Events as Events
import Shared.ViewBase as VB

import Html exposing (Html, div, text, button, input, label, a, ul, li)
import Html.Attributes exposing (id, style, name, value, type_, checked, href)
import Html.Events exposing (onClick, onInput)
import String exposing (fromInt)



view : Model -> List (Html Msg)
view model =
  let
    is = (==) model.tool.lineStyle
  in
  if model.tool.menu then
    [ div
        ( [ id "tool-menu"
          , Events.onPointerDownStop NoOp
          ]
          ++ menuStyle
        )
        [ div headingStyle [ text "Instances" ]
        , viewDocList model
        , viewDocumentToolbar
        , div
            []
            [ viewTextButton "New" ToolDef.NewDoc
            , VB.hGap 20 -- TODO: use style instead
            , viewTextButton "Import" ToolDef.Import
            ]
        , VB.vGap 32
        , div headingStyle [ text "Line Style" ]
        , div
            []
            [ viewRadioButton "Cornered" (ToolDef.Set Cornered) (is Cornered)
            , VB.hGap 20
            , viewRadioButton "Straight" (ToolDef.Set Straight) (is Straight)
            ]
        , VB.vGap 32
        , div headingStyle [ text "About" ]
        , viewAbout
        ]
    ]
  else
    []


menuStyle : Attrs Msg
menuStyle =
  [ style "font-size" <| fromInt C.toolMenuFontSize ++ "px"
  , style "position" "absolute"
  , style "top" "32px"
  , style "right" "10px"
  , style "width" "220px"
  , style "border" "1px solid lightgray"
  , style "background-color" "white"
  , style "padding" "24px 18px 16px"
  , style "z-index" "5"
  ]


headingStyle : Attrs Msg
headingStyle =
  [ style "font-weight" "bold"
  , style "margin-bottom" "14px"
  ]


-- Documents

viewDocList : Model -> Html Msg
viewDocList model =
  let
    viewItem : DocInfo -> (Attrs Msg, Html Msg)
    viewItem ({id, name} as docInfo) =
      if isEdit id then
        ([], viewInput docInfo)
      else
        ( [ onClick (Tool (ToolDef.SwitchDoc id)) ]
          ++ docItemStyle id model
        , text name
        )


    viewInput : DocInfo -> Html Msg
    viewInput docInfo =
      input
        ( [ value docInfo.name
          , onInput (Tool << ToolDef.OnInput)
          , Events.onEnterOrEsc (Tool ToolDef.LeaveEdit)
          ]
          ++ inputStyle
        )
        []


    isEdit : DocId -> Bool
    isEdit docId =
      isActiveDoc docId model && model.tool.edit
  in
  ul
    docListStyle
    (model.docList
      |> List.map
        (\docInfo ->
          let
            (attrs, elem) = viewItem docInfo
          in
          li attrs [ elem ]
        )
    )


docListStyle : Attrs Msg
docListStyle =
  [ style "display" "flex"
  , style "flex-direction" "column"
  , style "gap" "7px"
  , style "list-style-type" "none"
  , style "padding-left" "0"
  ]


docItemStyle : DocId -> Model -> Attrs Msg
docItemStyle docId model =
  let
    selectionStyle =
      if isActiveDoc docId model then
        [ style "background-color" C.toolbarColor
        , style "box-shadow" "lightgray 3px 3px 3px"
        ]
      else
        []
  in
  [ style "padding" "5px 6px 3px" ]
  ++ selectionStyle


inputStyle : Attrs Msg
inputStyle =
  [ style "font-family" C.mainFont -- Default for <input> is "-apple-system" (on Mac)
  , style "font-size" <| fromInt C.toolMenuFontSize ++ "px"
  , style "width" "calc(100% - 8px)"
  , style "position" "relative"
  , style "top" "1px"
  , style "left" "1px"
  , style "padding" "2px 3px 2px"
  ]


viewDocumentToolbar : Html Msg
viewDocumentToolbar =
  div
    toolbarStyle
    [ viewIconButton "Edit Name" "edit-3" 20 ToolDef.EnterEdit False NoOp []
    , viewIconButton "Share" "share" 20 ToolDef.Share False NoOp []
    , viewIconButton "Delete" "trash" 20 ToolDef.DeleteDoc False NoOp []
    , viewIconButton "Export" "log-out" 20 ToolDef.Export False NoOp []
    ]


toolbarStyle : Attrs Msg
toolbarStyle =
  [ style "display" "flex"
  , style "gap" "10px"
  , style "margin-bottom" "1.5em"
  ]


--

viewTextButton : String -> ToolDef.Msg -> Html Msg
viewTextButton label msg =
  button
    ( [ onClick (Tool msg) ]
      ++ textButtonStyle
    )
    [ text label ]


viewRadioButton : String -> ToolDef.Msg -> Bool -> Html Msg
viewRadioButton label_ msg isChecked  =
  label []
    [ input
      ( [ type_ "radio"
        , name "line-style"
        , checked isChecked
        , onClick (Tool msg)
        ]
        ++ radioButtonStyle
      )
      []
    , text label_
    ]


textButtonStyle : Attrs Msg
textButtonStyle =
  [ style "font-family" C.mainFont
  , style "font-size" <| fromInt C.toolMenuFontSize ++ "px"
  ]


radioButtonStyle : Attrs Msg
radioButtonStyle =
  [ style "margin" "0 6px 0 0" ]


-- About

viewAbout : Html Msg
viewAbout =
  div
    aboutStyle
    [ div
        []
        [ text ("DM6 Elm " ++ C.version) ]
    , div
        []
        [ text ("Released: " ++ C.date) ]
    , div
        []
        [ text "Source code: "
        , a
            ( [ href "https://github.com/dmx-systems/dm6-elm" ]
              ++ linkStyle
            )
            [ text "GitHub" ]
        ]
    , div
        []
        [ text "Website: "
        , a
            ( [ href "https://dmx.berlin" ]
              ++ linkStyle
            )
            [ text "DMX Berlin" ]
        ]
    ]


aboutStyle : Attrs Msg
aboutStyle =
  [ style "font-family" C.mainFont
  , style "font-size" <| fromInt C.aboutFontSize ++ "px"
  , style "line-height" "1.3"
  , style "color" "gray"
  ]


linkStyle : Attrs Msg
linkStyle =
  [ style "color" "gray" ]
