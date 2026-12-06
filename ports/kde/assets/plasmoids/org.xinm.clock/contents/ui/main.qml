import QtQuick
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root
    property date now: new Date()
    preferredRepresentation: compactRepresentation
    compactRepresentation: Item {
        implicitWidth: 74
        implicitHeight: 44
        Text {
            anchors.centerIn: parent
            text: Qt.formatDateTime(root.now, "HH:mm")
            color: "#F8F5FF"
            font.pixelSize: 16
            font.weight: Font.DemiBold
        }
        Timer {
            interval: 1000
            running: true
            repeat: true
            onTriggered: root.now = new Date()
        }
    }
    fullRepresentation: Item { implicitWidth: 160; implicitHeight: 80 }
}
