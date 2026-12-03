import QtQuick 2.12
import QtGraphicalEffects 1.0

Item {
    id: btnIconRoot
    property string button: "A"
    property int iconSize: Math.round(screenheight * 0.032)
    property color iconColor: "#FFFFFF"

    property string normKey: String(button || "A").toUpperCase()
    property bool isWideShoulder: normKey === "L" || normKey === "L1" || normKey === "R" || normKey === "R1" || normKey === "ZL" || normKey === "L2" || normKey === "ZR" || normKey === "R2"
    property bool isTightSvg: normKey === "L1" || normKey === "R1"

    width: isWideShoulder ? Math.round(iconSize * 1.48) : iconSize
    height: iconSize

    function resolveSvgPath() {
        if (normKey === "A") return "../assets/images/navigation/0.svg";
        if (normKey === "B") return "../assets/images/navigation/1.svg";
        if (normKey === "X") return "../assets/images/navigation/2.svg";
        if (normKey === "Y") return "../assets/images/navigation/3.svg";
        if (normKey === "L") return "../assets/images/navigation/4.svg";
        if (normKey === "ZL" || normKey === "L2") return "../assets/images/navigation/5.svg";
        if (normKey === "R") return "../assets/images/navigation/7.svg";
        if (normKey === "ZR" || normKey === "R2") return "../assets/images/navigation/8.svg";
        if (normKey === "-" || normKey === "MINUS") return "../assets/images/navigation/10.svg";
        if (normKey === "+" || normKey === "PLUS") return "../assets/images/navigation/11.svg";
        if (normKey === "L1") return "../assets/images/navigation/l1.svg";
        if (normKey === "R1") return "../assets/images/navigation/r1.svg";
        return "../assets/images/navigation/0.svg";
    }

    Item {
        anchors.centerIn: parent
        width: btnIconRoot.isTightSvg ? parent.width : Math.round(parent.width * 1.56)
        height: btnIconRoot.isTightSvg ? parent.height : Math.round(parent.height * 1.56)

        Image {
            id: btnSrcImg
            anchors.fill: parent
            source: btnIconRoot.resolveSvgPath()
            sourceSize.width: 96
            sourceSize.height: 96
            fillMode: Image.PreserveAspectFit
            smooth: true
            visible: false
        }

        ColorOverlay {
            anchors.fill: btnSrcImg
            source: btnSrcImg
            color: btnIconRoot.iconColor
            antialiasing: true
            cached: true
        }
    }
}
