import QtQuick
import Quickshell.Io
import Quickshell.Services.Mpris
import "../model/Sanitize.js" as Sanitize
import "../model/Lyrics.js" as Lyrics

// Signal-driven MPRIS media service: attaches Connections to every player on
// the bus so play/pause, track skips, cover art changes, and progress updates
// react immediately without waiting for players to appear or disappear.
Item {
  id: root

  property bool active: false
  property int intervalMs: 2000
  property string preferredPlayer: ""

  readonly property var players: Mpris.players ? Mpris.players.values : []
  property int revision: 0

  function hasTrack(p) {
    if (!p) return false
    return Sanitize.cleanLine(p.trackTitle, 120) !== "" || Sanitize.cleanLine(p.trackArtist, 120) !== ""
  }

  function matchesPreferred(p) {
    var wanted = String(root.preferredPlayer || "").trim().toLowerCase()
    if (wanted === "" || !p) return false
    var identity = String(p.identity || "").toLowerCase()
    var dbusName = String(p.dbusName || "").toLowerCase()
    var entry = String(p.desktopEntry || "").toLowerCase()
    return identity.indexOf(wanted) !== -1 || dbusName.indexOf(wanted) !== -1
      || entry.indexOf(wanted) !== -1
  }

  function artUrlOf(raw) {
    var text = String(raw || "")
    if (text.length > 2048) return ""
    if (/[\u0000-\u001F\u007F]/.test(text)) return ""
    text = text.trim()
    if (text === "") return ""
    if (!/^(https|http|file):\/\//i.test(text)) return ""
    return text
  }

  readonly property var activePlayer: {
    root.revision
    var list = root.players
    var n = list && typeof list.length === "number" ? Math.min(list.length, 64) : 0
    var preferredPlaying = null
    var preferredAny = null
    var playingP = null
    var loadedP = null

    for (var i = 0; i < n; i++) {
      var p = list[i]
      if (!p) continue
      var track = root.hasTrack(p)
      var isPlay = p.isPlaying === true
      var named = root.matchesPreferred(p)
      if (named && isPlay && !preferredPlaying) preferredPlaying = p
      if (named && track && !preferredAny) preferredAny = p
      if (isPlay && track && !playingP) playingP = p
      if (track && !loadedP) loadedP = p
    }
    return preferredPlaying || preferredAny || playingP || loadedP || null
  }

  readonly property string title: {
    root.revision
    return activePlayer ? Sanitize.cleanLine(activePlayer.trackTitle, 120) : ""
  }

  readonly property string artist: {
    root.revision
    return activePlayer ? Sanitize.cleanLine(activePlayer.trackArtist, 120) : ""
  }

  readonly property string album: {
    root.revision
    return activePlayer ? Sanitize.cleanLine(activePlayer.trackAlbum, 120) : ""
  }

  readonly property string player: {
    root.revision
    return activePlayer ? Sanitize.cleanLine(activePlayer.identity, 64) : ""
  }

  readonly property bool playing: {
    root.revision
    return activePlayer ? activePlayer.isPlaying === true : false
  }

  readonly property string status: playing ? "Playing" : "Stopped"
  readonly property bool hasMedia: title !== "" || artist !== ""

  readonly property string artUrl: {
    root.revision
    return activePlayer ? root.artUrlOf(activePlayer.trackArtUrl) : ""
  }

  readonly property bool canGoNext: {
    root.revision
    return activePlayer ? (activePlayer.canControl === true && activePlayer.canGoNext === true) : false
  }

  readonly property bool canGoPrevious: {
    root.revision
    return activePlayer ? (activePlayer.canControl === true && activePlayer.canGoPrevious === true) : false
  }

  readonly property bool canTogglePlaying: {
    root.revision
    return activePlayer ? (activePlayer.canControl === true && activePlayer.canTogglePlaying !== false) : false
  }

  readonly property real position: {
    root.revision
    var v = activePlayer ? Number(activePlayer.position) : 0
    return isFinite(v) && v > 0 ? v : 0
  }

  readonly property real length: {
    root.revision
    var v = activePlayer ? Number(activePlayer.length) : 0
    return isFinite(v) && v > 0 ? v : 0
  }

  readonly property real progress: length > 0 ? Math.max(0, Math.min(1, position / length)) : -1

  // ---- Lyrics (LRClrc, fetched per track, cached per track key) ------------
  // States: "" (nothing requested yet), "loading", "ready", "none".
  //
  // Privacy gate: lyricsAllowed is true only while the media widget
  // itself is enabled AND the independent lyricsLookups opt-in is on.
  // Track changes, the debounce timer and late completions all check it,
  // and untoggling either clears everything already fetched — so a
  // disabled widget or a declined opt-in can never cause an outbound
  // metadata request, and nothing fetched earlier is retained.
  property bool lyricsAllowed: false
  property string lyricsState: ""
  property string lyricsKey: ""
  property string lyricsFetchedKey: ""
  property bool lyricsInstrumental: false
  property string lyricsSyncedRaw: ""
  property string lyricsPlainRaw: ""

  readonly property var lyricsLines: Lyrics.parseLrc(root.lyricsSyncedRaw)
  readonly property var lyricsPlainLines: Lyrics.plainLines(root.lyricsPlainRaw)
  readonly property bool lyricsSynced: lyricsLines.length > 0
  readonly property int lyricsIndex: Lyrics.lineIndexAt(root.lyricsLines, root.position)

  readonly property string trackKey: (root.title + "" + root.artist).substring(0, 245)

  onTrackKeyChanged: {
    if (!root.lyricsAllowed) {
      root.clearLyrics()
      return
    }
    root.lyricsKey = root.trackKey
    root.lyricsState = ""
    root.lyricsFetchedKey = ""
    root.lyricsInstrumental = false
    root.lyricsSyncedRaw = ""
    root.lyricsPlainRaw = ""
    if (!root.hasMedia || root.trackKey.trim() === "") {
      lyricsDebounce.stop()
      return
    }
    lyricsDebounce.restart()
  }

  function clearLyrics() {
    if (lyricsFetch.running) lyricsFetch.running = false
    lyricsDebounce.stop()
    root.lyricsState = ""
    root.lyricsKey = ""
    root.lyricsFetchedKey = ""
    root.lyricsInstrumental = false
    root.lyricsSyncedRaw = ""
    root.lyricsPlainRaw = ""
  }

  onLyricsAllowedChanged: {
    // Re-enabling arms a fresh fetch for the current track; disabling
    // wipes everything, including any in-flight request.
    if (!root.lyricsAllowed) {
      root.clearLyrics()
      return
    }
    if (root.hasMedia && root.trackKey.trim() !== "" && root.lyricsFetchedKey !== root.trackKey) {
      root.lyricsKey = root.trackKey
      lyricsDebounce.restart()
    }
  }

  Timer {
    id: lyricsDebounce
    interval: 800
    onTriggered: {
      if (!root.lyricsAllowed) return
      if (!root.hasMedia || root.lyricsKey === "") return
      if (root.lyricsFetchedKey === root.lyricsKey || lyricsFetch.running) return
      root.lyricsState = "loading"
      lyricsFetch.command = [
        "python3", root.lyricsScript,
        root.artist, root.title, root.album, String(Math.round(root.length))
      ]
      lyricsFetch.running = true
    }
  }

  readonly property string lyricsScript: Qt.resolvedUrl("../scripts/prism-lyrics").toString().replace(/^file:\/\//, "")

  Process {
    id: lyricsFetch
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var key = root.lyricsKey
        // Drop completions that arrive after a disable (or a track hop):
        // applying them would retain data for a track the fetcher was told
        // to forget.
        if (!root.lyricsAllowed || key === "" || key !== root.lyricsKey) return
        var parsed = null
        try {
          parsed = JSON.parse(String(text || ""))
        } catch (e) {
          parsed = null
        }
        if (!parsed || typeof parsed !== "object") {
          root.lyricsFetchedKey = key
          root.lyricsState = "none"
          return
        }
        root.lyricsInstrumental = parsed.instrumental === true
        root.lyricsSyncedRaw = String(parsed.synced || "").substring(0, 20000)
        root.lyricsPlainRaw = String(parsed.plain || "").substring(0, 20000)
        root.lyricsFetchedKey = key
        root.lyricsState = (root.lyricsInstrumental || root.lyricsSyncedRaw !== "" || root.lyricsPlainRaw !== "")
          ? "ready" : "none"
      }
    }
    onExited: function (code) {
      if (code !== 0 && root.lyricsAllowed && root.lyricsFetchedKey !== root.lyricsKey) {
        root.lyricsFetchedKey = root.lyricsKey
        root.lyricsState = "none"
      }
    }
  }

  function control(action) {
    var p = root.activePlayer
    if (!p) return
    if (action === "play-pause" && root.canTogglePlaying) p.togglePlaying()
    else if (action === "next" && root.canGoNext) p.next()
    else if (action === "previous" && root.canGoPrevious) p.previous()
    root.revision++
  }

  Instantiator {
    model: root.players

    delegate: QtObject {
      required property var modelData

      property Connections watcher: Connections {
        target: modelData
        ignoreUnknownSignals: true
        function onTrackTitleChanged() { root.revision++ }
        function onTrackArtistChanged() { root.revision++ }
        function onTrackAlbumChanged() { root.revision++ }
        function onTrackArtUrlChanged() { root.revision++ }
        function onIsPlayingChanged() { root.revision++ }
        function onPlaybackStateChanged() { root.revision++ }
        function onCanControlChanged() { root.revision++ }
        function onCanGoNextChanged() { root.revision++ }
        function onCanGoPreviousChanged() { root.revision++ }
        function onCanTogglePlayingChanged() { root.revision++ }
        function onLengthChanged() { root.revision++ }
      }

      Component.onCompleted: root.revision++
      Component.onDestruction: root.revision++
    }
  }

  // Update progress bar once per second while actively playing.
  Timer {
    interval: 1000
    running: root.active && root.playing && root.length > 0
    repeat: true
    onTriggered: root.revision++
  }
}
