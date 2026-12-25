import MachariSuite
import Foundation

enum Module:String,CaseIterable,Codable,Identifiable {
    case preview = "Preview", program = "Program", effects = "Transitions", ptz = "PTZ"
    case sources = "Sources", scenes = "Scènes", titles = "Habillages", mixer = "Mixeur"
    case o1 = "O1", o2 = "O2", o3 = "O3", o4 = "O4"
    case text = "Live Text", rundown = "Rundown"
    case stream = "Diffusion", record = "Enregistrement"
    var title:String { self == .rundown ? "Gestion des programmes" : rawValue }
    var id:String { rawValue }
    static let fixed:Set<Module> = [.preview,.effects,.program,.stream,.record]
    static let movable = allCases.filter { !fixed.contains($0) }
    static let channels:[Module] = [.o1,.o2,.o3,.o4]
}

enum DockEdge:String,CaseIterable {case left,right,top,bottom,center}
struct DockLeaf:Identifiable {
    var id:String
    var items:[Module]
    var active:Module
    var frame:CGRect
}
struct DockDivider:Identifiable {
    var id:String
    var vertical:Bool
    var frame:CGRect
    var length:CGFloat
    var ratio:Double
}
struct DockGeometry {
    var leaves = [DockLeaf]()
    var bars = [DockDivider]()
}
indirect enum DockTree:Codable {
    case tabs([Module],Module)
    case split(Bool,Double,DockTree,DockTree)
    static func group(_ modules:Module...)->Self { .tabs(modules,modules[0]) }
    var items:[Module] {
        switch self {
        case .tabs(let a,_): return a
        case let .split(_,_,a,b): return a.items+b.items
        }
    }
    func removing(_ key:Module)->Self? {
        switch self {
        case let .tabs(keys,active):
            let rest = keys.filter{$0 != key}
            guard let first = rest.first else {return nil}
            return .tabs(rest,active == key ? first:active)
        case let .split(v,r,a,b):
            guard let left = a.removing(key) else {return b}
            guard let right = b.removing(key) else {return a}
            return .split(v,r,left,right)
        }
    }
    func selecting(_ key:Module)->Self {
        switch self {
        case .tabs(let list,_): return list.contains(key) ? .tabs(list,key):self
        case let .split(v,r,a,b):return .split(v,r,a.selecting(key),b.selecting(key))
        }
    }
    func adding(_ key:Module,to target:Module,edge:DockEdge)->Self {
        switch self {
        case let .tabs(keys,_):
            guard keys.contains(target) else {return self}
            switch edge {
            case .center:return .tabs(keys+[key],key)
            case .top,.left:return .split(edge == .top,0.5,.group(key),self)
            case .bottom,.right:return .split(edge == .bottom,0.5,self,.group(key))
            }
        case let .split(v,r,a,b):return .split(v,r,a.adding(key,to:target,edge:edge),b.adding(key,to:target,edge:edge))
        }
    }
    func resized(_ path:Substring,_ value:Double)->Self {
        guard case let .split(v,r,a,b) = self else {return self}
        guard let side = path.first else {return .split(v,min(0.94,max(0.06,value)),a,b)}
        if side=="0" {return .split(v,r,a.resized(path.dropFirst(),value),b)}
        return .split(v,r,a,b.resized(path.dropFirst(),value))
    }
    func geometry(_ rect:CGRect,path:String = "",into result:inout DockGeometry) {
        switch self {
        case let .tabs(keys,active):
            result.leaves.append(DockLeaf(id:path,items:keys,active:active,frame:rect))
        case let .split(v,r,a,b):
            let size = v ? rect.height : rect.width
            let gap = min(6,size/5)
            let length = size-gap
            let limit = min(v ? 52:104,length/2)
            let first = min(length-limit,max(limit,length*r))
            let edge:CGRectEdge = v ? .minYEdge:.minXEdge
            let (left,rest) = rect.divided(atDistance:first,from:edge)
            let (bar,right) = rest.divided(atDistance:gap,from:edge)
            result.bars.append(DockDivider(id:path,vertical:v,frame:bar,length:length,ratio:r))
            a.geometry(left,path:path+"0",into:&result)
            b.geometry(right,path:path+"1",into:&result)
        }
    }
}

