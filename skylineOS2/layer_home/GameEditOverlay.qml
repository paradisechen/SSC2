// skylineOS 2 — GameEditOverlay.qml (Switch 2 Centered Artwork + Background + Name Overlay, with 3-Option Visual SteamGridDB / Google / Gallery Artwork Picker)
import QtQuick 2.12
import QtGraphicalEffects 1.0
import "../layer_help"

FocusScope {
    id: editRoot
    anchors.fill: parent
    z: 300
    visible: isOpen || sheet.y < (parent.height - 1) || dimBg.opacity > 0.01

    property bool isOpen: false
    property bool fromDetail: false
    property var targetGame: null

    property string draftTitle: ""
    property string draftCover: ""
    property string draftBg: ""
    property string draftConsole: ""
    property string draftYear: ""

    property string focusZone: "cover" // "cover" | "bg" | "title" | "console" | "year" | "save" | "close"
    property bool pickerOpen: false
    property string pickerTarget: "cover" // "cover" | "bg"
    property string pickerSource: "__steamgriddb__" // "__steamgriddb__" | "__google__" | "__gallery__"
    property string pickerSearchQuery: ""
    property string pickerStatusText: ""
    property bool pickerLoading: false
    property int pickerIndex: 0
    property int pickerSearchSeq: 0
    property var pickerSeenUrls: ({})
    property var pickerModelObj: null
    property var _activePickerDialog: null

    property var pickerSourceButtons: [
        { id: "__steamgriddb__", label: "SteamGridDB" },
        { id: "__google__", label: "Google Images" },
        { id: "__gallery__", label: "Gallery / Drive" }
    ]

    property var consoleChoices: [
        "Nintendo Switch",
        "Nintendo 3DS",
        "GameCube",
        "Wii",
        "Wii U",
        "Nintendo 64",
        "SNES",
        "NES",
        "Game Boy Advance",
        "PSP",
        "PlayStation 2",
        "Android"
    ]

    signal closed()

    ListModel { id: deviceImagesModel }

    function readOrigTitle(g) {
        return g ? String(g.title || "") : "";
    }

    function normalizeMediaUrl(rawUrl) {
        var s = String(rawUrl || "").trim();
        if (s === "") return "";
        if (s.indexOf("content://") === 0 || s.indexOf("file://") === 0 || s.indexOf("http://") === 0 || s.indexOf("https://") === 0 || s.indexOf("qrc:/") === 0 || s.indexOf("../") === 0) {
            return s;
        }
        if (s.indexOf("/") === 0) return "file://" + s;
        return s;
    }

    property var _localScanCandidates: []
    property int _localScanIdx: 0

    function isGoodArtUrl(u) {
        var s = String(u || "").trim();
        if (s === "" || (s.indexOf("http://") !== 0 && s.indexOf("https://") !== 0)) return false;
        var low = s.toLowerCase();
        if (low.indexOf(".svg") >= 0 || low.indexOf("favicon") >= 0 || low.indexOf("blank.gif") >= 0) return false;
        return true;
    }

    function appendUniqueArtItem(nameStr, urlStr, thumbStr) {
        var cleanUrl = normalizeMediaUrl(urlStr);
        if (cleanUrl === "" || pickerSeenUrls[cleanUrl]) return;
        pickerSeenUrls[cleanUrl] = true;
        var cleanThumb = normalizeMediaUrl(thumbStr || cleanUrl);
        if (cleanThumb === "") cleanThumb = cleanUrl;
        deviceImagesModel.append({
            name: String(nameStr || "Artwork"),
            url: cleanUrl,
            thumbUrl: cleanThumb,
            isDir: false,
            filePath: ""
        });
    }

    function loadGalleryCustomPhotos() {
        if (typeof api === "undefined" || !api.memory || !api.memory.has("ALBUM_CUSTOM_PHOTOS_JSON")) return [];
        try {
            var parsed = JSON.parse(String(api.memory.get("ALBUM_CUSTOM_PHOTOS_JSON") || "[]"));
            return Array.isArray(parsed) ? parsed : [];
        } catch (e) {
            return [];
        }
    }

    function savePickedPhotoToGallery(cleanUrl) {
        if (!cleanUrl || cleanUrl === "") return;
        var list = loadGalleryCustomPhotos();
        for (var i = 0; i < list.length; i++) {
            if (list[i] && String(list[i].url) === cleanUrl) return;
        }
        var label = "Imported Photo";
        try {
            var segs = cleanUrl.split("?")[0].split("/");
            var last = decodeURIComponent(segs[segs.length - 1] || "");
            if (last !== "") label = last;
        } catch (e) {}
        list.unshift({ title: label, url: cleanUrl, ts: Date.now() });
        if (list.length > 160) list = list.slice(0, 160);
        if (typeof api !== "undefined" && api.memory) {
            api.memory.set("ALBUM_CUSTOM_PHOTOS_JSON", JSON.stringify(list));
        }
    }

    function sendArtworkXhr(url, refererUrl, authHeader, onDone) {
        try {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", url, true);
            xhr.timeout = 6500;
            try {
                xhr.setRequestHeader("Accept", "application/json, text/html, */*");
                if (refererUrl && refererUrl !== "") xhr.setRequestHeader("Referer", refererUrl);
                if (authHeader && authHeader !== "") xhr.setRequestHeader("Authorization", authHeader);
            } catch (eHdr) {}
            xhr.onreadystatechange = function() {
                if (xhr.readyState === XMLHttpRequest.DONE) {
                    onDone(xhr.status, String(xhr.responseText || ""));
                }
            };
            xhr.ontimeout = function() { onDone(0, ""); };
            xhr.onerror = function() { onDone(0, ""); };
            xhr.send();
        } catch (eXhr) {
            onDone(0, "");
        }
    }

    function updatePickerSearchStatus(labelPrefix) {
        if (deviceImagesModel.count > 0) {
            editRoot.pickerLoading = false;
            editRoot.pickerStatusText = labelPrefix + " · " + deviceImagesModel.count + " artworks";
        }
    }

    function fetchWikimediaArtSource(queryText, targetKind, labelPrefix, seq) {
        var wpQuery = queryText + (targetKind === "bg" ? " video game" : " game");
        var wpUrl = "https://en.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=" + encodeURIComponent(wpQuery) + "&gsrlimit=8&prop=pageimages&piprop=original|thumbnail&pithumbsize=1080&format=json&origin=*";
        sendArtworkXhr(wpUrl, "", "", function(st, body) {
            if (editRoot.pickerSearchSeq !== seq || !editRoot.pickerOpen) return;
            if (st >= 200 && st < 400 && body !== "") {
                try {
                    var parsed = JSON.parse(body);
                    var pages = parsed && parsed.query ? parsed.query.pages : null;
                    if (pages) {
                        var keys = Object.keys(pages);
                        for (var i = 0; i < keys.length && deviceImagesModel.count < 28; i++) {
                            var pg = pages[keys[i]];
                            if (!pg) continue;
                            var imgObj = pg.original || pg.thumbnail;
                            var thumbObj = pg.thumbnail || pg.original;
                            if (imgObj && imgObj.source && isGoodArtUrl(imgObj.source)) {
                                appendUniqueArtItem(String(pg.title || queryText), imgObj.source, thumbObj && thumbObj.source ? thumbObj.source : imgObj.source);
                            }
                        }
                    }
                } catch (eWp) {}
            }
            updatePickerSearchStatus(labelPrefix);
        });

        var cmQuery = queryText + (targetKind === "bg" ? " wallpaper" : " cover");
        var cmUrl = "https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrnamespace=6&gsrsearch=" + encodeURIComponent(cmQuery) + "&gsrlimit=8&prop=imageinfo&iiprop=url&iiurlwidth=900&format=json&origin=*";
        sendArtworkXhr(cmUrl, "", "", function(stC, bodyC) {
            if (editRoot.pickerSearchSeq !== seq || !editRoot.pickerOpen) return;
            if (stC >= 200 && stC < 400 && bodyC !== "") {
                try {
                    var parsedC = JSON.parse(bodyC);
                    var pagesC = parsedC && parsedC.query ? parsedC.query.pages : null;
                    if (pagesC) {
                        var keysC = Object.keys(pagesC);
                        for (var j = 0; j < keysC.length && deviceImagesModel.count < 28; j++) {
                            var pgC = pagesC[keysC[j]];
                            var info = (pgC && pgC.imageinfo && pgC.imageinfo.length > 0) ? pgC.imageinfo[0] : null;
                            if (info && info.url && isGoodArtUrl(info.url)) {
                                var lbl = String(pgC.title || queryText).replace(/^File:/i, "");
                                if (lbl.length > 36) lbl = lbl.slice(0, 36);
                                appendUniqueArtItem(lbl, info.url, info.thumburl || info.url);
                            }
                        }
                    }
                } catch (eCm) {}
            }
            updatePickerSearchStatus(labelPrefix);
        });
    }

    function fetchCheapSharkArtSource(queryText, targetKind, labelPrefix, seq) {
        var csUrl = "https://www.cheapshark.com/api/1.0/games?title=" + encodeURIComponent(queryText) + "&limit=8";
        sendArtworkXhr(csUrl, "", "", function(st, body) {
            if (editRoot.pickerSearchSeq !== seq || !editRoot.pickerOpen) return;
            if (st >= 200 && st < 400 && body !== "") {
                try {
                    var list = JSON.parse(body);
                    if (Array.isArray(list)) {
                        for (var i = 0; i < list.length && deviceImagesModel.count < 28; i++) {
                            var it = list[i];
                            if (!it) continue;
                            var appName = String(it.external || queryText);
                            if (it.steamAppID) {
                                var sid = String(it.steamAppID);
                                if (targetKind === "bg") {
                                    appendUniqueArtItem(appName + " Hero", "https://cdn.cloudflare.steamstatic.com/steam/apps/" + sid + "/library_hero.jpg", "");
                                    appendUniqueArtItem(appName + " Wide", "https://cdn.cloudflare.steamstatic.com/steam/apps/" + sid + "/header.jpg", "");
                                } else {
                                    appendUniqueArtItem(appName + " Grid", "https://cdn.cloudflare.steamstatic.com/steam/apps/" + sid + "/library_600x900_2x.jpg", "");
                                    appendUniqueArtItem(appName + " Cover", "https://cdn.cloudflare.steamstatic.com/steam/apps/" + sid + "/header.jpg", "");
                                }
                            }
                            if (it.thumb && isGoodArtUrl(it.thumb)) {
                                appendUniqueArtItem(appName, String(it.thumb).replace(/capsule_sm_120/gi, "header"), String(it.thumb));
                            }
                        }
                    }
                } catch (eCs) {}
            }
            updatePickerSearchStatus(labelPrefix);
        });
    }

    function fetchSteamGridApiV2Source(queryText, targetKind, seq) {
        var apiKey = (typeof settings !== "undefined" && settings && settings.steamGridDBAPIKey) ? String(settings.steamGridDBAPIKey).trim() : "";
        if (apiKey === "") return;
        var auth = "Bearer " + apiKey;
        var searchUrl = "https://www.steamgriddb.com/api/v2/search/autocomplete/" + encodeURIComponent(queryText);
        sendArtworkXhr(searchUrl, "", auth, function(st, body) {
            if (editRoot.pickerSearchSeq !== seq || !editRoot.pickerOpen) return;
            if (st < 200 || st >= 400 || body === "") return;
            try {
                var parsed = JSON.parse(body);
                var data = (parsed && parsed.success && Array.isArray(parsed.data)) ? parsed.data : [];
                if (data.length === 0 || !data[0] || !data[0].id) return;
                var gid = data[0].id;
                var gname = String(data[0].name || queryText);
                var kindPath = (targetKind === "bg") ? ("heroes/game/" + gid) : ("grids/game/" + gid);
                var artUrl = "https://www.steamgriddb.com/api/v2/" + kindPath + "?limit=12";
                sendArtworkXhr(artUrl, "", auth, function(st2, body2) {
                    if (editRoot.pickerSearchSeq !== seq || !editRoot.pickerOpen) return;
                    if (st2 >= 200 && st2 < 400 && body2 !== "") {
                        try {
                            var artParsed = JSON.parse(body2);
                            var artRows = (artParsed && artParsed.success && Array.isArray(artParsed.data)) ? artParsed.data : [];
                            for (var k = 0; k < artRows.length && deviceImagesModel.count < 28; k++) {
                                var row = artRows[k];
                                if (row && isGoodArtUrl(row.url)) {
                                    appendUniqueArtItem(gname, row.url, row.thumb || row.url);
                                }
                            }
                        } catch (eArt2) {}
                    }
                    updatePickerSearchStatus("SteamGridDB");
                });
            } catch (eSgd) {}
        });
    }

    function fetchDdgArtSource(queryText, labelPrefix, seq) {
        var pageUrl = "https://duckduckgo.com/?q=" + encodeURIComponent(queryText) + "&iax=images&ia=images";
        sendArtworkXhr(pageUrl, "", "", function(st, html) {
            if (editRoot.pickerSearchSeq !== seq || !editRoot.pickerOpen) return;
            if (st < 200 || st >= 400 || html === "") {
                editRoot.pickerLoading = false;
                if (deviceImagesModel.count === 0) editRoot.pickerStatusText = labelPrefix + " · 0 artworks (try Search Name)";
                return;
            }
            var m = /vqd=([^&"'\\]+)/i.exec(html);
            if (!m) m = /"vqd":"([^"]+)"/i.exec(html);
            if (!m || !m[1]) {
                editRoot.pickerLoading = false;
                if (deviceImagesModel.count === 0) editRoot.pickerStatusText = labelPrefix + " · 0 artworks (try Search Name)";
                return;
            }
            var apiUrl = "https://duckduckgo.com/i.js?l=us-en&o=json&q=" + encodeURIComponent(queryText) + "&vqd=" + encodeURIComponent(m[1]) + "&f=,,,,,&p=1";
            sendArtworkXhr(apiUrl, "https://duckduckgo.com/", "", function(st2, body) {
                if (editRoot.pickerSearchSeq !== seq || !editRoot.pickerOpen) return;
                editRoot.pickerLoading = false;
                if (st2 >= 200 && st2 < 400 && body !== "") {
                    try {
                        var parsed = JSON.parse(body);
                        var res = parsed && parsed.results ? parsed.results : [];
                        for (var i = 0; i < res.length && deviceImagesModel.count < 28; i++) {
                            var it = res[i];
                            if (!it || !isGoodArtUrl(it.image)) continue;
                            var ttl = String(it.title || labelPrefix);
                            if (ttl.length > 44) ttl = ttl.slice(0, 44);
                            appendUniqueArtItem(ttl, it.image, it.thumbnail || it.image);
                        }
                    } catch (eP) {}
                }
                if (deviceImagesModel.count > 0) {
                    editRoot.pickerStatusText = labelPrefix + " · " + deviceImagesModel.count + " artworks";
                } else {
                    editRoot.pickerStatusText = tr("No artwork found for \"") + editRoot.pickerSearchQuery + "\"";
                }
            });
        });
    }

    function fetchSteamStoreArtSource(queryText, targetKind, seq) {
        var stUrl = "https://store.steampowered.com/api/storesearch/?term=" + encodeURIComponent(queryText) + "&l=english&cc=us";
        sendArtworkXhr(stUrl, "", "", function(st, body) {
            if (editRoot.pickerSearchSeq !== seq || !editRoot.pickerOpen) return;
            if (st >= 200 && st < 400 && body !== "") {
                try {
                    var parsed = JSON.parse(body);
                    var items = parsed && parsed.items ? parsed.items : [];
                    var maxItems = Math.min(items.length, 5);
                    for (var i = 0; i < maxItems; i++) {
                        var it = items[i];
                        if (!it || !it.id) continue;
                        var appName = String(it.name || queryText);
                        if (targetKind === "bg") {
                            appendUniqueArtItem(appName + " Hero", "https://cdn.cloudflare.steamstatic.com/steam/apps/" + it.id + "/library_hero.jpg", "");
                            appendUniqueArtItem(appName + " Wide", "https://cdn.cloudflare.steamstatic.com/steam/apps/" + it.id + "/header.jpg", "");
                        } else {
                            appendUniqueArtItem(appName + " Grid", "https://cdn.cloudflare.steamstatic.com/steam/apps/" + it.id + "/library_600x900_2x.jpg", "");
                            appendUniqueArtItem(appName + " Cover", "https://cdn.cloudflare.steamstatic.com/steam/apps/" + it.id + "/header.jpg", "");
                        }
                    }
                } catch (eSt) {}
            }
            updatePickerSearchStatus("SteamGridDB");
        });
    }

    function fetchBingArtSource(queryText, seq) {
        var bingUrl = "https://www.bing.com/images/search?q=" + encodeURIComponent(queryText) + "&form=HDRSC2&first=1";
        sendArtworkXhr(bingUrl, "", "", function(st, html) {
            if (editRoot.pickerSearchSeq !== seq || !editRoot.pickerOpen) return;
            editRoot.pickerLoading = false;
            if (st >= 200 && st < 400 && html !== "") {
                var re = /murl&quot;:&quot;(https?:\/\/[^&"]+)&quot;/gi;
                var m;
                var added = 0;
                while ((m = re.exec(html)) !== null && added < 16 && deviceImagesModel.count < 28) {
                    var cleanUrl = String(m[1] || "").replace(/\\\//g, "/").trim();
                    if (isGoodArtUrl(cleanUrl)) {
                        appendUniqueArtItem(editRoot.pickerSearchQuery, cleanUrl, cleanUrl);
                        added++;
                    }
                }
            }
            updatePickerSearchStatus("Google Images");
        });
    }

    function openNativeImageChooser() {
        navSound.play();
        if (typeof saveMultitaskState === "function") saveMultitaskState();
        if (typeof api !== "undefined" && api.memory) {
            api.memory.unset("EXPLICIT_SLEEP_LOCK");
            api.memory.set("EXTERNAL_APP_SWITCH", "1");
        }
        if (_activePickerDialog) {
            try { _activePickerDialog.destroy(); } catch (eD) {}
            _activePickerDialog = null;
        }
        // Try Qt.labs.platform FIRST so Android Storage Access Framework / Gallery / Drive opens natively on RP5
        var dialogDefs = [
            'import QtQuick 2.12; import Qt.labs.platform 1.1; FileDialog { title: "Select Artwork from Gallery / Drive"; fileMode: FileDialog.OpenFile; nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.gif *.bmp *.heic *.heif)", "All files (*)"] }',
            'import QtQuick 2.12; import QtQuick.Dialogs 1.3; FileDialog { title: "Select Artwork from Gallery / Drive"; selectExisting: true; selectMultiple: false; nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.gif *.bmp *.heic *.heif)", "All files (*)"] }',
            'import QtQuick 2.12; import QtQuick.Dialogs 1.2; FileDialog { title: "Select Artwork from Gallery / Drive"; selectExisting: true; selectMultiple: false; nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.gif *.bmp *.heic)", "All files (*)"] }'
        ];
        var dlg = null;
        for (var i = 0; i < dialogDefs.length; i++) {
            try {
                dlg = Qt.createQmlObject(dialogDefs[i], editRoot, "editNativeFileDlg_" + i);
                if (dlg) break;
            } catch (errDlg) { dlg = null; }
        }
        if (!dlg) {
            if (typeof api !== "undefined" && api.memory) api.memory.unset("EXTERNAL_APP_SWITCH");
            pickerSource = "__gallery__";
            loadPickerSource("__gallery__");
            return;
        }
        _activePickerDialog = dlg;
        dlg.accepted.connect(function() {
            var chosen = "";
            try {
                if (dlg.fileUrl && String(dlg.fileUrl) !== "") chosen = String(dlg.fileUrl);
                else if (dlg.fileUrls && dlg.fileUrls.length > 0) chosen = String(dlg.fileUrls[0]);
                else if (dlg.file && String(dlg.file) !== "") chosen = String(dlg.file);
                else if (dlg.files && dlg.files.length > 0) chosen = String(dlg.files[0]);
            } catch (eC) {}
            if (typeof api !== "undefined" && api.memory) api.memory.unset("EXTERNAL_APP_SWITCH");
            if (chosen !== "") {
                var norm = editRoot.normalizeMediaUrl(chosen);
                editRoot.savePickedPhotoToGallery(norm);
                editRoot.applyPickedImage(norm);
            } else {
                editRoot.forceActiveFocus();
                pickerFocus.forceActiveFocus();
            }
        });
        dlg.rejected.connect(function() {
            if (typeof api !== "undefined" && api.memory) api.memory.unset("EXTERNAL_APP_SWITCH");
            editRoot.forceActiveFocus();
            if (editRoot.pickerOpen) pickerFocus.forceActiveFocus();
            else sheetFocus.forceActiveFocus();
        });
        try {
            dlg.open();
        } catch (eOpen) {
            if (typeof api !== "undefined" && api.memory) api.memory.unset("EXTERNAL_APP_SWITCH");
            pickerSource = "__gallery__";
            loadPickerSource("__gallery__");
        }
    }

    Timer {
        id: localFolderAdvanceTimer
        interval: 450
        repeat: false
        onTriggered: editRoot.advanceLocalFolderScan()
    }

    function advanceLocalFolderScan() {
        if (pickerSource !== "__gallery__" || !pickerModelObj) return;
        syncFolderGalleryAdditions();
        _localScanIdx += 1;
        if (_localScanIdx < _localScanCandidates.length && deviceImagesModel.count < 80) {
            try {
                pickerModelObj.folder = "file://" + _localScanCandidates[_localScanIdx];
                localFolderAdvanceTimer.restart();
            } catch (eNext) {}
        }
    }

    function appendLocalFolderArt() {
        var candidates = [];
        if (typeof settings !== "undefined" && settings && settings.photosDirectory && String(settings.photosDirectory).trim() !== "") {
            candidates.push(String(settings.photosDirectory).trim());
        }
        var stdFolders = [
            "/storage/emulated/0/Pictures/Screenshots",
            "/storage/emulated/0/Pictures",
            "/storage/emulated/0/Download",
            "/storage/emulated/0/DCIM/Camera",
            "/storage/emulated/0/DCIM/Screenshots"
        ];
        for (var s = 0; s < stdFolders.length; s++) {
            if (candidates.indexOf(stdFolders[s]) < 0) candidates.push(stdFolders[s]);
        }
        _localScanCandidates = candidates;
        _localScanIdx = 0;
        if (!pickerModelObj) {
            var filterStr = '["*.png","*.jpg","*.jpeg","*.webp","*.gif","*.bmp","*.heic","*.heif"]';
            var defs = [
                'import QtQuick 2.12; import Qt.labs.folderlistmodel 2.12; FolderListModel { showDirs: false; showFiles: true; showDotAndDotDot: false; caseSensitive: false; nameFilters: ' + filterStr + ' }',
                'import QtQuick 2.12; import Qt.labs.folderlistmodel 2.1; FolderListModel { showDirs: false; showFiles: true; showDotAndDotDot: false; caseSensitive: false; nameFilters: ' + filterStr + ' }'
            ];
            for (var c = 0; c < defs.length; c++) {
                try {
                    pickerModelObj = Qt.createQmlObject(defs[c], editRoot, "editGalleryFolder_" + c);
                    if (pickerModelObj) break;
                } catch (errF) {}
            }
        }
        if (pickerModelObj && _localScanCandidates.length > 0) {
            try {
                pickerModelObj.folder = "file://" + _localScanCandidates[0];
                localFolderAdvanceTimer.restart();
            } catch (eSet) {}
        }
    }

    function syncFolderGalleryAdditions() {
        if (pickerSource !== "__gallery__" || !pickerModelObj || pickerModelObj.status === 2) return;
        for (var i = 0; i < pickerModelObj.count && deviceImagesModel.count < 80; i++) {
            try {
                var u = String(pickerModelObj.get(i, "fileURL") || pickerModelObj.get(i, "fileUrl") || "");
                var n = String(pickerModelObj.get(i, "fileName") || "Photo");
                if (u !== "") appendUniqueArtItem(n, u, u);
            } catch (eG) {}
        }
        pickerStatusText = tr("Gallery / Drive · ") + deviceImagesModel.count + tr(" photos");
    }

    Connections {
        target: editRoot.pickerModelObj
        ignoreUnknownSignals: true
        onCountChanged: {
            if (editRoot.pickerModelObj && editRoot.pickerModelObj.status !== 2) editRoot.syncFolderGalleryAdditions();
        }
        onStatusChanged: {
            if (editRoot.pickerModelObj && editRoot.pickerModelObj.status === 1) {
                editRoot.syncFolderGalleryAdditions();
            }
        }
    }

    function loadPickerSource(sourceId) {
        pickerSource = sourceId;
        pickerSearchSeq += 1;
        var seq = pickerSearchSeq;
        pickerSeenUrls = ({});
        deviceImagesModel.clear();
        pickerIndex = 0;

        if (sourceId === "__gallery__") {
            pickerLoading = false;
            var galList = loadGalleryCustomPhotos();
            for (var gi = 0; gi < galList.length; gi++) {
                if (galList[gi] && galList[gi].url) {
                    appendUniqueArtItem(String(galList[gi].title || "Gallery Photo"), galList[gi].url, galList[gi].url);
                }
            }
            if (typeof api !== "undefined" && api.allGames) {
                for (var ag = 0; ag < api.allGames.count && deviceImagesModel.count < 40; ag++) {
                    var g = api.allGames.get(ag);
                    if (!g) continue;
                    var art = (pickerTarget === "bg") ? getGameBg(g) : getGameCover(g);
                    if (art && art !== "") appendUniqueArtItem(getGameTitle(g), art, art);
                }
            }
            appendLocalFolderArt();
            pickerStatusText = tr("Gallery / Drive · ") + deviceImagesModel.count + tr(" photos");
            return;
        }

        var q = String(pickerSearchQuery || draftTitle || "").trim();
        if (q === "") {
            pickerLoading = false;
            pickerStatusText = tr("Tap Y · Search Name to enter a game title");
            return;
        }

        pickerLoading = true;
        if (sourceId === "__google__") {
            pickerStatusText = tr("Searching Google Images for \"") + q + "\"...";
            var gQuery = q + (pickerTarget === "bg" ? " game wallpaper 1080p background" : " official game cover box art");
            fetchWikimediaArtSource(q, pickerTarget, "Google Images", seq);
            fetchCheapSharkArtSource(q, pickerTarget, "Google Images", seq);
            fetchDdgArtSource(gQuery, "Google Images", seq);
            fetchBingArtSource(gQuery, seq);
        } else {
            pickerStatusText = tr("Searching SteamGridDB for \"") + q + "\"...";
            var sgdQ = "site:steamgriddb.com " + q + (pickerTarget === "bg" ? " hero" : " grid");
            fetchSteamGridApiV2Source(q, pickerTarget, seq);
            fetchSteamStoreArtSource(q, pickerTarget, seq);
            fetchCheapSharkArtSource(q, pickerTarget, "SteamGridDB", seq);
            fetchWikimediaArtSource(q, pickerTarget, "SteamGridDB", seq);
            fetchDdgArtSource(sgdQ, "SteamGridDB", seq);
        }
    }

    function openSearchNameKeyboard() {
        selectSfx.play();
        var curQuery = String(pickerSearchQuery || draftTitle || "").trim();
        openSwitchKeyboard(tr("Search Game Artwork By Name:"), curQuery, false, 120, function(val) {
            var v = String(val || "").trim();
            if (v !== "") {
                editRoot.pickerSearchQuery = v;
                var nextSrc = (editRoot.pickerSource === "__gallery__") ? "__steamgriddb__" : editRoot.pickerSource;
                editRoot.loadPickerSource(nextSrc);
            }
            editRoot.forceActiveFocus();
            pickerFocus.forceActiveFocus();
        }, function() {
            editRoot.forceActiveFocus();
            pickerFocus.forceActiveFocus();
        });
    }

    function cyclePickerSource(dir) {
        var step = (typeof dir === "number" && dir < 0) ? -1 : 1;
        var curIdx = 0;
        for (var i = 0; i < pickerSourceButtons.length; i++) {
            if (pickerSourceButtons[i].id === pickerSource) { curIdx = i; break; }
        }
        var nextIdx = (curIdx + step + pickerSourceButtons.length) % pickerSourceButtons.length;
        navSound.play();
        loadPickerSource(pickerSourceButtons[nextIdx].id);
    }

    function open(game, showFullMeta) {
        if (!game) return;
        targetGame = game;
        fromDetail = Boolean(showFullMeta);
        pickerOpen = false;
        draftTitle = getGameTitle(game);
        pickerSearchQuery = draftTitle;
        draftCover = getGameCover(game);
        draftBg = getGameBg(game);
        draftConsole = (typeof getGameConsole === "function")
            ? getGameConsole(game)
            : ((game.collections && game.collections.count > 0) ? String(game.collections.get(0).name || "") : "Nintendo Switch");
        if (draftConsole === "") draftConsole = "Nintendo Switch";
        draftYear = (typeof getGameYear === "function")
            ? getGameYear(game)
            : ((game.release && new Date(game.release).getFullYear() > 1950) ? String(new Date(game.release).getFullYear()) : "");
        focusZone = "cover";
        isOpen = true;
        editRoot.forceActiveFocus();
        Qt.callLater(function() { sheetFocus.forceActiveFocus(); });
    }

    function close() {
        pickerOpen = false;
        isOpen = false;
        backSfx.play();
        closed();
    }

    function activatePickerItem(idx) {
        if (idx < 0 || idx >= deviceImagesModel.count) return;
        var it = deviceImagesModel.get(idx);
        if (it && it.url) {
            if (pickerSource === "__gallery__") savePickedPhotoToGallery(it.url);
            applyPickedImage(it.url);
        }
    }

    function openDevicePicker(which) {
        pickerTarget = which;
        pickerSearchQuery = String(draftTitle || "").trim();
        pickerOpen = true;
        selectSfx.play();
        loadPickerSource("__steamgriddb__");
        Qt.callLater(function() { pickerFocus.forceActiveFocus(); });
    }

    function applyPickedImage(urlStr) {
        var clean = normalizeMediaUrl(urlStr);
        if (clean !== "") {
            if (pickerTarget === "cover") draftCover = clean;
            else draftBg = clean;
            turnOnSfx.play();
        }
        pickerOpen = false;
        Qt.callLater(function() { sheetFocus.forceActiveFocus(); });
    }

    function openTitleKeyboard() {
        selectSfx.play();
        openSwitchKeyboard(tr("Edit Game Name:"), draftTitle, false, 120, function(val) {
            var v = String(val || "").trim();
            if (v !== "") {
                editRoot.draftTitle = v;
                editRoot.pickerSearchQuery = v;
            }
            turnOnSfx.play();
            editRoot.forceActiveFocus();
            sheetFocus.forceActiveFocus();
        }, function() {
            editRoot.forceActiveFocus();
            sheetFocus.forceActiveFocus();
        });
    }

    function openConsoleKeyboard() {
        selectSfx.play();
        openSwitchKeyboard(tr("Console Type:"), draftConsole, false, 64, function(val) {
            var v = String(val || "").trim();
            if (v !== "") editRoot.draftConsole = v;
            turnOnSfx.play();
            editRoot.forceActiveFocus();
            sheetFocus.forceActiveFocus();
        }, function() {
            editRoot.forceActiveFocus();
            sheetFocus.forceActiveFocus();
        });
    }

    function openYearKeyboard() {
        selectSfx.play();
        openSwitchKeyboard(tr("Release Year:"), draftYear, false, 8, function(val) {
            editRoot.draftYear = String(val || "").trim();
            turnOnSfx.play();
            editRoot.forceActiveFocus();
            sheetFocus.forceActiveFocus();
        }, function() {
            editRoot.forceActiveFocus();
            sheetFocus.forceActiveFocus();
        });
    }

    function stepConsole(dir) {
        navSound.play();
        var curIdx = consoleChoices.indexOf(draftConsole);
        if (curIdx < 0) curIdx = 0;
        var nextIdx = (curIdx + dir + consoleChoices.length) % consoleChoices.length;
        draftConsole = consoleChoices[nextIdx];
    }

    function stepYear(dir) {
        navSound.play();
        var num = parseInt(draftYear, 10);
        if (isNaN(num) || num < 1970 || num > 2035) num = 2024;
        else num = Math.max(1972, Math.min(2032, num + dir));
        draftYear = String(num);
    }

    function saveChanges() {
        if (!targetGame) return;
        var orig = readOrigTitle(targetGame);
        var cleanTitle = String(draftTitle || "").trim();
        var cleanCover = String(draftCover || "").trim();
        var cleanBg = String(draftBg || "").trim();

        if (cleanTitle === "" || cleanTitle === orig) api.memory.unset("CUSTOM_TITLE::" + orig);
        else api.memory.set("CUSTOM_TITLE::" + orig, cleanTitle);

        if (cleanCover === "") api.memory.unset("CUSTOM_COVER::" + orig);
        else api.memory.set("CUSTOM_COVER::" + orig, cleanCover);

        if (cleanBg === "") api.memory.unset("CUSTOM_BG::" + orig);
        else api.memory.set("CUSTOM_BG::" + orig, cleanBg);

        if (fromDetail) {
            var cleanConsole = String(draftConsole || "").trim();
            var origConsole = (targetGame.collections && targetGame.collections.count > 0) ? String(targetGame.collections.get(0).name || "") : "";
            if (cleanConsole === "" || cleanConsole === origConsole) api.memory.unset("CUSTOM_CONSOLE::" + orig);
            else api.memory.set("CUSTOM_CONSOLE::" + orig, cleanConsole);

            var cleanYear = String(draftYear || "").trim();
            var origYear = (targetGame.release && new Date(targetGame.release).getFullYear() > 1950) ? String(new Date(targetGame.release).getFullYear()) : "";
            if (cleanYear === "" || cleanYear === origYear) api.memory.unset("CUSTOM_YEAR::" + orig);
            else api.memory.set("CUSTOM_YEAR::" + orig, cleanYear);
        }

        gameOverrideVersion++;
        turnOnSfx.play();
        isOpen = false;
        closed();
    }

    property bool isDarkSheet: (settings.appearanceMode === "Dark") || (settings.appearanceMode === "Auto" && settings.darkMode === "Yes")
    property color sheetBg: isDarkSheet ? "#22242A" : "#EBEBEB"
    property color sheetCard: isDarkSheet ? "#2C2F37" : "#FFFFFF"
    property color sheetText: isDarkSheet ? "#F3F4F6" : "#24272D"
    property color sheetMuted: isDarkSheet ? "#9CA3AF" : "#6B7280"
    property color sheetDivider: isDarkSheet ? "#3B3F4A" : "#CCCCCC"

    ShaderEffectSource {
        id: editBlurSrc
        sourceItem: gameDetailOpen ? gameDetailScreen : (softwareScreen.visible ? softwareScreen : homeScreen)
        live: editRoot.visible
        visible: false
    }

    FastBlur {
        anchors.fill: parent
        source: editBlurSrc
        radius: editRoot.isOpen ? 24 : 0
        visible: radius > 0.5
        Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    }

    Rectangle {
        id: dimBg
        anchors.fill: parent
        color: "#000000"
        opacity: editRoot.isOpen ? 0.54 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent; enabled: editRoot.isOpen; onClicked: editRoot.close() }
    }

    // Bottom Switch 2 Sheet matching UserSelectOverlay.qml
    Rectangle {
        id: sheet
        width: parent.width
        height: editRoot.pickerOpen
            ? Math.round(parent.height * 0.80)
            : (editRoot.fromDetail ? Math.round(parent.height * 0.68) : Math.round(parent.height * 0.56))
        x: 0
        y: editRoot.isOpen ? (parent.height - height) : parent.height
        color: editRoot.sheetBg
        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        MouseArea { anchors.fill: parent }
        Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: editRoot.sheetDivider }

        // Top Header + Hairline Divider matching UserSelectOverlay.qml
        Item {
            id: editHeaderBar
            anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: screenmargin; rightMargin: screenmargin }
            height: Math.round(screenheight * 0.095)

            Text {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: editRoot.pickerOpen
                    ? (editRoot.pickerTarget === "cover" ? tr("Select Main Photo") : tr("Select Game Background"))
                    : (editRoot.fromDetail ? tr("Edit Info") : tr("Edit Game"))
                color: editRoot.sheetText
                font.family: titleFont.name
                font.pixelSize: Math.round(screenheight * 0.040)
                font.bold: true
            }

            Text {
                visible: editRoot.pickerOpen
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: tr("B · Back")
                color: editRoot.sheetMuted
                font.family: titleFont.name
                font.pixelSize: Math.round(screenheight * 0.022)
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        backSfx.play();
                        editRoot.pickerOpen = false;
                        sheetFocus.forceActiveFocus();
                    }
                }
            }

            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: editRoot.sheetDivider }
        }

        // Main Centered Editor Content
        FocusScope {
            id: sheetFocus
            visible: !editRoot.pickerOpen
            focus: editRoot.isOpen && !editRoot.pickerOpen
            anchors {
                top: editHeaderBar.bottom
                bottom: editFooter.top
                left: parent.left
                right: parent.right
                leftMargin: screenmargin
                rightMargin: screenmargin
            }

            Keys.onLeftPressed: {
                if (editRoot.focusZone === "bg") { navSound.play(); editRoot.focusZone = "cover"; }
                else if (editRoot.focusZone === "close") { navSound.play(); editRoot.focusZone = "save"; }
                else if (editRoot.focusZone === "console") { editRoot.stepConsole(-1); }
                else if (editRoot.focusZone === "year") { editRoot.stepYear(-1); }
            }
            Keys.onRightPressed: {
                if (editRoot.focusZone === "cover") { navSound.play(); editRoot.focusZone = "bg"; }
                else if (editRoot.focusZone === "save") { navSound.play(); editRoot.focusZone = "close"; }
                else if (editRoot.focusZone === "console") { editRoot.stepConsole(1); }
                else if (editRoot.focusZone === "year") { editRoot.stepYear(1); }
            }
            Keys.onUpPressed: {
                navSound.play();
                if (editRoot.focusZone === "title") editRoot.focusZone = "cover";
                else if (editRoot.focusZone === "console") editRoot.focusZone = "title";
                else if (editRoot.focusZone === "year") editRoot.focusZone = "console";
                else if (editRoot.focusZone === "save" || editRoot.focusZone === "close") {
                    editRoot.focusZone = editRoot.fromDetail ? "year" : "title";
                }
            }
            Keys.onDownPressed: {
                navSound.play();
                if (editRoot.focusZone === "cover" || editRoot.focusZone === "bg") editRoot.focusZone = "title";
                else if (editRoot.focusZone === "title") editRoot.focusZone = editRoot.fromDetail ? "console" : "save";
                else if (editRoot.focusZone === "console") editRoot.focusZone = "year";
                else if (editRoot.focusZone === "year") editRoot.focusZone = "save";
            }
            Keys.onBackPressed: {
                event.accepted = true;
                editRoot.close();
            }
            Keys.onPressed: {
                if (api.keys.isAccept(event) && !event.isAutoRepeat) {
                    event.accepted = true;
                    if (editRoot.focusZone === "cover") editRoot.openDevicePicker("cover");
                    else if (editRoot.focusZone === "bg") editRoot.openDevicePicker("bg");
                    else if (editRoot.focusZone === "title") editRoot.openTitleKeyboard();
                    else if (editRoot.focusZone === "console") editRoot.openConsoleKeyboard();
                    else if (editRoot.focusZone === "year") editRoot.openYearKeyboard();
                    else if (editRoot.focusZone === "save") editRoot.saveChanges();
                    else editRoot.close();
                } else if ((event.key === Qt.Key_X || api.keys.isDetails(event)) && !event.isAutoRepeat) {
                    event.accepted = true;
                    editRoot.saveChanges();
                } else if ((api.keys.isCancel(event) || event.key === Qt.Key_B || event.key === Qt.Key_Backspace || event.key === Qt.Key_Escape || event.key === Qt.Key_Plus || event.key === Qt.Key_Equal || event.key === Qt.Key_M || event.key === Qt.Key_Menu) && !event.isAutoRepeat) {
                    event.accepted = true;
                    editRoot.close();
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: Math.round(screenheight * 0.022)
                width: Math.min(parent.width, vpx(640))

                // Centered Main Photo (Artwork) + Game Background Side-by-Side
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: vpx(24)

                    // Cover Artwork Card
                    Rectangle {
                        property bool isCur: editRoot.focusZone === "cover"
                        property int artH: Math.max(vpx(108), Math.round(screenheight * 0.175))
                        width: artH
                        height: artH
                        radius: vpx(10)
                        color: editRoot.sheetCard
                        clip: true
                        border.width: isCur ? vpx(4) : 1
                        border.color: isCur ? theme.accent : editRoot.sheetDivider
                        scale: isCur ? 1.03 : 1.0
                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutQuad } }

                        Image {
                            anchors.fill: parent
                            source: editRoot.draftCover
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            asynchronous: true
                        }
                        Rectangle {
                            anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                            height: vpx(26)
                            color: "#BB000000"
                            Text {
                                anchors.centerIn: parent
                                text: tr("Main Photo")
                                color: "#FFFFFF"
                                font.family: titleFont.name
                                font.pixelSize: Math.round(screenheight * 0.018)
                                font.bold: true
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: editRoot.focusZone = "cover"
                            onClicked: { editRoot.focusZone = "cover"; editRoot.openDevicePicker("cover"); }
                        }
                    }

                    // Game Background Card
                    Rectangle {
                        property bool isCur: editRoot.focusZone === "bg"
                        property int artH: Math.max(vpx(108), Math.round(screenheight * 0.175))
                        width: Math.round(artH * 1.68)
                        height: artH
                        radius: vpx(10)
                        color: editRoot.sheetCard
                        clip: true
                        border.width: isCur ? vpx(4) : 1
                        border.color: isCur ? theme.accent : editRoot.sheetDivider
                        scale: isCur ? 1.03 : 1.0
                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutQuad } }

                        Image {
                            anchors.fill: parent
                            source: editRoot.draftBg
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            asynchronous: true
                        }
                        Rectangle {
                            anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                            height: vpx(26)
                            color: "#BB000000"
                            Text {
                                anchors.centerIn: parent
                                text: tr("Background")
                                color: "#FFFFFF"
                                font.family: titleFont.name
                                font.pixelSize: Math.round(screenheight * 0.018)
                                font.bold: true
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: editRoot.focusZone = "bg"
                            onClicked: { editRoot.focusZone = "bg"; editRoot.openDevicePicker("bg"); }
                        }
                    }
                }

                // Centered Game Name Field (ONLY metadata shown in quick mode)
                Rectangle {
                    property bool isCur: editRoot.focusZone === "title"
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, vpx(440))
                    height: Math.max(vpx(42), Math.round(screenheight * 0.064))
                    radius: vpx(8)
                    color: editRoot.sheetCard
                    border.width: isCur ? vpx(3) : 1
                    border.color: isCur ? theme.accent : editRoot.sheetDivider

                    Text {
                        anchors { fill: parent; leftMargin: vpx(16); rightMargin: vpx(16) }
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: editRoot.draftTitle !== "" ? editRoot.draftTitle : tr("Game Name")
                        color: editRoot.sheetText
                        font.family: titleFont.name
                        font.pixelSize: Math.round(screenheight * 0.028)
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: editRoot.focusZone = "title"
                        onClicked: { editRoot.focusZone = "title"; editRoot.openTitleKeyboard(); }
                    }
                }

                // Nintendo-style Simple Metadata Options — ONLY visible when opened via Game Page -> Edit Info
                Column {
                    visible: editRoot.fromDetail
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, vpx(440))
                    spacing: vpx(10)

                    // Console Type Selector
                    Rectangle {
                        property bool isCur: editRoot.focusZone === "console"
                        width: parent.width
                        height: Math.max(vpx(38), Math.round(screenheight * 0.056))
                        radius: vpx(8)
                        color: editRoot.sheetCard
                        border.width: isCur ? vpx(3) : 1
                        border.color: isCur ? theme.accent : editRoot.sheetDivider

                        Row {
                            anchors { fill: parent; leftMargin: vpx(16); rightMargin: vpx(12) }
                            Text {
                                width: parent.width * 0.36
                                anchors.verticalCenter: parent.verticalCenter
                                text: tr("Console")
                                color: editRoot.sheetMuted
                                font.family: titleFont.name
                                font.pixelSize: Math.round(screenheight * 0.022)
                            }
                            Row {
                                width: parent.width * 0.64
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: vpx(8)

                                Rectangle {
                                    width: vpx(30); height: vpx(28); radius: vpx(6)
                                    color: editRoot.sheetBg
                                    anchors.verticalCenter: parent.verticalCenter
                                    Text { anchors.centerIn: parent; text: "<"; color: editRoot.sheetText; font.family: titleFont.name; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: { editRoot.focusZone = "console"; editRoot.stepConsole(-1); } }
                                }
                                Text {
                                    width: parent.width - vpx(76)
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: editRoot.draftConsole
                                    color: editRoot.sheetText
                                    font.family: titleFont.name
                                    font.pixelSize: Math.round(screenheight * 0.022)
                                    font.bold: true
                                    elide: Text.ElideRight
                                    MouseArea { anchors.fill: parent; onClicked: { editRoot.focusZone = "console"; editRoot.openConsoleKeyboard(); } }
                                }
                                Rectangle {
                                    width: vpx(30); height: vpx(28); radius: vpx(6)
                                    color: editRoot.sheetBg
                                    anchors.verticalCenter: parent.verticalCenter
                                    Text { anchors.centerIn: parent; text: ">"; color: editRoot.sheetText; font.family: titleFont.name; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: { editRoot.focusZone = "console"; editRoot.stepConsole(1); } }
                                }
                            }
                        }
                    }

                    // Release Year Stepper
                    Rectangle {
                        property bool isCur: editRoot.focusZone === "year"
                        width: parent.width
                        height: Math.max(vpx(38), Math.round(screenheight * 0.056))
                        radius: vpx(8)
                        color: editRoot.sheetCard
                        border.width: isCur ? vpx(3) : 1
                        border.color: isCur ? theme.accent : editRoot.sheetDivider

                        Row {
                            anchors { fill: parent; leftMargin: vpx(16); rightMargin: vpx(12) }
                            Text {
                                width: parent.width * 0.36
                                anchors.verticalCenter: parent.verticalCenter
                                text: tr("Year")
                                color: editRoot.sheetMuted
                                font.family: titleFont.name
                                font.pixelSize: Math.round(screenheight * 0.022)
                            }
                            Row {
                                width: parent.width * 0.64
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: vpx(8)

                                Rectangle {
                                    width: vpx(30); height: vpx(28); radius: vpx(6)
                                    color: editRoot.sheetBg
                                    anchors.verticalCenter: parent.verticalCenter
                                    Text { anchors.centerIn: parent; text: "-"; color: editRoot.sheetText; font.family: titleFont.name; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: { editRoot.focusZone = "year"; editRoot.stepYear(-1); } }
                                }
                                Text {
                                    width: parent.width - vpx(76)
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: editRoot.draftYear !== "" ? editRoot.draftYear : tr("Unset")
                                    color: editRoot.draftYear !== "" ? editRoot.sheetText : editRoot.sheetMuted
                                    font.family: titleFont.name
                                    font.pixelSize: Math.round(screenheight * 0.022)
                                    font.bold: true
                                    MouseArea { anchors.fill: parent; onClicked: { editRoot.focusZone = "year"; editRoot.openYearKeyboard(); } }
                                }
                                Rectangle {
                                    width: vpx(30); height: vpx(28); radius: vpx(6)
                                    color: editRoot.sheetBg
                                    anchors.verticalCenter: parent.verticalCenter
                                    Text { anchors.centerIn: parent; text: "+"; color: editRoot.sheetText; font.family: titleFont.name; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: { editRoot.focusZone = "year"; editRoot.stepYear(1); } }
                                }
                            }
                        }
                    }
                }

                // Centered Save Button Row
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: vpx(14)

                    Rectangle {
                        property bool isCur: editRoot.focusZone === "save"
                        width: vpx(160)
                        height: Math.max(vpx(38), Math.round(screenheight * 0.056))
                        radius: height / 2
                        color: theme.accent
                        border.width: isCur ? vpx(3) : 0
                        border.color: "#FFFFFF"
                        scale: isCur ? 1.04 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120 } }

                        Text {
                            anchors.centerIn: parent
                            text: tr("Save")
                            color: "#FFFFFF"
                            font.family: titleFont.name
                            font.pixelSize: Math.round(screenheight * 0.024)
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: editRoot.focusZone = "save"
                            onClicked: editRoot.saveChanges()
                        }
                    }
                }
            }
        }

        // Streamlined 3-Option Same-Line Visual Artwork Picker: SteamGridDB | Google Images | Gallery / Drive
        FocusScope {
            id: pickerFocus
            visible: editRoot.pickerOpen
            focus: editRoot.isOpen && editRoot.pickerOpen
            anchors {
                top: editHeaderBar.bottom
                bottom: editFooter.top
                left: parent.left
                right: parent.right
                leftMargin: screenmargin
                rightMargin: screenmargin
                topMargin: vpx(10)
                bottomMargin: vpx(8)
            }

            Keys.onLeftPressed: {
                if (deviceImagesModel.count > 0) {
                    navSound.play();
                    editRoot.pickerIndex = (editRoot.pickerIndex > 0) ? (editRoot.pickerIndex - 1) : (deviceImagesModel.count - 1);
                    pickerGrid.positionViewAtIndex(editRoot.pickerIndex, GridView.Contain);
                }
            }
            Keys.onRightPressed: {
                if (deviceImagesModel.count > 0) {
                    navSound.play();
                    editRoot.pickerIndex = (editRoot.pickerIndex + 1) % deviceImagesModel.count;
                    pickerGrid.positionViewAtIndex(editRoot.pickerIndex, GridView.Contain);
                }
            }
            Keys.onUpPressed: {
                if (deviceImagesModel.count > 0) {
                    navSound.play();
                    editRoot.pickerIndex = Math.max(0, editRoot.pickerIndex - 5);
                    pickerGrid.positionViewAtIndex(editRoot.pickerIndex, GridView.Contain);
                }
            }
            Keys.onDownPressed: {
                if (deviceImagesModel.count > 0) {
                    navSound.play();
                    editRoot.pickerIndex = Math.min(deviceImagesModel.count - 1, editRoot.pickerIndex + 5);
                    pickerGrid.positionViewAtIndex(editRoot.pickerIndex, GridView.Contain);
                }
            }
            Keys.onPressed: {
                if (api.keys.isAccept(event) && !event.isAutoRepeat) {
                    event.accepted = true;
                    if (deviceImagesModel.count > 0) editRoot.activatePickerItem(editRoot.pickerIndex);
                    else editRoot.openNativeImageChooser();
                } else if (api.keys.isPrevPage(event) && !event.isAutoRepeat) {
                    event.accepted = true;
                    editRoot.cyclePickerSource(-1);
                } else if (api.keys.isNextPage(event) && !event.isAutoRepeat) {
                    event.accepted = true;
                    editRoot.cyclePickerSource(1);
                } else if ((event.key === Qt.Key_X || api.keys.isDetails(event)) && !event.isAutoRepeat) {
                    event.accepted = true;
                    editRoot.openNativeImageChooser();
                } else if ((event.key === Qt.Key_Y || api.keys.isFilters(event)) && !event.isAutoRepeat) {
                    event.accepted = true;
                    editRoot.openSearchNameKeyboard();
                } else if ((api.keys.isCancel(event) || event.key === Qt.Key_B || event.key === Qt.Key_Escape || event.key === Qt.Key_Backspace) && !event.isAutoRepeat) {
                    event.accepted = true;
                    backSfx.play();
                    editRoot.pickerOpen = false;
                    sheetFocus.forceActiveFocus();
                }
            }

            Column {
                anchors.fill: parent
                spacing: vpx(8)

                // Clean Single-Line Header: 3 Options (SteamGridDB | Google Images | Gallery / Drive) + Search Name
                Item {
                    width: parent.width
                    height: vpx(36)

                    Row {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        spacing: vpx(10)

                        Repeater {
                            model: editRoot.pickerSourceButtons
                            delegate: Rectangle {
                                property bool active: editRoot.pickerSource === modelData.id
                                width: srcLbl.implicitWidth + vpx(24)
                                height: vpx(34)
                                radius: vpx(8)
                                color: active ? theme.accent : editRoot.sheetCard
                                border.width: 1
                                border.color: active ? theme.accent : editRoot.sheetDivider

                                Text {
                                    id: srcLbl
                                    anchors.centerIn: parent
                                    text: tr(modelData.label)
                                    color: active ? "#FFFFFF" : editRoot.sheetText
                                    font.family: titleFont.name
                                    font.pixelSize: Math.round(screenheight * 0.0185)
                                    font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        navSound.play();
                                        if (modelData.id === "__gallery__") {
                                            editRoot.loadPickerSource("__gallery__");
                                            editRoot.openNativeImageChooser();
                                        } else {
                                            editRoot.loadPickerSource(modelData.id);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: searchNameLbl.implicitWidth + vpx(22)
                        height: vpx(34)
                        radius: vpx(8)
                        color: editRoot.sheetCard
                        border.width: 1
                        border.color: theme.accent
                        Text {
                            id: searchNameLbl
                            anchors.centerIn: parent
                            text: tr("Y · Search Name")
                            color: theme.accent
                            font.family: titleFont.name
                            font.pixelSize: Math.round(screenheight * 0.0175)
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: editRoot.openSearchNameKeyboard()
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: editRoot.pickerStatusText !== "" ? editRoot.pickerStatusText : (editRoot.pickerSearchQuery + " · " + deviceImagesModel.count + " artworks")
                    color: editRoot.sheetMuted
                    font.family: titleFont.name
                    font.pixelSize: Math.round(screenheight * 0.016)
                    elide: Text.ElideMiddle
                }

                Item {
                    width: parent.width
                    height: parent.height - vpx(70)

                    GridView {
                        id: pickerGrid
                        anchors.fill: parent
                        clip: true
                        visible: deviceImagesModel.count > 0
                        cellWidth: Math.floor(width / 5)
                        cellHeight: Math.round(cellWidth * (editRoot.pickerTarget === "cover" ? 1.15 : 0.68))
                        model: deviceImagesModel
                        delegate: Item {
                            width: pickerGrid.cellWidth
                            height: pickerGrid.cellHeight
                            property bool isCur: index === editRoot.pickerIndex

                            Rectangle {
                                anchors { fill: parent; margins: vpx(5) }
                                radius: vpx(8)
                                color: editRoot.sheetCard
                                clip: true
                                border.width: isCur ? vpx(3) : 1
                                border.color: isCur ? theme.accent : editRoot.sheetDivider

                                Image {
                                    anchors.fill: parent
                                    source: (thumbUrl && thumbUrl !== "") ? thumbUrl : url
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                }
                                Rectangle {
                                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                                    height: vpx(22)
                                    color: "#99000000"
                                    Text {
                                        anchors { fill: parent; leftMargin: vpx(6); rightMargin: vpx(6) }
                                        verticalAlignment: Text.AlignVCenter
                                        text: name
                                        color: "#FFFFFF"
                                        font.family: titleFont.name
                                        font.pixelSize: vpx(11)
                                        elide: Text.ElideRight
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onEntered: editRoot.pickerIndex = index
                                    onClicked: { editRoot.pickerIndex = index; editRoot.activatePickerItem(index); }
                                }
                            }
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width * 0.84
                        spacing: vpx(14)
                        visible: deviceImagesModel.count === 0
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: editRoot.pickerLoading
                                ? (tr("Searching ") + (editRoot.pickerSource === "__google__" ? "Google Images" : "SteamGridDB") + tr(" for \"") + editRoot.pickerSearchQuery + "\"...")
                                : (editRoot.pickerSource === "__gallery__"
                                    ? tr("Tap below to select a photo or wallpaper directly from your Android Gallery or Google Drive.")
                                    : tr("No artwork loaded yet. Try Google Images, Search a different game name, or open Gallery / Drive."))
                            color: editRoot.sheetMuted
                            font.family: titleFont.name
                            font.pixelSize: Math.round(screenheight * 0.020)
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: vpx(12)
                            visible: !editRoot.pickerLoading

                            Rectangle {
                                width: empGalLbl.implicitWidth + vpx(28); height: vpx(38); radius: height / 2
                                color: theme.accent
                                Text { id: empGalLbl; anchors.centerIn: parent; text: tr("Open Gallery / Drive"); color: "#FFFFFF"; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.019); font.bold: true }
                                MouseArea { anchors.fill: parent; onClicked: editRoot.openNativeImageChooser() }
                            }
                            Rectangle {
                                visible: editRoot.pickerSource !== "__google__"
                                width: empGooLbl.implicitWidth + vpx(26); height: vpx(38); radius: height / 2
                                color: editRoot.sheetCard; border.width: 1; border.color: theme.accent
                                Text { id: empGooLbl; anchors.centerIn: parent; text: tr("Try Google Images"); color: theme.accent; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.019); font.bold: true }
                                MouseArea { anchors.fill: parent; onClicked: editRoot.loadPickerSource("__google__") }
                            }
                        }
                    }
                }
            }
        }

        // Bottom Footer Row matching UserSelectOverlay.qml
        Item {
            id: editFooter
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: screenmargin; rightMargin: screenmargin }
            height: Math.round(screenheight * 0.088)
            Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: editRoot.sheetDivider }
            Image { anchors { left: parent.left; verticalCenter: parent.verticalCenter } width: vpx(36); height: vpx(26); source: "../assets/images/navigation/ns2_controller_glyph.svg"; fillMode: Image.PreserveAspectFit; smooth: true }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: vpx(24)
                Row {
                    spacing: vpx(8); anchors.verticalCenter: parent.verticalCenter
                    SwitchButtonIcon { anchors.verticalCenter: parent.verticalCenter; button: "B"; iconSize: vpx(26); iconColor: editRoot.sheetText }
                    Text { text: editRoot.pickerOpen ? tr("Back") : tr("Close"); color: editRoot.sheetText; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.023); anchors.verticalCenter: parent.verticalCenter }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (editRoot.pickerOpen) {
                                backSfx.play();
                                editRoot.pickerOpen = false;
                                sheetFocus.forceActiveFocus();
                            } else {
                                editRoot.close();
                            }
                        }
                    }
                }
                Row {
                    spacing: vpx(8); anchors.verticalCenter: parent.verticalCenter
                    SwitchButtonIcon { anchors.verticalCenter: parent.verticalCenter; button: "A"; iconSize: vpx(26); iconColor: editRoot.sheetText }
                    Text { text: editRoot.pickerOpen ? tr("Select") : tr("OK"); color: editRoot.sheetText; font.family: titleFont.name; font.pixelSize: Math.round(screenheight * 0.023); anchors.verticalCenter: parent.verticalCenter }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (editRoot.pickerOpen) {
                                editRoot.activatePickerItem(editRoot.pickerIndex);
                            } else {
                                editRoot.saveChanges();
                            }
                        }
                    }
                }
            }
        }
    }
}
