import QtQuick
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    preferredRepresentation: compactRepresentation
    compactRepresentation: Item {
        implicitWidth: 48
        implicitHeight: 44
        Kirigami.Icon {
            anchors.centerIn: parent
            width: 32
            height: 32
            source: "start-here-kde"
        }
        MouseArea { anchors.fill: parent }
    }
    fullRepresentation: Item { implicitWidth: 240; implicitHeight: 160 }
}
