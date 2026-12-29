import QtQuick
import Quickshell.Io
import qs.Ui.Singletons

// Looks after a settings file people also edit by hand. When it cannot be read (a
// comma left out), Settings shows the defaults, and the next change would write
// those over everything else in it. So the text is kept beside the file first, and
// the file may be written only once the copy is there.
FileView {
    id: copy
    required property string of
    property bool safe: true
    property string said: ""
    readonly property string name: copy.of.replace(/.*\//, "")

    printErrors: false
    atomicWrites: true
    blockWrites: true

    // What the file holds; {} when it is new or damaged.
    function read(text) {
        var d = {};
        try { if (text.trim() !== "") d = JSON.parse(text); } catch (e) { d = null; }
        if (d !== null && typeof d === "object" && !Array.isArray(d)) {
            copy.safe = true;
            copy.said = "";
            return d;
        }
        copy.safe = false;
        copy.said = I18n.tr("%1 is damaged and could not be copied, so nothing is changed in it.").arg(copy.name);
        // named after what is in it: the same text is kept once, whoever finds it
        copy.path = copy.of + ".damaged-" + Qt.md5(text).slice(0, 8);
        copy.setText(text);
        return {};
    }
    function unread(error) {
        copy.safe = false;
        copy.said = I18n.tr("%1 could not be read, so nothing is changed in it.").arg(copy.name) + " " + FileViewError.toString(error);
    }
    onSaved: {
        copy.safe = true;
        copy.said = I18n.tr("%1 is damaged, so the defaults are shown. It is kept as %2.").arg(copy.name).arg(copy.path.replace(/.*\//, ""));
    }
}
