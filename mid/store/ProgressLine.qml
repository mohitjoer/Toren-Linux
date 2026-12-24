import QtQuick
import qs.Ui.Singletons

// The running install as a thin line: filled to the percent the store reports,
// or a travelling segment for a step that has no number.
Rectangle {
    id: line

    property string stage: ""
    property bool reducedMotion: false
    readonly property int percent: {
        const hit = /(\d+)%/.exec(line.stage);
        return hit ? Math.min(100, Number(hit[1])) : -1;
    }

    height: 3
    color: Tokens.tint10
    clip: true
    Accessible.role: Accessible.ProgressBar
    Accessible.name: line.stage

    Rectangle {
        visible: line.percent >= 0
        width: parent.width * Math.max(0, line.percent) / 100
        height: parent.height
        color: Tokens.sun
    }
    Rectangle {
        id: runner
        visible: line.percent < 0
        width: parent.width * 0.3
        height: parent.height
        color: Tokens.sun
        x: line.reducedMotion ? (parent.width - width) / 2 : 0
        NumberAnimation on x {
            from: -runner.width
            to: line.width
            duration: 1100
            loops: Animation.Infinite
            running: line.visible && line.percent < 0 && !line.reducedMotion
        }
    }
}
