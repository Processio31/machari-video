import MachariSuite
import SwiftUI

private extension NSScreen {
    var workspaceID:String {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return localizedName+"-"+(number?.stringValue ?? "")
    }
}

@MainActor final class StudioWorkspace:NSObject,ObservableObject,NSWindowDelegate {
    static let shared = StudioWorkspace()
    weak var guide:DockGuide?
    private var drag:PanelDrag?
    private weak var initialParent:NSView?
    private var returnTo:[Module:Module] = [:]
    private var escape:Any?
    private var original:CGRect?
    private let ghost = NSImageView()
    private func cleanDrag() {
        ghost.removeFromSuperview()
        ghost.image = nil
        if let escape {NSEvent.removeMonitor(escape)}
        escape = nil
        drag = nil
        guide?.target = nil
        guide?.zones = []
        guide?.clearTitle()
    }
    func cancelDrag() {
        guard let d = drag else {return}
        if d.moved {NSCursor.pop()}
        if let original {
            windows[d.key]?.setFrame(original,display:true)
            windows[d.key]?.alphaValue = 1
        } else if windows[d.key] != nil {
            dismiss(d.key)
            if let initialParent,let open {mount(d.key,in:initialParent,action:open)}
        }
        cleanDrag()
    }
    func begin(_ key:Module,at p:CGPoint) {
        guard zoom == nil,!layout.frozen,!layout.locked.contains(key),!Module.fixed.contains(key) else {return}
        cancelDrag()
        original = windows[key]?.frame
        escape = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.cancelDrag(); return nil }
            return event
        }
        initialParent = hosts[key]?.superview
        let frame = windows[key]?.frame
        let source = guide.flatMap { layout.geometry($0.bounds.size).leaves.first(where:{$0.items.contains(key)})?.frame }
        let size = frame?.size ?? CGSize(width:max(280,source?.width ?? 520),height:max(150,source?.height ?? 340))
        let offset = frame.map {CGPoint(x:p.x-$0.minX,y:$0.maxY-p.y)} ?? CGPoint(x:min(130,size.width/2),y:14)
        drag = PanelDrag(key:key,start:p,offset:offset,size:size,floating:frame != nil)
    }

    private func candidate(_ key:Module,_ p:CGPoint)->(StudioLayout,CGRect)? {
        guard let guide,let main = guide.window,!main.isMiniaturized,main.isVisible else {return nil}
        let point = guide.convert(main.convertPoint(fromScreen:p),from:nil)
        return layout.docking(key,at:point,size:guide.bounds.size)
    }

    func track(_ p:CGPoint) {
        guard var d = drag else {return}
        if !d.moved {
            guard hypot(p.x-d.start.x,p.y-d.start.y)>4 else {return}
            d.moved = true
            drag = d
            NSCursor.closedHand.push()
            if let view = hosts[d.key], !view.bounds.isEmpty,let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:rep)
                let image = NSImage(size:view.bounds.size)
                image.addRepresentation(rep)
                ghost.image = image
                ghost.alphaValue = 0.46
                guide?.addSubview(ghost)
            }
        }
        let target = candidate(d.key,p)
        guide?.target = target?.1
        if let guide,let main = guide.window {
            let pt = guide.convert(main.convertPoint(fromScreen:p),from:nil)
            let scale = min(1,420/d.size.width)
            ghost.frame = CGRect(x:pt.x-d.offset.x*scale,y:pt.y+6,width:d.size.width*scale,height:d.size.height*scale)
            guide.zones = layout.geometry(guide.bounds.size).leaves.map{$0.frame}
            guide.follow(d.key.title,at:pt)
        }
        let frame = CGRect(x:p.x-d.offset.x,y:p.y+d.offset.y-d.size.height,width:d.size.width,height:d.size.height)
        if windows[d.key] == nil, let main = guide?.window,!main.frame.contains(p) {
            let screen = NSScreen.screens.first{$0.frame.contains(p)}
            display(d.key,temporary:FloatingFrame(rect:frame,display:screen?.workspaceID ?? ""))
        }
        if let w = windows[d.key] {
            w.alphaValue = target == nil ? 1:0.14
            w.setFrameOrigin(frame.origin)
        }
    }

    @discardableResult func finish(_ p:CGPoint)->Bool {
        guard let d = drag else {return false}
        defer {cleanDrag()}
        guard d.moved else {return false}
        defer {NSCursor.pop()}
        track(p)
        if let (next,_) = candidate(d.key,p) {
            dismiss(d.key)
            if !d.floating,let initialParent,let open,let size = guide?.bounds.size,
               let prior = layout.geometry(size).leaves.first(where:{$0.active == d.key}),
               next.geometry(size).leaves.contains(where:{$0.active == d.key && $0.id == prior.id}) {
                mount(d.key,in:initialParent,action:open)
            }
            layout = next
            guide?.window?.makeKeyAndOrderFront(nil)
        } else if let w = windows[d.key] {
            if !d.floating,guide?.window?.frame.contains(p) == true {
                dismiss(d.key)
                if let initialParent,let open {mount(d.key,in:initialParent,action:open)}
            } else {
                w.alphaValue = 1
                if !d.floating {storeAnchor(d.key)}
                layout.remove(d.key)
                let screen = NSScreen.screens.first{$0.frame.contains(p)} ?? w.screen
                position(w,FloatingFrame(rect:w.frame,display:screen?.workspaceID ?? ""))
                drag = nil
                remember(w)
                w.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }
    private let defaults = UserDefaults.standard
    private var save:DispatchWorkItem?
    private var hosts:[Module:NSView] = [:]
    private var windows:[Module:NSWindow] = [:]
    private var open:OpenWindowAction?
    @Published var layout = StudioLayout() { didSet {
        guard open != nil else {return}
        save?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.persist() }
        save = task
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25,execute:task)
    }}
    @Published var named:[String:StudioLayout] = [:]
    @Published var zoom:Module?
    override init() {
        super.init()
        #if DEBUG
        if ProcessInfo.processInfo.environment["CUEVIDEO_STUDIO_CHECK"] == "1" {return}
        #endif
        if let data = defaults.data(forKey:"dock.last"),let value = try? JSONDecoder().decode(StudioLayout.self,from:data) {layout = value.lowerOnly}
        if let data = defaults.data(forKey:"dock.saved"),let value = try? JSONDecoder().decode([String:StudioLayout].self,from:data) {named = value}
        NotificationCenter.default.addObserver(self,selector:#selector(recover),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(persist),name:NSApplication.willTerminateNotification,object:nil)
    }
    var snapshot:StudioLayout {
        var value = layout
        value.width = defaults.object(forKey:"shelf.width") as? Double ?? 193
        return value
    }
    @objc func persist() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["CUEVIDEO_STUDIO_CHECK"] == "1" {return}
        #endif
        guard open != nil else {return}
        defaults.set(try? JSONEncoder().encode(snapshot),forKey:"dock.last")
    }
    func nameLayout() {
        let alert = NSAlert()
        alert.messageText = "Enregistrer l’espace de travail"
        let field = NSTextField(frame:NSRect(x:0,y:0,width:300,height:24))
        field.placeholderString = "Nom de la configuration"
        alert.accessoryView = field
        alert.addButton(withTitle:"Enregistrer")
        alert.addButton(withTitle:"Annuler")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else {return}
        let name = field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty else {return}
        named[name] = snapshot
        defaults.set(try? JSONEncoder().encode(named),forKey:"dock.saved")
    }
    func start(_ action:OpenWindowAction) {
        open = action
        persist()
        for key in layout.detached.keys where windows[key] == nil { display(key) }
    }
    func canMount(_ key:Module)->Bool { windows[key] == nil && layout.detached[key] == nil }
    func mount(_ key:Module,in parent:NSView,action:OpenWindowAction) {
        if hosts[key] == nil {
            let view = NSHostingView(rootView:StudioModule(key:key,openWindow:action).booth().preferredColorScheme(.dark))
            view.sizingOptions = []
            view.autoresizingMask = [.width,.height]
            hosts[key] = view
        }
        guard let view = hosts[key],view.superview !== parent else {return}
        view.removeFromSuperview()
        view.frame = parent.bounds
        parent.addSubview(view)
    }
    func load(_ value:StudioLayout) {
        for key in Array(windows.keys) {dismiss(key)}
        zoom = nil
        returnTo.removeAll()
        layout = value.lowerOnly
        defaults.set(value.width,forKey:"shelf.width")
        for key in layout.detached.keys { display(key) }
    }
    func preset(_ p:StudioPreset) {
        load(StudioLayout(root:p.layout))
        if p == .recital || p == .songs {Suite.shared.openCollection(songs:p == .songs)}
        if p == .dual {detach(.mixer)}
    }
    func dismiss(_ key:Module) {
        if let w = windows.removeValue(forKey:key) {w.delegate = nil; w.close()}
        zoom = nil
    }
    func toggle(_ key:Module) {
        dismiss(key)
        if layout.items.contains(key) {layout.remove(key)} else {layout.place(key)}
    }
    private func storeAnchor(_ key:Module) {
        let g = layout.geometry(CGSize(width:1200,height:600))
        returnTo[key] = g.leaves.first(where:{$0.items.contains(key)})?.items.first(where:{$0 != key})
    }
    func reveal(_ key:Module) {
        if let window = windows[key] {
            window.makeKeyAndOrderFront(nil)
            return
        }
        zoom = nil
        if layout.items.contains(key) {
            layout.root = layout.root?.selecting(key)
        } else if !layout.frozen {
            layout.place(key,at:layout.root?.items.first(where:{[.sources,.titles,.mixer].contains($0)}))
        }
    }

    func attach(_ key:Module) {
        dismiss(key)
        let anchor = returnTo.removeValue(forKey:key) ?? [.sources,.scenes,.titles,.mixer].first(where:{layout.root?.items.contains($0) == true})
        layout.place(key,at:anchor)
    }
    func detach(_ key:Module) {
        guard let screen = NSScreen.screens.first(where:{$0 !== NSScreen.main}) ?? NSScreen.main else {return}
        let f = screen.visibleFrame
        zoom = nil
        storeAnchor(key)
        layout.remove(key)
        layout.detached[key] = FloatingFrame(rect:CGRect(x:f.midX-360,y:f.midY-220,width:720,height:440),display:screen.workspaceID)
        display(key)
    }
    func display(_ key:Module,temporary:FloatingFrame? = nil) {
        guard !Module.fixed.contains(key),let action = open,let info = temporary ?? layout.detached[key] else {return}
        let w = DockWindow(contentRect:info.rect,styleMask:[.titled,.resizable,.closable,.miniaturizable],backing:.buffered,defer:false)
        w.ownerDesk = self
        w.module = key
        w.title = "Machari · "+key.title
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.fullScreenPrimary]
        w.appearance = NSAppearance(named:.darkAqua)
        w.level = info.pinned ? .floating:.normal
        windows[key] = w
        if let parent = w.contentView {mount(key,in:parent,action:action)}
        position(w,info)
        w.delegate = self
        if temporary != nil {w.orderFront(nil)} else {w.makeKeyAndOrderFront(nil);remember(w)}
    }
    func position(_ w:NSWindow,_ info:FloatingFrame) {
        guard !w.styleMask.contains(.fullScreen),let f = (NSScreen.screens.first{$0.workspaceID == info.display && $0.frame.intersects(info.rect)} ?? NSScreen.main)?.visibleFrame else {return}
        let width = min(info.rect.width,f.width),height = min(info.rect.height,f.height)
        w.setFrame(CGRect(x:max(f.minX,min(f.maxX-width,info.rect.minX)),y:max(f.minY,min(f.maxY-height,info.rect.minY)),width:width,height:height),display:true)
    }
    @objc func recover() {
        for (key,w) in windows {if let info = layout.detached[key] {position(w,info)}}
    }
    func remember(_ w:NSWindow?) {
        guard drag == nil,let w,!w.styleMask.contains(.fullScreen),!w.isMiniaturized,let screen = w.screen,let key = windows.first(where:{$0.value === w})?.key else {return}
        layout.detached[key] = FloatingFrame(rect:w.frame,display:screen.workspaceID,pinned:w.level == .floating)
    }
    func windowDidMove(_ n:Notification) {remember(n.object as? NSWindow)}
    func windowDidResize(_ n:Notification) {remember(n.object as? NSWindow)}
    func windowShouldClose(_ sender:NSWindow)->Bool {
        if let key = windows.first(where:{$0.value === sender})?.key {attach(key);persist()}
        return false
    }
    func pin(_ key:Module) {
        guard let w = windows[key] else {return}
        w.level = w.level == .floating ? .normal:.floating
        remember(w)
    }
    #if DEBUG
    func checkCanvas() {
        let w = NSWindow(contentRect:NSRect(x:15,y:25,width:1100,height:670),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        let canvas = NSHostingView(rootView:WorkspaceCanvas().booth().preferredColorScheme(.dark))
        canvas.sizingOptions = []
        w.contentView = canvas
        w.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until:Date().addingTimeInterval(0.35))
        guard let guide,guide.window === w,guide.bounds.width > 1000 else {fatalError("Zone ancrable absente")}
        let fixed = Module.fixed.map { hosts[$0]! }
        let frames = fixed.map { $0.convert($0.bounds,to:nil) }
        precondition(frames.allSatisfy{$0.height >= 38 && $0.width > 100})
        precondition(frames.filter{$0.height > 240}.count == 3)
        let source = hosts[.sources]!
        let leaf = layout.geometry(guide.bounds.size).leaves.first{$0.active == .sources}!
        func send(_ type:NSEvent.EventType,_ p:CGPoint) {
            w.sendEvent(NSEvent.mouseEvent(with:type,location:guide.convert(p,to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!)
        }
        let grip = CGPoint(x:leaf.frame.minX+30,y:leaf.frame.minY+12)
        let outside = CGPoint(x:guide.bounds.width+45,y:grip.y)
        begin(.sources,at:w.convertPoint(toScreen:guide.convert(grip,to:nil)))
        track(w.convertPoint(toScreen:guide.convert(outside,to:nil)))
        precondition(ghost.image != nil)
        cancelDrag()
        precondition(source.window === w && windows[.sources] == nil)
        send(.leftMouseDown,grip)
        send(.leftMouseDragged,outside)
        send(.leftMouseUp,outside)
        precondition(windows[.sources] != nil && source.window === windows[.sources])
        RunLoop.main.run(until:Date().addingTimeInterval(0.15))
        attach(.sources)
        RunLoop.main.run(until:Date().addingTimeInterval(0.15))
        let limit = Date().addingTimeInterval(1)
        while source.window !== w && Date() < limit {RunLoop.main.run(until:Date().addingTimeInterval(0.02))}
        precondition(source.window === w,"La vue Sources doit rejoindre sa fenêtre")
        precondition(frames == fixed.map{$0.convert($0.bounds,to:nil)},"Les moniteurs doivent rester en place")
        print("OK surface Studio · Sources détaché et réancré, géométrie des moniteurs et transitions stable")
        w.close()
    }
    func checkWindow() {
        layout = StudioLayout()
        open = EnvironmentValues().openWindow
        detach(.ptz)
        let host = hosts[.ptz]!
        let w = windows[.ptz]!
        precondition(host.window === w)
        pin(.ptz)
        precondition(w.level == .floating)
        w.performClose(nil)
        precondition(windows[.ptz] == nil && layout.root!.items.contains(.ptz))
        let parent = NSView()
        mount(.ptz,in:parent,action:open!)
        precondition(host.superview === parent)
        let main = NSWindow(contentRect:NSRect(x:40,y:100,width:680,height:440),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        main.isReleasedWhenClosed = false
        let lower = DockGuide(frame:NSRect(x:0,y:0,width:680,height:230))
        main.contentView!.addSubview(lower)
        guide = lower
        let grip = TitleGrip(frame:NSRect(x:0,y:115,width:130,height:24))
        grip.desk = self
        grip.key = .ptz
        main.contentView!.addSubview(grip)
        main.makeKeyAndOrderFront(nil)
        func mouse(_ type:NSEvent.EventType,_ w:NSWindow,_ p:NSPoint) {
            let e = NSEvent.mouseEvent(with:type,location:p,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            w.sendEvent(e)
        }
        let start = NSPoint(x:48,y:126), outside = NSPoint(x:730,y:130)
        mouse(.leftMouseDown,main,start)
        mouse(.leftMouseDragged,main,outside)
        precondition(host.window != nil && host.window === windows[.ptz])
        mouse(.leftMouseUp,main,outside)
        precondition(layout.detached[.ptz] != nil)
        let floating = windows[.ptz]!
        let destination = main.convertPoint(toScreen:NSPoint(x:674,y:115))
        mouse(.leftMouseDown,floating,NSPoint(x:146,y:floating.frame.height-12))
        mouse(.leftMouseDragged,floating,floating.convertPoint(fromScreen:destination))
        precondition(lower.target != nil)
        mouse(.leftMouseUp,floating,floating.convertPoint(fromScreen:destination))
        precondition(lower.target == nil && layout.root?.items.last == .ptz && windows[.ptz] == nil)
        mount(.ptz,in:parent,action:open!)
        precondition(host.superview === parent)
        mouse(.leftMouseDown,main,start)
        mouse(.leftMouseDragged,main,outside)
        mouse(.leftMouseDragged,main,NSPoint(x:4,y:104))
        mouse(.leftMouseUp,main,NSPoint(x:4,y:104))
        precondition(layout.root?.items.first == .ptz && windows[.ptz] == nil)
        layout.frozen = true
        begin(.ptz,at:start)
        precondition(drag == nil)
        main.close()
        print("OK souris AppKit · sortie, réancrage par la barre native, aller-retour continu et verrou")
        open = nil
        save?.cancel()
    }
    #endif
    func full(_ key:Module) {windows[key]?.toggleFullScreen(nil)}
}

struct PanelActions:View {
    let key:Module
    @ObservedObject var desk = StudioWorkspace.shared
    var body:some View {
        let locked = desk.layout.frozen || desk.layout.locked.contains(key)
        if let info = desk.layout.detached[key] {
            Button("Réancrer"){desk.attach(key)}.disabled(locked)
            Button(info.pinned ? "Niveau normal":"Toujours devant"){desk.pin(key)}
            Button("Plein écran"){desk.full(key)}
        } else {
            Button("Détacher"){desk.detach(key)}.disabled(locked)
            if desk.layout.items.contains(key) {
                Button(desk.zoom == key ? "Restaurer":"Agrandir"){desk.zoom = desk.zoom == key ? nil:key}
            }
        }
        Button(desk.layout.items.contains(key) ? "Masquer":"Afficher"){desk.toggle(key)}.disabled(locked)
        Button(desk.layout.locked.contains(key) ? "Déverrouiller":"Verrouiller"){
            if desk.layout.locked.contains(key) {desk.layout.locked.remove(key)} else {desk.layout.locked.insert(key)}
        }.disabled(desk.layout.frozen)
    }
}
struct WorkspaceMenu:View {
    @ObservedObject var desk = StudioWorkspace.shared
    var body:some View {
        Toggle("Verrouiller la disposition",isOn:$desk.layout.frozen)
        ForEach([Module.text,.rundown]) { key in
            Button("Machari "+key.title){
                Booth.shared.view = .operate
                Booth.shared.macStudio = true
                desk.reveal(key)
            }.disabled(desk.layout.frozen && !desk.layout.items.contains(key))
        }
        Menu("Panneaux") {
            ForEach(Module.movable) { key in
                Menu((desk.layout.items.contains(key) ? "✓ ":"")+key.title){PanelActions(key:key)}
            }
        }
        Menu("Espaces de travail") {
            ForEach(StudioPreset.allCases,id:\.self) { p in Button(p.rawValue){desk.preset(p)} }
            Divider()
            ForEach(desk.named.keys.sorted(),id:\.self) { name in Button(name){if let value = desk.named[name] {desk.load(value)}} }
        }.disabled(desk.layout.frozen)
        Button("Enregistrer l’espace de travail…"){desk.nameLayout()}
        Button("Réinitialiser la disposition"){desk.preset(.full)}.disabled(desk.layout.frozen)
    }
}

private struct PanelMount:NSViewRepresentable {
    let key:Module
    let action:OpenWindowAction
    func makeNSView(context:Context)->NSView {NSView()}
    func updateNSView(_ view:NSView,context:Context) {
        let desk = StudioWorkspace.shared
        if desk.canMount(key) {desk.mount(key,in:view,action:action)}
    }
}

struct WorkspaceCanvas:View {
    @ObservedObject var desk = StudioWorkspace.shared
    @Environment(\.openWindow) var open
    @State private var initial:Double?
    var body:some View {
        GeometryReader { proxy in
            VStack(spacing:4) {
                HStack(spacing:3) {
                    PanelMount(key:.stream,action:open)
                    PanelMount(key:.record,action:open).frame(width:min(400,proxy.size.width*0.36))
                }.frame(height:40)
                HStack(spacing:5) {
                    PanelMount(key:.preview,action:open).frame(maxWidth:.infinity)
                    PanelMount(key:.effects,action:open).frame(width:124)
                    PanelMount(key:.program,action:open).frame(maxWidth:.infinity)
                }.frame(height:proxy.size.height*0.46)
                GeometryReader { lower in
                    panels(desk.layout.geometry(lower.size,maximized:desk.zoom))
                }.coordinateSpace(name:"dock")
                    .overlay(GuideLayer().allowsHitTesting(false))
            }
        }.padding(4).background(Color(red:0.042,green:0.055,blue:0.072))
        .onAppear {desk.start(open)}
    }
    func handle(_ key:Module)->some View {
        DragHandle(key:key,movable:desk.zoom == nil && !desk.layout.frozen && !desk.layout.locked.contains(key))
    }
    func panels(_ g:DockGeometry)->some View {
        ZStack(alignment:.topLeading) {
            Color.clear
            ForEach(g.leaves) { leaf in
                let r = leaf.frame
                VStack(spacing:0) {
                    HStack(spacing:0) {
                        ScrollView(.horizontal,showsIndicators:false) {
                            HStack(spacing:0) {
                                ForEach(leaf.items) { key in
                                    let selected = leaf.active == key
                                    Text(key.title).font(.system(size:11,weight:.semibold))
                                        .foregroundStyle(key == .text ? Color.mint:key == .rundown ? Color.orange:selected ? .white:Color.white.opacity(0.6))
                                        .padding(.horizontal,10).frame(height:24)
                                        .background(selected ? Color.white.opacity(0.065):Color.clear)
                                        .overlay(alignment:.bottom) {
                                            if selected {Rectangle().fill(Color.cyan.opacity(0.75)).frame(height:1)}
                                        }
                                        .overlay(handle(key))
                                        .contextMenu {PanelActions(key:key)}
                                }
                            }
                        }.frame(maxWidth:leaf.items.reduce(CGFloat.zero){$0+ceil(($1.title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:11,weight:.semibold)]).width)+20})
                        handle(leaf.active).frame(minWidth:10,maxWidth:.infinity)
                    }.frame(height:24).background(Color(red:0.09,green:0.106,blue:0.128))
                    PanelMount(key:leaf.active,action:open).id(leaf.active)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                }.frame(width:r.width,height:r.height).background(T.surface).clipped().offset(x:r.minX,y:r.minY)
            }
                ForEach(g.bars) { bar in
                    let r = bar.frame
                    Rectangle().fill(Color.clear).contentShape(Rectangle()).frame(width:r.width,height:r.height).overlay {Rectangle().fill(Color.white.opacity(0.06)).frame(width:bar.vertical ? nil:1,height:bar.vertical ? 1:nil)}
                        .onHover { inside in
                            if inside {(bar.vertical ? NSCursor.resizeUpDown:NSCursor.resizeLeftRight).push()} else {NSCursor.pop()}
                        }
                        .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("dock")).onChanged { v in
                            if initial == nil {initial = bar.ratio}
                            let delta = bar.vertical ? v.translation.height:v.translation.width
                            desk.layout.root = desk.layout.root?.resized(bar.id[...],(initial ?? bar.ratio)+delta/max(1,bar.length))
                        }.onEnded {_ in initial = nil})
                        .allowsHitTesting(!desk.layout.frozen).offset(x:r.minX,y:r.minY)
                }
            if g.leaves.isEmpty {Menu("Affichage"){WorkspaceMenu()}.fixedSize().padding()}
        }
    }
}
