import SwiftUI
import AVFoundation
import CoreImage

// One silent, local decoder per file, shared by rehearsal and all outputs.
final class Backdrop {
    static var pool = [String:Backdrop]()
    static let context = CIContext(options:[.cacheIntermediates:false])
    private let player:AVPlayer
    private let output = AVPlayerItemVideoOutput(pixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
    private var last:CGImage?
    private var lastAccess = Date()
    private var token:NSObjectProtocol?
    private var idle:Timer?
    init(_ url:URL) {
        let item = AVPlayerItem(url:url)
        item.add(output)
        player = AVPlayer(playerItem:item)
        player.isMuted = true
        player.volume = 0
        token = NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main){[weak self] _ in
            self?.player.seek(to:.zero);self?.player.play()
        }
        idle = Timer.scheduledTimer(withTimeInterval:3,repeats:true){[weak self] timer in
            guard let self else {timer.invalidate();return}
            if Date().timeIntervalSince(self.lastAccess)>3 {Backdrop.pool.removeValue(forKey:url.path);timer.invalidate()}
        }
        player.play()
    }
    deinit {
        player.pause()
        if let token {NotificationCenter.default.removeObserver(token)}
        idle?.invalidate()
    }
    static func sample(_ path:String)->CGImage? {
        guard path.hasPrefix("/"),["mp4","m4v","mov"].contains(URL(fileURLWithPath:path).pathExtension.lowercased()) else {return nil}
        let source = pool[path] ?? Backdrop(URL(fileURLWithPath:path))
        pool[path] = source
        source.lastAccess = Date()
        let time = source.player.currentTime()
        if source.output.hasNewPixelBuffer(forItemTime:time),let frame = source.output.copyPixelBuffer(forItemTime:time,itemTimeForDisplay:nil) {
            let image = CIImage(cvPixelBuffer:frame)
            source.last = context.createCGImage(image,from:image.extent)
        }
        return source.last
    }
}
extension Frame {
    func moving(_ route:String)->Bool {
        guard let d = outputs[route],d.enabled,d.mode != "Incrustation",themes.indices.contains(d.theme) else {return false}
        return themes[d.theme].background=="Vidéo"
    }
}

final class Discovery:NSObject,ObservableObject,NetServiceBrowserDelegate,NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var pending = [NetService]()
    @Published var servers = [String:String]()
    func start(){browser.delegate = self;browser.searchForServices(ofType:"_machari._tcp.",inDomain:"local.")}
    func stop(){browser.stop();pending.forEach{$0.stop()};pending.removeAll();servers.removeAll()}
    func netServiceBrowser(_ browser:NetServiceBrowser,didFind service:NetService,moreComing:Bool) {
        pending.append(service);service.delegate = self;service.resolve(withTimeout:4)
    }
    func netServiceBrowser(_ browser:NetServiceBrowser,didRemove service:NetService,moreComing:Bool) {
        pending.removeAll{$0.name==service.name};servers.removeValue(forKey:service.name)
    }
    func netServiceDidResolveAddress(_ sender:NetService){
        if let txt = sender.txtRecordData(),let bytes = NetService.dictionary(fromTXTRecord:txt)["ip"],
           let ip = String(data:bytes,encoding:.utf8),Self.local(ip),sender.port==8765 {
            servers[sender.name] = ip
        }
    }
    static func local(_ ip:String)->Bool {
        var address = in_addr()
        guard inet_pton(AF_INET,ip,&address)==1 else {return false}
        let n = UInt32(bigEndian:address.s_addr)
        return n>>24==10 || n>>24==127 || n>>20==0xac1 || n>>16==0xc0a8
    }
}
struct NetworkPicker:View {
    @StateObject private var discovery = Discovery()
    @State private var address = ""
    var body:some View {
        VStack(alignment:.leading){
            ForEach(discovery.servers.keys.sorted(),id:\.self){name in Button(name){address = discovery.servers[name] ?? ""}}
            HStack{
                TextField("Adresse IPv4 du Mac",text:$address)
                Button("Ouvrir la régie web"){
                    if Discovery.local(address),let url = URL(string:"https://\(address):8765"){NSWorkspace.shared.open(url)}
                }.disabled(!Discovery.local(address))
            }
            Text("Vérifier l’empreinte du certificat sur le Mac de régie avant de saisir le code.").font(.caption)
        }.onAppear{discovery.start()}.onDisappear{discovery.stop()}
    }
}
