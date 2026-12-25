import SwiftUI
import AppKit

extension Color {
    init(suite text:String) {
        let v = UInt64(text.trimmingCharacters(in:CharacterSet(charactersIn:"#")),radix:16) ?? 0
        self.init(red:Double(v>>16&255)/255,green:Double(v>>8&255)/255,blue:Double(v&255)/255)
    }
}
enum Raster {
    static let cache:NSCache<NSString,NSImage> = {
        let c = NSCache<NSString,NSImage>();c.totalCostLimit = 72*1024*1024;return c
    }()
    static func image(_ path:String)->NSImage? {
        guard !path.isEmpty else {return nil}
        if let item = cache.object(forKey:path as NSString){return item}
        guard let img = NSImage(contentsOfFile:path) else {return nil}
        cache.setObject(img,forKey:path as NSString,cost:Int(img.size.width*img.size.height*4))
        return img
    }
}
struct TextCanvas:View {
    let frame:Frame
    let route:String
    var body:some View {
        if let d = frame.outputs[route],d.enabled,frame.themes.indices.contains(d.theme) {
            if frame.black {Color.black}
            else {
                GeometryReader { geo in
                    let size = geo.size
                    let split = d.mode=="Partagé",banner = d.mode=="Bandeau"
                    let custom = d.mode=="Personnalisé"
                    let w = size.width*(custom ? d.zone.width:split ? 0.5:1)
                    let h = size.height*(custom ? d.zone.height:banner ? 0.32:1)
                    scene(frame.themes[d.theme],d,w,h)
                        .frame(width:w,height:h).clipped()
                        .position(x:custom ? size.width*d.zone.midX:size.width-w/2,y:custom ? size.height*d.zone.midY:size.height-h/2)
                }
            }
        }
    }
    @ViewBuilder func background(_ t:Theme)->some View {
        let base = Color(suite:t.back),accent = Color(suite:t.accent)
        ZStack {
            if t.background=="Uni" {base}
            else if t.background=="Vidéo" {
                Color.black
                if let img = Backdrop.sample(t.image){Image(decorative:img,scale:1).resizable().scaledToFill()}
            } else if t.background=="Image",let img = Raster.image(t.image) {
                Image(nsImage:img).resizable().scaledToFill()
            } else if t.background != "Transparent" {
                LinearGradient(colors:[base,Color(suite:t.gradient)],startPoint:.topLeading,endPoint:.bottomTrailing)
            }
            if t.background=="Géométrie" {
                Canvas {ctx,size in
                    let step = max(10,size.width/14)
                    for x in 0...14 {for y in 0...Int(min(80,size.height/step+1)) {
                        let box = CGRect(x:CGFloat(x)*step,y:CGFloat(y)*step,width:step*0.68,height:step*0.68)
                        var path = Path(box)
                        path.addPath(Path(box),transform:CGAffineTransform(translationX:box.midX,y:box.midY).rotated(by:.pi/4).translatedBy(x:-box.midX,y:-box.midY))
                        ctx.stroke(path,with:.color(accent.opacity(0.10)),lineWidth:1)
                    }}
                }
            }
            if t.background=="Arche" {
                UnevenRoundedRectangle(topLeadingRadius:170,topTrailingRadius:170).stroke(accent.opacity(0.5),lineWidth:2).padding(10)
            }
        }.opacity(t.opacity)
    }
    func words(_ t:Theme)->Text {
        let c = frame.cue,lines = c.entry.lines
        var result = Text("")
        for i in c.shown where lines.indices.contains(i) {
            if i != c.shown.lowerBound {result = result+Text(c.entry.kind == .quran ? " ":"\n")}
            result = result+c.entry.formattedLine(i,text:lines[i])
            if t.numbers && c.entry.kind == .quran {
                result = result+Text(verbatim:" ﴿\(i+1)﴾ ").foregroundColor(Color(suite:t.accent))
            }
        }
        return result
    }
    func scene(_ t:Theme,_ d:Destination,_ w:CGFloat,_ h:CGFloat)->some View {
        let unit = min(w/1150,h/510)
        let arabic = frame.cue.entry.kind == .quran
        let first = frame.cue.entry.lines.dropFirst(frame.cue.index-1).first?.unicodeScalars.first(where: {CharacterSet.letters.contains($0)})?.value ?? 0
        let rtl = arabic || (0x590...0x8FF).contains(first) || (0xFB1D...0xFEFF).contains(first)
        let ratio = max(0.01,unit)
        let textSize = max(1,t.size*ratio)
        let family = arabic ? (t.quranFont ?? "Amiri Quran"):t.font
        let alignment:TextAlignment = t.align=="Gauche" ? .leading:t.align=="Droite" ? .trailing:.center
        let vertical:Alignment = t.position=="Haut" ? .top:t.position=="Bas" ? .bottom:.center
        return ZStack {
            if d.mode != "Incrustation" {background(t).frame(width:w,height:h).clipped()}
            VStack(spacing:8*ratio) {
                if arabic && (t.chapterName ?? t.reference) {
                    Text(verbatim:frame.cue.entry.sura?.name ?? "").font(.system(size:24*ratio,weight:.semibold)).foregroundStyle(Color(suite:t.accent))
                }
                if t.reference {
                    Text(verbatim:arabic ? "\(frame.cue.shown.lowerBound+1)–\(frame.cue.shown.upperBound)":frame.cue.label).font(.system(size:24*ratio,weight:.semibold))
                        .foregroundStyle(Color(suite:t.accent)).lineLimit(1).minimumScaleFactor(0.35)
                }
                words(t).font(.custom(family,fixedSize:textSize)).bold(t.bold && !arabic)
                    .foregroundStyle(Color(suite:t.foreground))
                    .multilineTextAlignment(alignment).lineSpacing(t.spacing*ratio)
                    .minimumScaleFactor(0.015).allowsTightening(false)
                    .shadow(color:.black.opacity(0.8),radius:t.shadow*ratio)
                    .shadow(color:.black,radius:t.stroke*ratio,x:t.stroke*ratio)
                    .padding(.vertical,arabic ? 12*ratio:0)
                    .environment(\.layoutDirection,rtl ? .rightToLeft:.leftToRight)
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:vertical)
                .padding(min(w,h)*min(0.32,max(0,t.margin/100)))
        }
    }
}

