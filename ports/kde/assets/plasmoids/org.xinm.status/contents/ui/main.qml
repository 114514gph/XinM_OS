import QtQuick
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami

PlasmoidItem {
    preferredRepresentation: compactRepresentation
    compactRepresentation: Item {
        implicitWidth: 36
        implicitHeight: 44
        Kirigami.Icon { anchors.centerIn: parent; width: 24; height: 24; source: "preferences-desktop-notification" }
        MouseArea { anchors.fill: parent }
    }
    fullRepresentation: Item { implicitWidth: 160; implicitHeight: 80 }
}
