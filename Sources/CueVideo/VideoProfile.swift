import SwiftUI
import IOKit
import Metal

final class VideoProfile: ObservableObject {
    static let shared = VideoProfile()
    @Published var height = 1080
    @Published var fps = 60
    var lastRate = "—"
    private var samples: [ObjectIdentifier:(shown:Int, missed:Int)] = [:]
    func mark(_ view: NSView, skipped: Int) {
        let key = ObjectIdentifier(view)
        let old = samples[key] ?? (0,0)
        samples[key] = (old.0+1,old.1+skipped)
    }
    func drain() -> (Int,Int)? {
        defer { samples.removeAll(keepingCapacity: true) }
        return samples.values.max { $0.shown < $1.shown }
    }
}

struct ProgramWindow: View {
    @ObservedObject var profile = VideoProfile.shared
    @Environment(\.displayScale) var displayScale
    var body: some View {
        let height = CGFloat(profile.height) / displayScale
        GeometryReader { geo in
            ProgramPicture()
                .frame(width: height*16/9, height: height)
                .scaleEffect(min(geo.size.width*9/16,geo.size.height)/height)
                .frame(width: geo.size.width,height: geo.size.height)
        }.background(Color.black)
    }
}

struct StudioVitals: View {
    @State private var summary = ""
    @State private var last = ProcessInfo.processInfo.systemUptime
    @State private var cpu = clock()
    static func gpu() -> String {
        var index: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &index) == KERN_SUCCESS else { return "—" }
        defer { IOObjectRelease(index) }
        while true {
            let item = IOIteratorNext(index)
            guard item != 0 else { break }
            defer { IOObjectRelease(item) }
            if let data = IORegistryEntryCreateCFProperty(item, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String:Any],
               let v = data["Device Utilization %"] as? NSNumber { return "\(v.intValue)%" }
        }
        return "—"
    }
    var body: some View {
        Text(summary).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
            .help("CPU du processus (100 % par cœur) · GPU système si disponible · vue RTSP la plus active, images affichées et sautées depuis le dernier relevé")
            .onReceive(Timer.publish(every: 1,on: .main,in: .common).autoconnect()) { _ in
                let time = ProcessInfo.processInfo.systemUptime, used = clock()
                let dt = max(0.01,time-last)
                let percent = Int(Double(used-cpu)*100 / Double(CLOCKS_PER_SEC)/dt)
                let frames = VideoProfile.shared.drain()
                let rate = frames.map { "\(Int((Double($0.0)/dt).rounded())) i/s · \($0.1) sautées" } ?? "—"
                VideoProfile.shared.lastRate = rate
                summary = "CPU \(percent)%   GPU \(Self.gpu())   RTSP \(rate)"
                last = time
                cpu = used
            }
    }
}
