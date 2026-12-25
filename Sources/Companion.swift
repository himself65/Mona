import AppKit
import AVFAudio
import Observation
import UniformTypeIdentifiers

@MainActor @Observable
final class Companion {
    private let defaults: UserDefaults
    private let folder: URL
    var title: String { didSet { defaults.set(title,forKey:"title") } }
    var displayName: String {
        let name = title.trimmingCharacters(in:.whitespacesAndNewlines)
        return name.isEmpty ? "Teemo" : String(name.prefix(16))
    }
    var size: Double { didSet { defaults.set(size,forKey:"size") } }
    var accessory: Accessory { didSet { defaults.set(accessory.rawValue,forKey:"accessory"); LiveCat.shared.accessory = accessory } }
    var enabled: Bool { didSet { defaults.set(enabled,forKey:"enabled"); onVisibility?() } }
    var voice: Bool { didSet { defaults.set(voice,forKey:"voice"); if !voice { audio?.stop() } } }
    var nap: Double { didSet { defaults.set(nap,forKey:"nap") } }
    var cursorReactions: Bool { didSet { defaults.set(cursorReactions,forKey:"cursorReactions") } }
    var controlReactions: Bool { didSet { defaults.set(controlReactions,forKey:"controlReactions") } }
    @ObservationIgnored let cursors: CursorSense
    var autoRest: Bool { didSet { defaults.set(autoRest,forKey:"autoRest") } }
    var bedOnLeft: Bool { didSet { defaults.set(bedOnLeft,forKey:"bedOnLeft") } }
    var energy = 100
    var den = Motion.Den.away
    var resting: Bool { den != .away && den != .emerging }
    @ObservationIgnored var onRest: ((Bool)->Void)?
    func toggleBed() {
        if !enabled { enabled = true }
        onRest?(!resting)
    }
    let relay: RelayModel
    var showRelay = false
    var page = 0
    // Keep the session when SwiftUI reconstructs the playfield after a tab
    // change. Never serialize pointer history or feed it into the desktop.
    @ObservationIgnored var playMotion = Motion()
    // A request belongs to this Play session. Only the stage knows the
    // current size, free space and location of the yarn.
    @ObservationIgnored var treatRequested = false
    func offerTreat() { treatRequested = true }
    var onStage = Pose.idle
    var playStatus: (snapshot: Motion.Snapshot, yaw: Double, time: Double)?
    var errorMessage: String?
    var recorded = false
    @ObservationIgnored var onVisibility: (() -> Void)?
    @ObservationIgnored var onCue: ((Pose,Double) -> Void)?
    @ObservationIgnored private var audio: AVAudioPlayer?
    @ObservationIgnored private var lastPlay = -100.0
    @ObservationIgnored private var stopSound: DispatchWorkItem?
    var preview = Pose.idle
    var started = ProcessInfo.processInfo.systemUptime
    var duration = 0.0

    init(defaults: UserDefaults = .standard, folder: URL? = nil) {
        self.defaults = defaults
        cursors = CursorSense(defaults:defaults)
        let dir = folder ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("Teemo", isDirectory:true)
        self.folder = dir
        relay = RelayModel(defaults:defaults,folder:dir)
        defaults.register(defaults:["title":"Teemo","size":78.0,"enabled":true,"voice":true,
                                    "nap":Motion.automaticNap,"cursorReactions":true,"controlReactions":false,
                                    "autoRest":true,"bedOnLeft":false])
        autoRest = defaults.bool(forKey:"autoRest")
        bedOnLeft = defaults.bool(forKey:"bedOnLeft")
        cursorReactions = defaults.bool(forKey:"cursorReactions")
        controlReactions = defaults.bool(forKey:"controlReactions")
        title = defaults.string(forKey:"title") ?? "Teemo"
        size = min(128,max(42,defaults.double(forKey:"size")))
        accessory = defaults.string(forKey:"accessory").flatMap(Accessory.init) ?? .none
        enabled = defaults.bool(forKey:"enabled")
        voice = defaults.bool(forKey:"voice")
        nap = defaults.double(forKey:"nap")
        recorded = FileManager.default.fileExists(atPath:voiceURL.path)
        LiveCat.shared.accessory = accessory
    }

    var voiceURL: URL { folder.appendingPathComponent("Voice.audio") }
    func chooseSound() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.wav,.mp3,.mpeg4Audio,.aiff]
        panel.prompt = String(localized: "Choose Recording")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf:url,options:.mappedIfSafe)
            guard data.count < 20_000_000, let test = try? AVAudioPlayer(data:data), test.duration > 0 else {
                errorMessage = String(localized: "Choose a WAV, M4A, AIFF, or MP3 file up to 20 MB."); return
            }
            try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true)
            try data.write(to:voiceURL,options:.atomic)
            recorded = true
            audio?.stop(); audio = nil
            voice = true; demo(.meow)
        } catch { errorMessage = error.localizedDescription }
    }
    func resetSound() {
        do {
            try FileManager.default.removeItem(at:voiceURL)
            audio?.stop(); audio = nil; recorded = false
        } catch { errorMessage = error.localizedDescription }
    }
    private func play(_ now: Double) {
        guard voice, now - lastPlay > 0.72 else { return }
        if audio == nil {
            if recorded, let data = try? Data(contentsOf:voiceURL) { audio = try? AVAudioPlayer(data:data) }
            if audio == nil, let url = Bundle.main.url(forResource:"Meow",withExtension:"wav") {
                audio = try? AVAudioPlayer(contentsOf:url)
            }
        }
        guard let audio else { return }
        stopSound?.cancel()
        audio.currentTime = 0
        audio.volume = 0.4
        if audio.play() { lastPlay = now }
        if audio.duration > 2 {
            let stop = DispatchWorkItem { [weak audio] in audio?.setVolume(0,fadeDuration:0.12) }
            stopSound = stop
            DispatchQueue.main.asyncAfter(deadline:.now()+1.88, execute:stop)
            // Avoid keeping a long source playing after the preview.
            DispatchQueue.main.asyncAfter(deadline:.now()+2.04) { [weak self, weak audio] in
                if self?.lastPlay == now { audio?.stop() }
            }
        }
    }
    func demo(_ pose: Pose, audible: Bool = true) {
        let now = ProcessInfo.processInfo.systemUptime
        started = now
        preview = pose
        duration = pose.clip.loop && pose != .loading ? 2.8 : pose.clip.seconds
        if pose == .meow && audible { play(now) }
        onCue?(pose,duration)
    }
}
