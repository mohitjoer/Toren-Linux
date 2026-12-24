import QtQuick
import qs.Ui.Singletons

// What an AdminTask had to say: a refusal in the error colour, a result in ink.
// Its line is always there, so a message never moves the buttons below it.
Text {
    property var task
    height: Math.max(implicitHeight, Tokens.px(18))
    text: task ? (task.error !== "" ? task.error : task.note) : ""
    color: task && task.error !== "" ? Tokens.alert : Tokens.inkDim
    font.family: Tokens.ui
    font.pixelSize: Tokens.fBody
    wrapMode: Text.WordWrap
}
