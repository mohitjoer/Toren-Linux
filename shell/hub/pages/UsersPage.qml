pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell.Io
import Quickshell.Widgets
import qs.Ui
import qs.Ui.Singletons
import ".."

// The people who can sign in, over `toren user`. Passwords go to the command's
// standard input, never its arguments. Your own password asks for the current
// one and needs no administrator; everything else goes through pkexec.
Item {
    id: pg

    property var hub

    property var people: []
    property string open: ""        // the person whose settings are unfolded
    property string picFor: ""      // whose picture is being chosen
    property bool removing: false
    property bool newAdmin: false
    property int shot: 0            // forces a changed picture to be read again
    readonly property int adminCount: pg.people.filter(function (p) { return p.admin; }).length
    readonly property int minPassword: 6

    function refresh() { list.running = true; }
    Component.onCompleted: refresh()
    function choosePicture(name) { if (task.busy) return; pg.picFor = name; picDlg.open(); }
    function show(name) { pg.open = pg.open === name ? "" : name; pg.removing = false; task.error = ""; task.note = ""; }

    // Ana María Díaz -> ana
    function suggest(full) {
        var s = full.trim().split(/\s+/)[0].normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9_-]/g, "");
        return s.replace(/^[^a-z_]+/, "").slice(0, 31);
    }
    readonly property bool newNameOk: /^[a-z_][a-z0-9_-]{0,30}$/.test(newName.text)
    readonly property string newProblem: {
        if (newName.text === "" && newPass.text === "") return "";
        if (!pg.newNameOk) return I18n.tr("The user name can only have small letters, digits, - and _, and starts with a letter.");
        if (pg.people.some(function (p) { return p.name === newName.text; })) return I18n.tr("Someone already has that user name.");
        return pg.passProblem(newPass.text, newPass2.text);
    }
    function passProblem(a, b) {
        if (a === "") return "";
        if (a.length < pg.minPassword) return I18n.tr("The password needs at least %1 characters.").arg(pg.minPassword);
        if (b !== "" && a !== b) return I18n.tr("The two passwords are not the same.");
        return "";
    }
    function addPerson() {
        var cmd = ["pkexec", "toren", "user", "add", newName.text];
        if (newFull.text.trim() !== "") cmd.push("--full-name", newFull.text.trim());
        if (pg.newAdmin) cmd.push("--admin");
        task.run(cmd, newPass.text + "\n", "add");
    }

    Process {
        id: list
        command: ["toren", "user", "--json"]
        stdout: StdioCollector { onStreamFinished: { try { pg.people = JSON.parse(text); } catch (e) { pg.people = []; } } }
    }
    AdminTask {
        id: task
        onDone: (ok, out, was) => {
            if (was === "crop") {
                // made smaller as this user; only the small copy is read as root
                if (ok) task.run(["pkexec", "toren", "user", "picture", pg.picFor, out], "", "picture");
                return;
            }
            if (ok && was === "add") {
                task.note = I18n.tr("%1 can sign in now, from the login screen.").arg(newName.text);
                newFull.text = ""; newName.text = ""; newPass.text = ""; newPass2.text = ""; pg.newAdmin = false; newName.typed = false;
            }
            if (ok && was === "password") task.note = I18n.tr("The password is changed.");
            if (ok && was === "admin") task.note = I18n.tr("This takes effect the next time they sign in.");
            if (ok && was === "picture") pg.shot++;
            if (ok && was === "remove") pg.open = "";
            pg.removing = false;
            pg.refresh();
            if (ok && (was === "picture" || was === "name") && pg.hub) pg.hub.refreshPerson();
        }
    }

    Column {
        id: head
        anchors {
            left: parent.left; right: parent.right; top: parent.top
            leftMargin: Tokens.s6; rightMargin: Tokens.s6; topMargin: Tokens.cards ? 0 : Tokens.s6
        }
        spacing: Tokens.s3
        Text {
            text: I18n.tr("Users"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle; font.weight: Tokens.cards ? Font.DemiBold : Font.Normal
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("Everyone who signs in to this computer has their own files, settings and password.")
            color: Tokens.inkMuted; font.family: Tokens.ui
            font.pixelSize: Tokens.fBody; wrapMode: Text.WordWrap
        }
        TaskNote { width: Math.min(parent.width, 720); task: task }
    }

    Flickable {
        id: flick
        anchors {
            left: parent.left; right: parent.right
            top: head.bottom; bottom: parent.bottom
            leftMargin: Tokens.s6; rightMargin: Tokens.s6
            topMargin: Tokens.s5; bottomMargin: Tokens.s6
        }
        contentWidth: width
        contentHeight: col.height + Tokens.s5
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
        WheelScroll { }

        Column {
            id: col
            width: Math.min(flick.width - Tokens.s3, Tokens.px(860))
            spacing: Tokens.s5

            SettingCard {
                width: col.width
                title: I18n.tr("PEOPLE")
                summary: "" + pg.people.length

                Repeater {
                    model: pg.people
                    Column {
                        id: person
                        required property var modelData
                        required property int index
                        readonly property bool unfolded: pg.open === person.modelData.name
                        readonly property string shown: person.modelData.full_name !== "" ? person.modelData.full_name : person.modelData.name
                        readonly property bool lastAdmin: person.modelData.admin && pg.adminCount === 1
                        width: parent ? parent.width : 0

                        Item {
                            width: parent.width
                            height: Tokens.px(64)
                            Rectangle {
                                visible: Tokens.cards
                                anchors.fill: parent
                                radius: Tokens.radiusCard
                                color: Tokens.tint5
                            }
                            Rectangle {
                                visible: person.index > 0 && !Tokens.cards
                                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Tokens.s4; rightMargin: Tokens.s4 }
                                height: 1; color: Tokens.lineSoft
                            }
                            ClippingRectangle {
                                id: face
                                anchors { left: parent.left; leftMargin: Tokens.s4; verticalCenter: parent.verticalCenter }
                                width: Tokens.px(40); height: width; radius: width / 2
                                color: Tokens.tint16
                                Text {
                                    anchors.centerIn: parent
                                    visible: pic.status !== Image.Ready
                                    text: person.shown.charAt(0).toUpperCase()
                                    color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.px(18)
                                }
                                Image {
                                    id: pic
                                    anchors.fill: parent
                                    // the file keeps its name, so a new picture needs a new address
                                    source: person.modelData.picture !== "" ? person.modelData.picture + "?" + pg.shot : ""
                                    cache: false; asynchronous: true
                                    sourceSize: Qt.size(128, 128)
                                    fillMode: Image.PreserveAspectCrop
                                }
                                // the picture is the button that changes it
                                Rectangle {
                                    anchors.fill: parent
                                    visible: faceHover.hovered && !task.busy
                                    color: Qt.rgba(0, 0, 0, 0.55)
                                    Text {
                                        anchors.centerIn: parent
                                        text: "photo_camera"; color: "white"
                                        font.family: "Material Symbols Rounded"; font.pixelSize: Tokens.px(18)
                                    }
                                }
                                HoverHandler { id: faceHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: pg.choosePicture(person.modelData.name) }
                                Accessible.role: Accessible.Button
                                Accessible.name: I18n.tr("Choose a picture")
                            }
                            Column {
                                anchors { left: face.right; leftMargin: Tokens.s3; right: edit.left; rightMargin: Tokens.s3; verticalCenter: parent.verticalCenter }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: person.shown; color: Tokens.ink
                                    font.family: Tokens.ui; font.pixelSize: Tokens.fRow; font.weight: Font.Medium
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: [person.modelData.full_name !== "" ? person.modelData.name : "",
                                        person.modelData.admin ? I18n.tr("Administrator") : I18n.tr("Standard"),
                                        person.modelData.current ? I18n.tr("You") : person.modelData.signed_in ? I18n.tr("Signed in") : ""]
                                        .filter(function (s) { return s !== ""; }).join(" · ")
                                    color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                                }
                            }
                            Btn {
                                id: edit
                                anchors { right: parent.right; rightMargin: Tokens.s4; verticalCenter: parent.verticalCenter }
                                text: person.unfolded ? I18n.tr("Done") : I18n.tr("Edit")
                                onAct: pg.show(person.modelData.name)
                            }
                        }

                        Loader {
                            width: parent.width
                            active: person.unfolded
                            visible: active
                            sourceComponent: Column {
                                width: person.width
                                SettingRow {
                                    anchors.left: parent.left; anchors.right: parent.right
                                    divider: true
                                    label: I18n.tr("Picture")
                                    desc: I18n.tr("Shown on the login screen, the lock screen and in Settings.")
                                    controlWidth: picBtns.width
                                    Row {
                                        id: picBtns
                                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                        spacing: Tokens.s2
                                        Btn { visible: person.modelData.picture !== ""; text: I18n.tr("Remove"); armed: !task.busy; onAct: task.run(["pkexec", "toren", "user", "picture", person.modelData.name, "--remove"], "", "picture") }
                                        Btn { text: I18n.tr("Choose"); armed: !task.busy; onAct: pg.choosePicture(person.modelData.name) }
                                    }
                                }
                                SettingRow {
                                    anchors.left: parent.left; anchors.right: parent.right
                                    divider: true
                                    label: I18n.tr("Full name")
                                    footH: 30
                                    Row {
                                        anchors.fill: parent
                                        spacing: Tokens.s2
                                        Field { id: fullField; width: Tokens.px(260); text: person.modelData.full_name; placeholder: person.modelData.name }
                                        Btn {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: I18n.tr("Save"); armed: !task.busy && fullField.text.trim() !== person.modelData.full_name
                                            onAct: task.run(["pkexec", "toren", "user", "full-name", person.modelData.name, fullField.text.trim()], "", "name")
                                        }
                                    }
                                }
                                SettingRow {
                                    id: passRow
                                    readonly property bool mine: person.modelData.current
                                    readonly property bool ready_: (!mine || curPass.text !== "") && pass1.text.length >= pg.minPassword && pass1.text === pass2.text
                                    function change() {
                                        if (!ready_ || task.busy) return;
                                        if (mine) task.run(["toren", "user", "password", person.modelData.name], curPass.text + "\n" + pass1.text + "\n", "password");
                                        else task.run(["pkexec", "toren", "user", "password", person.modelData.name], pass1.text + "\n", "password");
                                    }
                                    anchors.left: parent.left; anchors.right: parent.right
                                    divider: true
                                    label: mine ? I18n.tr("Change your password") : I18n.tr("Set a new password")
                                    desc: pg.passProblem(pass1.text, pass2.text)
                                    footH: 30
                                    Row {
                                        id: passFields
                                        anchors.fill: parent
                                        spacing: Tokens.s2
                                        readonly property real each: Math.min(Tokens.px(190), (width - passBtn.width - spacing * 3) / (passRow.mine ? 3 : 2))
                                        Field { id: curPass; visible: passRow.mine; width: passFields.each; secret: true; placeholder: I18n.tr("Current password") }
                                        Field { id: pass1; width: passFields.each; secret: true; placeholder: I18n.tr("New password") }
                                        Field { id: pass2; width: passFields.each; secret: true; placeholder: I18n.tr("Again"); onAccepted: passRow.change() }
                                        Btn { id: passBtn; anchors.verticalCenter: parent.verticalCenter; text: I18n.tr("Change"); armed: passRow.ready_ && !task.busy; onAct: passRow.change() }
                                    }
                                    Connections {
                                        target: task
                                        function onDone(ok, out, was) { if (ok && was === "password") { curPass.text = ""; pass1.text = ""; pass2.text = ""; } }
                                    }
                                }
                                SettingRow {
                                    anchors.left: parent.left; anchors.right: parent.right
                                    divider: true
                                    label: I18n.tr("Administrator")
                                    desc: person.lastAdmin ? I18n.tr("This computer needs at least one administrator.") : I18n.tr("Can install software and change the system.")
                                    controlWidth: Tokens.px(60)
                                    Sw {
                                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                        on: person.modelData.admin
                                        enabled: !task.busy && !person.lastAdmin
                                        opacity: enabled ? 1 : 0.5
                                        onToggled: (v) => task.run(["pkexec", "toren", "user", "admin", person.modelData.name, v ? "on" : "off"], "", "admin")
                                    }
                                }
                                SettingRow {
                                    anchors.left: parent.left; anchors.right: parent.right
                                    visible: !person.modelData.current
                                    divider: true
                                    label: pg.removing ? I18n.tr("Remove %1?").arg(person.shown) : I18n.tr("Remove this person")
                                    desc: person.modelData.signed_in ? I18n.tr("They are signed in. They have to sign out first.")
                                        : pg.removing ? I18n.tr("Deleting their files cannot be undone. Kept files stay in /home/%1.").arg(person.modelData.name)
                                        : I18n.tr("They can no longer sign in. You choose what happens to their files.")
                                    controlWidth: rmBtns.width
                                    Row {
                                        id: rmBtns
                                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                        spacing: Tokens.s2
                                        Btn { visible: !pg.removing; text: I18n.tr("Remove"); armed: !task.busy && !person.modelData.signed_in && !person.lastAdmin; onAct: pg.removing = true }
                                        // Cancel last: it lands under the pointer that just pressed Remove
                                        Btn { visible: pg.removing; text: I18n.tr("Delete files too"); armed: !task.busy; onAct: task.run(["pkexec", "toren", "user", "remove", person.modelData.name, "--delete-files"], "", "remove") }
                                        Btn { visible: pg.removing; text: I18n.tr("Remove, keep files"); primary: true; armed: !task.busy; onAct: task.run(["pkexec", "toren", "user", "remove", person.modelData.name], "", "remove") }
                                        Btn { visible: pg.removing; text: I18n.tr("Cancel"); onAct: pg.removing = false }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            SettingCard {
                width: col.width
                title: I18n.tr("ADD A PERSON")

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    label: I18n.tr("Name")
                    desc: I18n.tr("Their full name, and the short user name they sign in with. The user name cannot be changed later.")
                    footH: 30
                    Row {
                        anchors.fill: parent
                        spacing: Tokens.s2
                        Field { id: newFull; width: Math.min(Tokens.px(260), (parent.width - Tokens.s2) / 2); placeholder: I18n.tr("Full name"); onEdited: if (!newName.typed) newName.text = pg.suggest(text) }
                        Field { id: newName; property bool typed: false; width: newFull.width; placeholder: I18n.tr("User name"); tabular: true; onEdited: (v) => typed = v !== "" }
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    label: I18n.tr("Password")
                    desc: pg.newProblem !== "" ? pg.newProblem : I18n.tr("At least %1 characters. They can change it here later.").arg(pg.minPassword)
                    footH: 30
                    Row {
                        anchors.fill: parent
                        spacing: Tokens.s2
                        Field { id: newPass; width: newFull.width; secret: true; placeholder: I18n.tr("Password") }
                        Field { id: newPass2; width: newFull.width; secret: true; placeholder: I18n.tr("Again") }
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    label: I18n.tr("Administrator")
                    desc: I18n.tr("Can install software and change the system.")
                    controlWidth: Tokens.px(60)
                    Sw {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        on: pg.newAdmin
                        onToggled: (v) => pg.newAdmin = v
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    label: I18n.tr("Add this person")
                    controlWidth: Tokens.px(110)
                    Btn {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: task.busy && task.tag === "add" ? I18n.tr("Adding") : I18n.tr("Add")
                        primary: true
                        armed: !task.busy && pg.newNameOk && pg.newProblem === "" && newPass.text.length >= pg.minPassword && newPass.text === newPass2.text
                        onAct: pg.addPerson()
                    }
                }
            }
        }
    }

    PickFile {
        id: picDlg
        title: I18n.tr("Choose a picture")
        fileFilters: ["*.png", "*.jpg", "*.jpeg", "*.webp"]
        onPicked: (p) => {
            picDlg.active = false;
            task.run(["toren", "user", "crop-picture", decodeURIComponent(("" + p).replace("file://", ""))], "", "crop");
        }
        onCanceled: picDlg.active = false
    }
}
