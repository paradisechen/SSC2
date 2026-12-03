// skylineOS 2 — AlbumScreen.qml (Full-Screen Switch 2 Album + Gallery/Drive Picker + Lightbox + Storage Browser)
import QtQuick 2.12
import "../layer_help"

FocusScope {
    id: albumRoot
    anchors.fill: parent

    property int selectedIndex: 0
    property int savedSelectedIndex: 0
    property bool hasLoadedOnce: false
    property int lightboxIndex: -1
    property string folderLabel: (api.memory.has("Photos Directory") && api.memory.get("Photos Directory") !== "") ? String(api.memory.get("Photos Directory")) : (api.memory.has("Gallery Folder Label") && api.memory.get("Gallery Folder Label") !== "" ? String(api.memory.get("Gallery Folder Label")) : "/storage/emulated/0/Pictures")
    property var folderModelObj: null
    property var _activeFileDialog: null
    property var candidateFolders: [
        "/storage/emulated/0/Pictures/Screenshots",
        "/storage/emulated/0/DCIM/Screenshots",
        "/storage/emulated/0/DCIM/Camera",
        "/storage/emulated/0/Pictures",
        "/storage/emulated/0/Download",
        "/storage/emulated/0/Downloads",
        "/storage/emulated/0/DCIM",
        "/sdcard/Pictures/Screenshots",
        "/sdcard/DCIM/Camera",
        "/storage/emulated/0"
    ]
    property int probeIdx: 0
    property bool userPickedFolder: false
    onSelectedIndexChanged: {
        if (selectedIndex >= 0) savedSelectedIndex = selectedIndex;
    }
    property bool isDarkPage: (settings.appearanceMode === "Dark") || (settings.appearanceMode === "Auto" && settings.darkMode === "Yes")
    property color pageBg: isDarkPage ? "#1A1C21" : "#EFEFEF"
    property color cardBg: isDarkPage ? "#252830" : "#FFFFFF"
    property color textMain: isDarkPage ? "#F3F4F6" : "#1F2329"
    property color textMuted: isDarkPage ? "#9CA3AF" : "#5E6570"
    property color dividerColor: isDarkPage ? "#383B44" : "#C8C8C8"

    ListModel { id: photosModel }

    function normalizeDisplayMediaUrl(rawUrl) {
        var s = String(rawUrl || "").trim();
        if (s === "") return "";
        if (s.indexOf("content://") === 0 || s.indexOf("file://") === 0 || s.indexOf("http://") === 0 || s.indexOf("https://") === 0 || s.indexOf("qrc:/") === 0 || s.indexOf("../") === 0) {
            return s;
        }
        if (s.indexOf("/") === 0) return "file://" + s;
        return s;
    }

    function loadSavedGalleryPhotos() {
        if (typeof api === "undefined" || !api.memory || !api.memory.has("ALBUM_CUSTOM_PHOTOS_JSON")) return [];
        try {
            var parsed = JSON.parse(String(api.memory.get("ALBUM_CUSTOM_PHOTOS_JSON") || "[]"));
            return Array.isArray(parsed) ? parsed : [];
        } catch (e) {
            return [];
        }
    }

    function saveImportedGalleryUrls(urls) {
        if (!urls || urls.length === 0) return;
        var list = loadSavedGalleryPhotos();
        var seen = {};
        for (var i = 0; i < list.length; i++) {
            if (list[i] && list[i].url) seen[String(list[i].url)] = true;
        }
        for (var u = 0; u < urls.length; u++) {
            var clean = normalizeDisplayMediaUrl(urls[u]);
            if (clean === "" || seen[clean]) continue;
            seen[clean] = true;
            var nameGuess = "Photo";
            try {
                var stripped = clean.split("?")[0];
                var segs = stripped.split("/");
                var last = decodeURIComponent(segs[segs.length - 1] || "");
                if (last && last.indexOf(":") >= 0) {
                    var sub = last.split(":");
                    last = sub[sub.length - 1] || last;
                }
                if (last !== "") nameGuess = last;
            } catch (eN) {}
            list.unshift({ title: nameGuess, url: clean, ts: Date.now() });
        }
        if (list.length > 160) list = list.slice(0, 160);
        if (typeof api !== "undefined" && api.memory) {
            api.memory.set("ALBUM_CUSTOM_PHOTOS_JSON", JSON.stringify(list));
        }
    }

    function openNativeGalleryDrivePicker() {
        navSound.play();
        if (typeof saveMultitaskState === "function") saveMultitaskState();
        if (typeof api !== "undefined" && api.memory) {
            api.memory.unset("EXPLICIT_SLEEP_LOCK");
            api.memory.set("EXTERNAL_APP_SWITCH", "1");
        }
        if (_activeFileDialog) {
            try { _activeFileDialog.destroy(); } catch (eD) {}
            _activeFileDialog = null;
        }
        var dialogDefs = [
            'import QtQuick 2.12; import QtQuick.Dialogs 1.3; FileDialog { title: "Select Photos from Gallery / Drive"; selectExisting: true; selectMultiple: true; nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.gif *.bmp *.heic *.heif)", "All files (*)"] }',
            'import QtQuick 2.12; import QtQuick.Dialogs 1.2; FileDialog { title: "Select Photos from Gallery / Drive"; selectExisting: true; selectMultiple: true; nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.gif *.bmp *.heic)", "All files (*)"] }',
            'import QtQuick 2.12; import Qt.labs.platform 1.1; FileDialog { title: "Select Photos from Gallery / Drive"; fileMode: FileDialog.OpenFiles; nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.gif *.bmp *.heic *.heif)", "All files (*)"] }'
        ];
        var dlg = null;
        for (var i = 0; i < dialogDefs.length; i++) {
            try {
                dlg = Qt.createQmlObject(dialogDefs[i], albumRoot, "albumNativeFileDlg_" + i);
                if (dlg) break;
            } catch (errDlg) { dlg = null; }
        }
        if (!dlg) {
            openFolderPath("__gallery__", true);
            return;
        }
        _activeFileDialog = dlg;
        dlg.accepted.connect(function() {
            var picked = [];
            try {
                if (dlg.fileUrls && dlg.fileUrls.length > 0) {
                    for (var j = 0; j < dlg.fileUrls.length; j++) picked.push(String(dlg.fileUrls[j]));
                } else if (dlg.fileUrl && String(dlg.fileUrl) !== "") {
                    picked.push(String(dlg.fileUrl));
                } else if (dlg.files && dlg.files.length > 0) {
                    for (var f = 0; f < dlg.files.length; f++) picked.push(String(dlg.files[f]));
                } else if (dlg.file && String(dlg.file) !== "") {
                    picked.push(String(dlg.file));
                }
            } catch (ePick) {}
            if (picked.length > 0) {
                albumRoot.saveImportedGalleryUrls(picked);
                albumRoot.openFolderPath("__gallery__", true);
                turnOnSfx.play();
            }
            if (typeof api !== "undefined" && api.memory) api.memory.unset("EXTERNAL_APP_SWITCH");
            albumRoot.forceActiveFocus();
        });
        dlg.rejected.connect(function() {
            if (typeof api !== "undefined" && api.memory) api.memory.unset("EXTERNAL_APP_SWITCH");
            albumRoot.forceActiveFocus();
        });
        try {
            dlg.open();
        } catch (eOpen) {
            openFolderPath("__gallery__", true);
        }
    }

    function isParentFolderAvailable() {
        if (folderLabel === "__gallery__" || folderLabel === "__captures__") return false;
        var clean = String(folderLabel || "").replace(/\/+$/, "");
        return clean.lastIndexOf("/") > 0 && clean !== "/storage/emulated/0" && clean !== "/";
    }

    function navigateUpFolder() {
        var clean = String(folderLabel || "").replace(/\/+$/, "");
        var slash = clean.lastIndexOf("/");
        if (slash > 0) {
            userPickedFolder = true;
            folderLabel = clean.slice(0, slash);
            initFolderModel();
        }
    }

    function openFolderPath(pathStr, markManual) {
        if (markManual) userPickedFolder = true;
        folderLabel = String(pathStr || "/storage/emulated/0/Pictures");
        savedSelectedIndex = 0;
        initFolderModel();
    }

    function appendGameScreenshotsFallback() {
        if (typeof api === "undefined" || !api.allGames) return;
        for (var i = 0; i < api.allGames.count; i++) {
            var g = api.allGames.get(i);
            if (!g) continue;
            var shots = g.assets ? g.assets.screenshots : null;
            if (shots && shots.length > 0) {
                for (var s = 0; s < Math.min(shots.length, 2); s++) {
                    if (shots[s] && shots[s] !== "") photosModel.append({ title: g.title, url: shots[s], isDir: false, filePath: "" });
                }
            } else if (g.assets && g.assets.background && g.assets.background !== "") {
                photosModel.append({ title: g.title, url: g.assets.background, isDir: false, filePath: "" });
            }
        }
    }

    function syncFolderModel() {
        if (folderLabel === "__gallery__") {
            photosModel.clear();
            var saved = loadSavedGalleryPhotos();
            for (var gi = 0; gi < saved.length; gi++) {
                if (saved[gi] && saved[gi].url) {
                    photosModel.append({ title: String(saved[gi].title || "Photo"), url: normalizeDisplayMediaUrl(saved[gi].url), isDir: false, filePath: String(saved[gi].url) });
                }
            }
            hasLoadedOnce = true;
            selectedIndex = photosModel.count > 0 ? Math.max(0, Math.min(savedSelectedIndex, photosModel.count - 1)) : 0;
            lightboxIndex = -1;
            return;
        }
        if (folderLabel === "__captures__") {
            photosModel.clear();
            appendGameScreenshotsFallback();
            hasLoadedOnce = true;
            selectedIndex = photosModel.count > 0 ? Math.max(0, Math.min(savedSelectedIndex, photosModel.count - 1)) : 0;
            lightboxIndex = -1;
            return;
        }
        // Wait while FolderListModel status === 2 (Loading)
        if (folderModelObj && folderModelObj.status === 2) {
            return;
        }
        photosModel.clear();
        var addedFiles = 0;
        var addedDirs = 0;
        if (folderModelObj && folderModelObj.count > 0) {
            for (var k = 0; k < folderModelObj.count && (addedFiles + addedDirs) < 160; k++) {
                var fUrl = "";
                var fName = "";
                var fPath = "";
                var isDir = false;
                try {
                    isDir = Boolean(folderModelObj.get(k, "fileIsDir"));
                    fUrl = String(folderModelObj.get(k, "fileURL") || folderModelObj.get(k, "fileUrl") || "");
                    fName = String(folderModelObj.get(k, "fileName") || "");
                    fPath = String(folderModelObj.get(k, "filePath") || "");
                } catch (e) {}
                if (fUrl === "" && fPath !== "") {
                    fUrl = (fPath.indexOf("/") === 0 ? "file://" + fPath : "file:///" + fPath);
                }
                if (fName === "" && fPath !== "") {
                    var segs = fPath.split("/");
                    fName = segs[segs.length - 1] || "Photo";
                }
                if (isDir) {
                    if (fName !== "." && fName !== ".." && fName.charAt(0) !== ".") {
                        var dirDest = fPath !== "" ? fPath : fUrl.replace(/^file:\/\//, "");
                        photosModel.append({ title: fName, url: "", isDir: true, filePath: dirDest });
                        addedDirs++;
                    }
                } else if (fUrl !== "") {
                    photosModel.append({ title: fName || "Photo", url: normalizeDisplayMediaUrl(fUrl), isDir: false, filePath: fPath });
                    addedFiles++;
                }
            }
        }
        if (addedFiles === 0) {
            if (!userPickedFolder && probeIdx < candidateFolders.length) {
                var nextDir = candidateFolders[probeIdx];
                probeIdx += 1;
                if (nextDir !== folderLabel) {
                    folderLabel = nextDir;
                    initFolderModel();
                    return;
                }
            }
            if (!userPickedFolder && addedDirs === 0) {
                var gal = loadSavedGalleryPhotos();
                if (gal.length > 0) {
                    folderLabel = "__gallery__";
                    syncFolderModel();
                    return;
                }
                appendGameScreenshotsFallback();
            }
        }
        hasLoadedOnce = true;
        selectedIndex = photosModel.count > 0 ? Math.max(0, Math.min(savedSelectedIndex, photosModel.count - 1)) : 0;
        lightboxIndex = -1;
    }

    function normalizedFolderUrl(rawPath) {
        var p = String(rawPath || "").trim();
        if (p === "" || p === "__gallery__" || p === "__captures__") p = "/storage/emulated/0/Pictures";
        if (p.indexOf("file://") === 0) return p;
        if (p.indexOf("/") !== 0) p = "/" + p;
        return "file://" + p;
    }

    function initFolderModel() {
        if (folderLabel === "__gallery__" || folderLabel === "__captures__") {
            syncFolderModel();
            return;
        }
        var targetUrl = normalizedFolderUrl(folderLabel);
        if (folderModelObj) {
            try {
                if (String(folderModelObj.folder || "") === targetUrl && folderModelObj.status !== 2) {
                    syncFolderModel();
                } else {
                    photosModel.clear();
                    folderModelObj.folder = targetUrl;
                }
            } catch (e) {}
            return;
        }
        var filterStr = '["*.png","*.jpg","*.jpeg","*.webp","*.gif","*.bmp","*.heic","*.heif"]';
        var candidates = [
            'import QtQuick 2.12; import Qt.labs.folderlistmodel 2.12; FolderListModel { showDirs: true; showFiles: true; showDirsFirst: true; showDotAndDotDot: false; caseSensitive: false; nameFilters: ' + filterStr + ' }',
            'import QtQuick 2.12; import Qt.labs.folderlistmodel 2.1; FolderListModel { showDirs: true; showFiles: true; showDirsFirst: true; showDotAndDotDot: false; caseSensitive: false; nameFilters: ' + filterStr + ' }',
            'import QtQuick 2.12; import Qt.labs.folderlistmodel 2.0; FolderListModel { showDirs: true; showFiles: true; showDirsFirst: true; showDotAndDotDot: false; nameFilters: ' + filterStr + ' }'
        ];
        for (var c = 0; c < candidates.length; c++) {
            try {
                var obj = Qt.createQmlObject(candidates[c], albumRoot, "albumFolderModel_" + c);
                if (obj) {
                    folderModelObj = obj;
                    obj.folder = targetUrl;
                    return;
                }
            } catch (err) {}
        }
        if (!userPickedFolder) appendGameScreenshotsFallback();
    }

    Connections {
        target: albumRoot.folderModelObj
        ignoreUnknownSignals: true
        onCountChanged: {
            if (albumRoot.folderModelObj && albumRoot.folderModelObj.status !== 2) albumRoot.syncFolderModel();
        }
        onStatusChanged: {
            if (albumRoot.folderModelObj && albumRoot.folderModelObj.status !== 2) albumRoot.syncFolderModel();
        }
    }

    function openItemAt(idx) {
        if (idx < 0 || idx >= photosModel.count) return;
        var it = photosModel.get(idx);
        if (it && it.isDir && it.filePath) {
            navSound.play();
            openFolderPath(it.filePath, true);
        } else {
            selectSfx.play();
            lightboxIndex = idx;
        }
    }

    function scanScreenshots() {
        probeIdx = 0;
        userPickedFolder = false;
        savedSelectedIndex = 0;
        folderLabel = (api.memory.has("Photos Directory") && api.memory.get("Photos Directory") !== "") ? String(api.memory.get("Photos Directory")) : (api.memory.has("Gallery Folder Label") && api.memory.get("Gallery Folder Label") !== "" ? String(api.memory.get("Gallery Folder Label")) : "/storage/emulated/0/Pictures");
        initFolderModel();
    }

    onVisibleChanged: {
        if (visible) {
            if (!hasLoadedOnce) {
                scanScreenshots();
            } else {
                selectedIndex = photosModel.count > 0 ? Math.max(0, Math.min(savedSelectedIndex, photosModel.count - 1)) : 0;
            }
            albumRoot.forceActiveFocus();
        }
    }

    Keys.onLeftPressed: { if (photosModel.count === 0) return; navSound.play(); if (lightboxIndex >= 0) lightboxIndex = (lightboxIndex - 1 + photosModel.count) % photosModel.count; else selectedIndex = (selectedIndex - 1 + photosModel.count) % photosModel.count; }
    Keys.onRightPressed: { if (photosModel.count === 0) return; navSound.play(); if (lightboxIndex >= 0) lightboxIndex = (lightboxIndex + 1) % photosModel.count; else selectedIndex = (selectedIndex + 1) % photosModel.count; }
    Keys.onUpPressed: { if (lightboxIndex >= 0 || photosModel.count === 0) return; navSound.play(); selectedIndex = Math.max(0, selectedIndex - 4); }
    Keys.onDownPressed: { if (lightboxIndex >= 0 || photosModel.count === 0) return; navSound.play(); selectedIndex = Math.min(photosModel.count - 1, selectedIndex + 4); }
    Keys.onBackPressed: { event.accepted = true; backSfx.play(); lightboxIndex = -1; showHomeScreen(); }
    Keys.onEscapePressed: { event.accepted = true; backSfx.play(); if (lightboxIndex >= 0) lightboxIndex = -1; else showHomeScreen(); }
    Keys.onReleased: {
        if (typeof root !== "undefined" && typeof root.handleGlobalSleepCombo === "function")
            root.handleGlobalSleepCombo(event.key, false, event.isAutoRepeat);
    }

    Keys.onPressed: {
        if (typeof root !== "undefined" && typeof root.handleGlobalSleepCombo === "function" && root.handleGlobalSleepCombo(event.key, true, event.isAutoRepeat)) { event.accepted = true; return; }
        if (api.keys.isAccept(event) && !event.isAutoRepeat) {
            event.accepted = true;
            if (lightboxIndex < 0 && photosModel.count > 0) {
                openItemAt(selectedIndex);
            } else if (lightboxIndex < 0 && photosModel.count === 0) {
                openNativeGalleryDrivePicker();
            }
        } else if ((event.key === Qt.Key_X || api.keys.isFilters(event) || api.keys.isDetails(event)) && !event.isAutoRepeat && lightboxIndex < 0) {
            event.accepted = true;
            openNativeGalleryDrivePicker();
        } else if (api.keys.isPrevPage(event) && !event.isAutoRepeat) {
            event.accepted = true;
            if (photosModel.count > 0) {
                navSound.play();
                if (lightboxIndex >= 0) lightboxIndex = (lightboxIndex - 1 + photosModel.count) % photosModel.count;
                else selectedIndex = Math.max(0, selectedIndex - 8);
            }
        } else if (api.keys.isNextPage(event) && !event.isAutoRepeat) {
            event.accepted = true;
            if (photosModel.count > 0) {
                navSound.play();
                if (lightboxIndex >= 0) lightboxIndex = (lightboxIndex + 1) % photosModel.count;
                else selectedIndex = Math.min(photosModel.count - 1, selectedIndex + 8);
            }
        } else if ((api.keys.isCancel(event) || event.key === Qt.Key_Escape || event.key === Qt.Key_B || event.key === Qt.Key_Backspace) && !event.isAutoRepeat) {
            event.accepted = true; backSfx.play();
            if (lightboxIndex >= 0) lightboxIndex = -1; else showHomeScreen();
        }
    }

    Rectangle { anchors.fill: parent; color: albumRoot.pageBg }

    Item {
        id: albumHeader
        anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: screenmargin; rightMargin: screenmargin }
        height: Math.round(screenheight * 0.112)
        Row {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter } spacing: vpx(12)
            Image { width: vpx(28); height: vpx(28); source: "../assets/images/navigation/ns2_album.svg"; fillMode: Image.PreserveAspectFit; smooth: true; anchors.verticalCenter: parent.verticalCenter }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                Text { text: tr("Album"); color: albumRoot.textMain; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.035); font.bold: true }
                Text {
                    text: albumRoot.folderLabel === "__gallery__" ? tr("Gallery / Google Drive") : (albumRoot.folderLabel === "__captures__" ? tr("Game Captures") : albumRoot.folderLabel)
                    color: albumRoot.textMuted; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.017)
                }
            }
        }
        Rectangle {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: addGalLbl.implicitWidth + vpx(26); height: vpx(36); radius: vpx(8)
            color: theme.accent
            Text { id: addGalLbl; anchors.centerIn: parent; text: tr("X · Pick from Gallery / Drive"); color: "#FFFFFF"; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.019); font.bold: true }
            MouseArea { anchors.fill: parent; onClicked: albumRoot.openNativeGalleryDrivePicker() }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: albumRoot.dividerColor }
    }

    Row {
        id: albumFolderStrip
        visible: albumRoot.lightboxIndex < 0
        anchors { top: albumHeader.bottom; topMargin: vpx(10); left: parent.left; right: parent.right; leftMargin: screenmargin; rightMargin: screenmargin }
        height: vpx(34)
        spacing: vpx(8)
        Rectangle {
            visible: albumRoot.isParentFolderAvailable()
            width: vpx(68); height: vpx(30); radius: vpx(8); color: albumRoot.cardBg; border.width: 1; border.color: albumRoot.dividerColor
            Text { anchors.centerIn: parent; text: ".. Up"; color: albumRoot.textMain; font.family: titleFont.name; font.pixelSize: vpx(13); font.bold: true }
            MouseArea { anchors.fill: parent; onClicked: { navSound.play(); albumRoot.navigateUpFolder(); } }
        }
        Repeater {
            model: [
                { label: "Gallery / Drive", dir: "__gallery__" },
                { label: "Screenshots", dir: "/storage/emulated/0/Pictures/Screenshots" },
                { label: "Camera", dir: "/storage/emulated/0/DCIM/Camera" },
                { label: "Pictures", dir: "/storage/emulated/0/Pictures" },
                { label: "Downloads", dir: "/storage/emulated/0/Download" },
                { label: "DCIM", dir: "/storage/emulated/0/DCIM" },
                { label: "Storage", dir: "/storage/emulated/0" },
                { label: "Game Captures", dir: "__captures__" }
            ]
            delegate: Rectangle {
                property bool cur: albumRoot.folderLabel === modelData.dir
                width: fTxt.implicitWidth + vpx(20); height: vpx(30); radius: vpx(8)
                color: cur ? "#215FE5" : albumRoot.cardBg
                border.width: 1; border.color: cur ? "#215FE5" : albumRoot.dividerColor
                Text { id: fTxt; anchors.centerIn: parent; text: tr(modelData.label); color: cur ? "#FFFFFF" : albumRoot.textMain; font.family: titleFont.name; font.pixelSize: vpx(13); font.bold: cur }
                MouseArea { anchors.fill: parent; onClicked: { navSound.play(); albumRoot.openFolderPath(modelData.dir, true); } }
            }
        }
    }

    Item {
        anchors { top: albumFolderStrip.visible ? albumFolderStrip.bottom : albumHeader.bottom; bottom: albumFooter.top; left: parent.left; right: parent.right; margins: vpx(20) }
        Item {
            visible: albumRoot.lightboxIndex >= 0 && albumRoot.lightboxIndex < photosModel.count
            anchors.fill: parent
            Image {
                anchors { top: parent.top; bottom: shotCaption.top; bottomMargin: vpx(10); left: parent.left; right: parent.right }
                source: (albumRoot.lightboxIndex >= 0 && albumRoot.lightboxIndex < photosModel.count) ? photosModel.get(albumRoot.lightboxIndex).url : ""
                fillMode: Image.PreserveAspectFit; smooth: true; asynchronous: true
            }
            Text {
                id: shotCaption; anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                text: (albumRoot.lightboxIndex >= 0 && albumRoot.lightboxIndex < photosModel.count) ? photosModel.get(albumRoot.lightboxIndex).title : ""
                color: albumRoot.textMuted; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.022)
            }
        }
        Column {
            visible: photosModel.count === 0
            anchors.centerIn: parent
            width: parent.width * 0.76
            spacing: vpx(16)
            Text {
                width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                text: (albumRoot.folderLabel === "__gallery__")
                    ? tr("No photos imported from Gallery / Drive yet. Press X or tap below to pick images from your device Gallery or Google Drive.")
                    : tr("This internal storage folder looks empty or Android storage permissions are blocked for Pegasus. Tap below to pick directly from Gallery / Google Drive, or enable Photos/Files access for Pegasus in Android Settings.")
                color: albumRoot.textMuted; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.022); lineHeight: 1.3
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: emptyPickLbl.implicitWidth + vpx(36); height: vpx(44); radius: height / 2
                color: theme.accent
                Text { id: emptyPickLbl; anchors.centerIn: parent; text: tr("Open Gallery / Google Drive"); color: "#FFFFFF"; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.021); font.bold: true }
                MouseArea { anchors.fill: parent; onClicked: albumRoot.openNativeGalleryDrivePicker() }
            }
        }
        GridView {
            visible: albumRoot.lightboxIndex < 0 && photosModel.count > 0; anchors.fill: parent
            cellWidth: Math.floor(width / 4); cellHeight: Math.round(cellWidth * 0.62); clip: true
            model: photosModel; currentIndex: albumRoot.selectedIndex
            delegate: Item {
                width: GridView.view.cellWidth; height: GridView.view.cellHeight
                Rectangle {
                    anchors.fill: parent; anchors.margins: vpx(6); radius: vpx(10); color: albumRoot.cardBg
                    border.width: albumRoot.selectedIndex === index ? vpx(3) : 1; border.color: albumRoot.selectedIndex === index ? "#215FE5" : albumRoot.dividerColor
                    clip: true
                    Item {
                        visible: !!model.isDir
                        anchors { top: parent.top; left: parent.left; right: parent.right; bottom: albumTileBar.top; topMargin: vpx(12) }
                        Item {
                            anchors.centerIn: parent
                            width: vpx(66); height: vpx(52)
                            Rectangle { x: vpx(2); y: 0; width: vpx(28); height: vpx(14); radius: vpx(4); color: "#D97706" }
                            Rectangle { x: 0; y: vpx(8); width: parent.width; height: parent.height - vpx(8); radius: vpx(7); color: "#F59E0B" }
                            Rectangle { x: vpx(2); y: vpx(15); width: parent.width - vpx(4); height: parent.height - vpx(17); radius: vpx(6); color: "#FBBF24" }
                        }
                    }
                    Image {
                        visible: !model.isDir && model.url !== ""
                        anchors.fill: parent
                        source: model.isDir ? "" : url
                        fillMode: Image.PreserveAspectCrop
                        smooth: true; asynchronous: true
                    }
                    Rectangle { id: albumTileBar; anchors { bottom: parent.bottom; left: parent.left; right: parent.right } height: vpx(26); color: model.isDir ? "#D9181A20" : "#99000000"
                        Text { anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right; leftMargin: vpx(8); rightMargin: vpx(8) } text: title; color: "#FFFFFF"; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.016); font.bold: !!model.isDir; elide: Text.ElideRight }
                    }
                    MouseArea { anchors.fill: parent; onClicked: { albumRoot.selectedIndex = index; albumRoot.openItemAt(index); } }
                }
            }
        }
    }

    Item {
        id: albumFooter
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: screenmargin; rightMargin: screenmargin }
        height: Math.round(screenheight * 0.088)
        Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: albumRoot.dividerColor }
        Image { anchors { left: parent.left; verticalCenter: parent.verticalCenter } width: vpx(36); height: vpx(26); source: "../assets/images/navigation/ns2_controller_glyph.svg"; fillMode: Image.PreserveAspectFit; smooth: true }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: vpx(20)
            Row {
                visible: albumRoot.lightboxIndex < 0
                spacing: vpx(8); anchors.verticalCenter: parent.verticalCenter
                SwitchButtonIcon { anchors.verticalCenter: parent.verticalCenter; button: "X"; iconSize: vpx(26); iconColor: theme.accent }
                Text { text: tr("Gallery / Drive"); color: albumRoot.textMain; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.023); anchors.verticalCenter: parent.verticalCenter }
                MouseArea { anchors.fill: parent; onClicked: albumRoot.openNativeGalleryDrivePicker() }
            }
            Row {
                spacing: vpx(8); anchors.verticalCenter: parent.verticalCenter
                SwitchButtonIcon { anchors.verticalCenter: parent.verticalCenter; button: "B"; iconSize: vpx(26); iconColor: albumRoot.textMain }
                Text { text: tr("Back"); color: albumRoot.textMain; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.023); anchors.verticalCenter: parent.verticalCenter }
                MouseArea { anchors.fill: parent; onClicked: { backSfx.play(); if (albumRoot.lightboxIndex >= 0) albumRoot.lightboxIndex = -1; else showHomeScreen(); } }
            }
        }
    }
}

