import AVFoundation
import Combine

@MainActor
final class AudioPlayer: ObservableObject {
    @Published var isPlaying:             Bool   = false
    @Published var position:              Double = 0
    @Published private(set) var duration: Double = 0

    @Published var semitones:             Double = 0
    {
        didSet {
            // cents; rate stays 1.0
            timePitch.pitch = Float(semitones * 100)
        }
    }

    private let engine                  = AVAudioEngine()
    private let node                    = AVAudioPlayerNode()
    private let timePitch               = AVAudioUnitTimePitch()
    private var file:      AVAudioFile?

    // where the scheduled segment begins
    private var startTime: Double       = 0

    init() {
        engine.attach(node)
        engine.attach(timePitch)

        // smoother, a bit more CPU
        timePitch.overlap = 16
    }
    func load(_ url: URL) throws {
        let newFile =  try AVAudioFile(forReading: url)
        node.stop()
        engine.stop()

        let format = newFile.processingFormat   

        engine.connect(node, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)
        file = newFile
        duration = Double(newFile.length) / format.sampleRate
        isPlaying = false
        seek(to: 0)
    }
    func seek(to time: Double) {
        guard let file else { return }
        let rate = file.processingFormat.sampleRate
        let frame = min(
            max( AVAudioFramePosition(time * rate), 0 ), 
            file.length
        )

        node.stop()
        startTime = Double(frame) / rate
        position = startTime

        let remaining = file.length - frame
        guard remaining > 0 else {
            isPlaying = false
            return
        }

        node.scheduleSegment(file, startingFrame: frame, 
                             frameCount: AVAudioFrameCount(remaining), 
                             at: nil)

        if isPlaying {
            node.play()
        }
    }
    func togglePlay() {
        guard file != nil else { return }
        if isPlaying {
            tick()
            isPlaying = false
            node.pause()
            return
        }

        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)

            if !engine.isRunning {
                try engine.start()
                seek(to: position)
            }

            if position >= duration - 0.05 {
                seek(to: 0)
            }

            node.play()
            isPlaying = true

        } catch {
            print("Audio error: \(error)")
        }
    }
    func tick() {
        guard isPlaying,
            let last = node.lastRenderTime,
            let time = node.playerTime(forNodeTime: last) else { 
                return 
            }
        
        position = min(startTime + Double(time.sampleTime) / time.sampleRate, 
                       duration)
        if position >= duration - 0.05 {
            isPlaying = false
            node.stop()
        }
    }
}