public struct TextOutput:View {
    @ObservedObject var model = Suite.shared
    let route:String
    let rehearsal:Bool
    public init(_ route:String = "Program",rehearsal:Bool = false){ self.route = route;self.rehearsal = rehearsal }
    public var body:some View {
        if rehearsal {
            if model.preview {TextCanvas(frame:model.prepared,route:route)}
        } else if !model.hidden && model.active {
            if model.animating || model.live?.moving(route)==true {
                TimelineView(.animation(minimumInterval:1/30)) { _ in composite(Date()) }
            } else { composite(Date()) }
        }
    }
    @ViewBuilder public func composite(_ date:Date)->some View {
        if !model.hidden {
            ZStack {
                if let old = model.previous {layer(old,date,true)}
                if let live = model.live {layer(live,date,false)}
            }
        }
    }
    @ViewBuilder func layer(_ frame:Frame,_ date:Date,_ out:Bool)->some View {
        if let d = frame.outputs[route],d.enabled,frame.themes.indices.contains(d.theme) {
            let t = frame.themes[d.theme]
            let changing = model.previous != nil && model.live != nil
            let motion = (changing ? t.changeMotion:nil) ?? (out ? t.exit:t.motion)
            let time = date.timeIntervalSince(model.animationStart)
            let x = motion=="Cut" || t.duration<=0 ? 1:min(1,max(0,time/t.duration))
            let u = t.curve=="Douce" ? x*x*(3-2*x):x
            let progress = out ? 1-u:u
            if progress>0 {
                GeometryReader {g in
                    TextCanvas(frame:frame,route:route)
                        .offset(x:(motion=="Gauche" ? -1:motion=="Droite" ? 1:0)*g.size.width*(1-progress),
                                y:(motion=="Haut" ? -1:motion=="Bas" ? 1:0)*g.size.height*(1-progress))
                        .mask(alignment:.leading){Rectangle().frame(width:g.size.width*(motion=="Masque" ? progress:1))}
                        .opacity(motion=="Fondu" ? progress:1)
                }.clipped()
            }
        }
    }
}

@MainActor final class Projectors:NSObject,NSWindowDelegate {
    static let shared = Projectors()
    private var escape:Any?
    var windows = [String:NSWindow]()
    func show(_ route:String,screen:NSScreen){
        if escape == nil {
            escape = NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] e in
                guard let self,e.keyCode==53,!self.windows.isEmpty else {return e}
                for key in Array(self.windows.keys){self.close(key)}
                return nil
            }
        }
        let w = windows[route] ?? NSWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        w.ignoresMouseEvents = true
        w.level = .floating
        w.contentView = NSHostingView(rootView:Projection(route:route))
        w.setFrame(screen.frame,display:true)
        w.orderFrontRegardless()
        windows[route] = w
    }
    func close(_ route:String){windows.removeValue(forKey:route)?.close()}
}
struct Projection:View {
    let route:String
    @ObservedObject var model = Suite.shared
    var body:some View {
        GeometryReader { geo in
            let r = model.live?.outputs[route]?.ratio ?? 16/9
            Group {
                if route=="Retour" && model.data.returnTimer==true {
                    TimelineView(.periodic(from:.now,by:1)){tick in
                        VStack {
                            if let row = model.event.active {
                                let left = Double(row.minutes)*60-row.elapsed(tick.date)
                                Text(row.title).font(.system(size:geo.size.width*0.045,weight:.medium)).lineLimit(1).minimumScaleFactor(0.3)
                                Text(clockText(left)).monospacedDigit().font(.system(size:geo.size.width*0.145,weight:.bold))
                                    .foregroundStyle(left<0 ? Color.red:left<=Double(model.event.alertMinutes ?? 1)*60 ? amber:emerald)
                            } else {Text(hour(tick.date)).font(.largeTitle)}
                        }.foregroundStyle(.white)
                    }
                } else {TextOutput(route)}
            }.frame(width:min(geo.size.width,geo.size.height*r),height:min(geo.size.height,geo.size.width/r))
                .position(x:geo.size.width/2,y:geo.size.height/2)
        }.background(.black)
    }
}