enum StudioPreset:String,CaseIterable {
    case full = "Régie complète",video = "Réalisation vidéo",titles = "Habillage",sound = "Mixage audio"
    case iso = "Enregistrement ISO",multi = "Production multicaméra",dual = "Double écran",custom = "Configuration personnalisée"
    case show = "Conducteur événementiel",recital = "Opérateur Qour’an",songs = "Opérateur Chants",projection = "Projection autonome",collab = "Régie collaborative"
    var layout:DockTree {
        let channels = DockTree.split(false,0.5,.split(false,0.5,.group(.o1),.group(.o2)),.split(false,0.5,.group(.o3),.group(.o4)))
        let libraries = DockTree.group(.sources,.scenes,.titles,.text,.rundown)
        switch self {
        case .full:
            return .split(false,0.61,libraries,.group(.mixer,.ptz,.o1,.o2,.o3,.o4))
        case .video:return .split(false,0.6,.group(.sources,.scenes),.group(.ptz))
        case .titles:return .split(true,0.23,channels,.group(.titles))
        case .sound:return .group(.mixer)
        case .iso:return .split(false,0.53,.group(.sources),.group(.mixer))
        case .multi:return .split(false,0.48,.group(.sources),.split(false,0.58,.group(.scenes),.group(.ptz)))
        case .dual:return .split(false,0.65,libraries,.group(.ptz))
        case .show:return .split(false,0.65,.group(.rundown),libraries.removing(.rundown)!)
        case .recital:return .split(false,0.68,.group(.text),.group(.rundown,.titles))
        case .songs:return .split(false,0.68,.group(.text),.group(.mixer,.rundown))
        case .projection:return .group(.text)
        case .collab:return .split(false,0.5,.group(.rundown,.sources,.scenes),.group(.text,.titles,.mixer,.ptz))
        case .custom:return libraries
        }
    }
}

struct FloatingFrame:Codable {
    var rect:CGRect
    var display:String
    var pinned = false
}
struct StudioLayout:Codable {
    var root:DockTree? = StudioPreset.full.layout
    var detached:[Module:FloatingFrame] = [:]
    var locked = Set<Module>()
    var frozen = false
    var width = 193.0
    var vertical = false
    var items:[Module] {(root?.items ?? [])+Array(detached.keys)}
    mutating func place(_ key:Module,at target:Module? = nil,edge:DockEdge = .center) {
        guard !Module.fixed.contains(key), key != target else {return}
        detached[key] = nil
        let remaining = root?.removing(key)
        if let tree = remaining,let anchor = target ?? tree.items.first,tree.items.contains(anchor) {
            root = tree.adding(key,to:anchor,edge:edge)
        } else if let remaining {root = .split(false,0.65,remaining,.group(key))}
        else {root = .group(key)}
    }
    mutating func remove(_ key:Module) {
        root = root?.removing(key);detached[key] = nil
    }
    func geometry(_ size:CGSize,maximized:Module? = nil)->DockGeometry {
        var g = DockGeometry()
        let node:DockTree? = maximized.map { .group($0) } ?? root
        node?.geometry(CGRect(origin:.zero,size:size),into:&g)
        return g
    }
}

extension StudioLayout {
    // Migrate saved workspaces from the version that allowed moving monitors.
    var lowerOnly:Self {
        var next = self
        for key in Module.fixed {
            next.remove(key)
            next.locked.remove(key)
        }
        return next
    }

    // Use the resulting tree for both the highlight and the final placement.
    func docking(_ key:Module, at point:CGPoint, size:CGSize) -> (StudioLayout,CGRect)? {
        let bounds = CGRect(origin:.zero,size:size)
        guard bounds.contains(point), !frozen, !locked.contains(key), !Module.fixed.contains(key) else {return nil}
        var next = self
        next.remove(key)
        let margin = min(18,min(size.width,size.height)*0.08)
        if let tree = next.root {
            if !bounds.insetBy(dx:margin,dy:margin).contains(point) {
                let x = min(point.x,size.width-point.x)
                let y = min(point.y,size.height-point.y)
                let vertical = y < x
                let before = vertical ? point.y < bounds.midY : point.x < bounds.midX
                next.root = .split(vertical,before ? 0.33:0.67,before ? .group(key):tree,before ? tree:.group(key))
            } else {
                guard let dest = geometry(size).leaves.first(where:{$0.frame.contains(point)}),
                      let anchor = dest.items.first(where:{$0 != key && !locked.contains($0)}) else {return nil}
                let r = dest.frame
                let x = (point.x-r.minX)/r.width, y = (point.y-r.minY)/r.height
                let edge:DockEdge = point.y-r.minY < 26 && dest.items.count > 1 ? .center:x < 0.24 ? .left:x > 0.76 ? .right:y < 0.24 ? .top:y > 0.76 ? .bottom:.center
                next.place(key,at:anchor,edge:edge)
                if edge == .center && point.y-r.minY < 26 {
                    next.root = next.root?.reorder(key,at:Int(x*CGFloat(dest.items.count)))
                }
            }
        } else {next.root = .group(key)}
        guard let frame = next.geometry(size).leaves.first(where:{$0.active == key})?.frame else {return nil}
        return (next,frame)
    }
}

extension DockTree {
    func reorder(_ key:Module,at index:Int)->Self {
        switch self {
        case .tabs(let list,_) where list.contains(key):
            var items = list.filter{$0 != key}
            items.insert(key,at:max(0,min(index,items.count)))
            return .tabs(items,key)
        case .split(let v,let ratio,let a,let b):return .split(v,ratio,a.reorder(key,at:index),b.reorder(key,at:index))
        default:return self
        }
    }
}
