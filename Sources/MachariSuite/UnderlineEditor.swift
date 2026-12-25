import SwiftUI
import AppKit

struct PhraseStyle: Codable, Equatable {
    var range:NSRange
    var bold:Bool
    var italic:Bool
    var color:String?
}

extension Entry {
    func formattedLine(_ index:Int, text:String) -> Text {
        guard kind != .quran, underlines?.isEmpty == false || emphasis?.isEmpty == false else {return Text(verbatim:text)}
        let parts = content.split(whereSeparator:{$0.isNewline}).filter{!$0.trimmingCharacters(in:.whitespaces).isEmpty}
        guard parts.indices.contains(index) else {return Text(verbatim:text)}
        let line = NSRange(parts[index].startIndex..<parts[index].endIndex,in:content)
        let result = NSMutableAttributedString(string:text)
        for span in underlines ?? [] where span.valid(in:content.utf16.count) {
            let overlap = NSIntersectionRange(line,span)
            if overlap.length > 0 {
                result.addAttribute(.underlineStyle,value:NSUnderlineStyle.single.rawValue,
                                    range:NSRange(location:overlap.location-line.location,length:overlap.length))
            }
        }
        var output = AttributedString(result)
        for style in emphasis ?? [] where style.range.valid(in:content.utf16.count) {
            let hit = NSIntersectionRange(line,style.range)
            guard hit.length > 0,
                  let range = Range(NSRange(location:hit.location-line.location,length:hit.length),in:output) else {continue}
            var intent:InlinePresentationIntent = []
            if style.bold {intent.insert(.stronglyEmphasized)}
            if style.italic {intent.insert(.emphasized)}
            output[range].inlinePresentationIntent = intent
            if let color = style.color {output[range].foregroundColor = Color(suite:color)}
        }
        return Text(output)
    }
}

private extension NSRange {
    func valid(in count:Int)->Bool {location >= 0 && location <= count && length > 0 && length <= count-location}
}

final class PhraseView:NSTextView {
    func toggle(_ trait:NSFontTraitMask) {
        guard let storage = textStorage,selectedRange().length > 0 else {return}
        let manager = NSFontManager.shared
        var runs:[(NSRange,NSFont)] = []
        storage.enumerateAttribute(.font,in:selectedRange()) { value,range,_ in
            runs.append((range,value as? NSFont ?? .systemFont(ofSize:19)))
        }
        let remove = runs.allSatisfy{manager.traits(of:$0.1).contains(trait)}
        storage.beginEditing()
        for (range,font) in runs {
            let updated = remove ? manager.convert(font,toNotHaveTrait:trait) : manager.convert(font,toHaveTrait:trait)
            storage.addAttribute(.font,value:updated,range:range)
        }
        storage.endEditing()
        didChangeText()
    }
    func paint(_ color:Color?) {
        guard selectedRange().length > 0 else {return}
        textStorage?.addAttribute(.foregroundColor,value:color.map{NSColor($0)} ?? NSColor.textColor,range:selectedRange())
        didChangeText()
    }
    override func paste(_ sender:Any?) {pasteAsPlainText(sender)}
    override func underline(_ sender:Any?) {
        guard let storage = textStorage,selectedRange().length > 0 else {return}
        let range = selectedRange()
        var all = true
        storage.enumerateAttribute(.underlineStyle,in:range) { value,_,_ in
            if (value as? Int ?? 0) == 0 {all = false}
        }
        if all {storage.removeAttribute(.underlineStyle,range:range)}
        else {storage.addAttribute(.underlineStyle,value:NSUnderlineStyle.single.rawValue,range:range)}
        didChangeText()
    }
}

@MainActor final class PhraseSelection:ObservableObject {
    weak var view:PhraseView?
    @Published var ink = Color.red
    @Published var available = false
}

struct UnderlineEditor:NSViewRepresentable {
    @Binding var entry:Entry
    let selection:PhraseSelection
    final class Coordinator:NSObject,NSTextViewDelegate {
        var parent:UnderlineEditor
        init(_ parent:UnderlineEditor){self.parent = parent}
        func textDidChange(_ notification:Notification) {
            guard let view = notification.object as? PhraseView,let storage = view.textStorage else {return}
            var spans:[NSRange] = []
            storage.enumerateAttribute(.underlineStyle,in:NSRange(location:0,length:storage.length)){value,range,_ in
                if (value as? Int ?? 0) != 0 {spans.append(range)}
            }
            var styles:[PhraseStyle] = []
            storage.enumerateAttributes(in:NSRange(location:0,length:storage.length)) { attrs,range,_ in
                let traits = (attrs[.font] as? NSFont).map{NSFontManager.shared.traits(of:$0)} ?? []
                let bold = traits.contains(.boldFontMask), italic = traits.contains(.italicFontMask)
                var hex:String?
                if let color = attrs[.foregroundColor] as? NSColor, color != NSColor.textColor,
                   let rgb = color.usingColorSpace(.sRGB) {
                    hex = [rgb.redComponent,rgb.greenComponent,rgb.blueComponent].map{
                        String(format:"%02X",Int((min(1,max(0,$0))*255).rounded()))
                    }.joined()
                }
                if bold || italic || hex != nil {
                    styles.append(PhraseStyle(range:range,bold:bold,italic:italic,color:hex))
                }
            }
            var copy = parent.entry
            copy.emphasis = styles.isEmpty ? nil:styles
            copy.content = view.string
            copy.underlines = spans.isEmpty ? nil:spans
            parent.entry = copy
        }
        func textViewDidChangeSelection(_ notification:Notification) {
            let active = (notification.object as? PhraseView)?.selectedRange().length ?? 0
            let selection = parent.selection
            DispatchQueue.main.async {selection.available = active > 0}
        }
    }
    func makeCoordinator()->Coordinator {Coordinator(self)}
    func makeNSView(context:Context)->NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        let view = PhraseView(frame:scroll.contentView.bounds)
        view.isRichText = true
        view.importsGraphics = false
        view.allowsUndo = true
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textContainerInset = NSSize(width:6,height:6)
        view.font = .systemFont(ofSize:19)
        view.delegate = context.coordinator
        scroll.documentView = view
        selection.view = view
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context) {
        context.coordinator.parent = self
        guard let view = selection.view,let storage = view.textStorage,view.string != entry.content else {return}
        let value = NSMutableAttributedString(string:entry.content,attributes:[.font:NSFont.systemFont(ofSize:19),.foregroundColor:NSColor.textColor])
        for span in entry.underlines ?? [] where span.valid(in:value.length) {
            value.addAttribute(.underlineStyle,value:NSUnderlineStyle.single.rawValue,range:span)
        }
        for style in entry.emphasis ?? [] where style.range.valid(in:value.length) {
            var font = NSFont.systemFont(ofSize:19)
            if style.bold {font = NSFontManager.shared.convert(font,toHaveTrait:.boldFontMask)}
            if style.italic {font = NSFontManager.shared.convert(font,toHaveTrait:.italicFontMask)}
            value.addAttribute(.font,value:font,range:style.range)
            if let hex = style.color {value.addAttribute(.foregroundColor,value:NSColor(Color(suite:hex)),range:style.range)}
        }
        storage.setAttributedString(value)
    }
}
