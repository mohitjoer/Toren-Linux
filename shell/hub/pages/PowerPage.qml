import QtQuick

// Power mode: the processor's half of the graphics page (GpuPage.qml), which
// reads the same hardware. Graphics shows the other half.
Item {
    id: pg
    property var hub

    Loader {
        anchors.fill: parent
        source: Qt.resolvedUrl("GpuPage.qml")
        onLoaded: {
            item.power = true;
            item.hub = Qt.binding(() => pg.hub);
        }
    }
}
