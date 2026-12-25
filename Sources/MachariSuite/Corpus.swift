import Foundation
import CoreText
import CryptoKit

public struct Chapter:Identifiable {
    public let id:Int
    public let name:String
    public let lines:[String]
}

public final class Corpus:NSObject,XMLParserDelegate {
    public static let shared = Corpus()
    public private(set) var chapters = [Chapter]()
    public private(set) var fontReady = false
    private var metadata = [(Int,String,Int)]()
    static var assets:URL {
        if let folder = Bundle.main.url(forResource:"Assets",withExtension:nil) {return folder}
        return Bundle.module.resourceURL!.appendingPathComponent("Assets")
    }
    private override init(){
        super.init()
        let folder = Self.assets
        let font = folder.appendingPathComponent("AmiriQuran-Regular.ttf")
        CTFontManagerRegisterFontsForURL(font as CFURL,.process,nil)
        fontReady = (CTFontCopyFamilyName(CTFontCreateWithName("AmiriQuran-Regular" as CFString,48,nil)) as String).contains("Amiri")
        func verified(_ file:String,_ hash:String)->Data? {
            guard let data = try? Data(contentsOf:folder.appendingPathComponent(file)),
                  SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined()==hash else {return nil}
            return data
        }
        guard let xml = verified("quran-data.xml","8867c1d88191472adec9db694b3cd9f135b1a2ef580574d32cf888dcb22c5c7a"),
              let data = verified("uthmani.txt","7f30c647331a61100ebf24a80507dc0fcdd9f2df97f1312b5b2dfcb982a7f326"),
              let source = String(data:data,encoding:.utf8) else {return}
        let parser = XMLParser(data:xml)
        parser.delegate = self
        guard parser.parse(),metadata.count==114 else {return}
        let rows = source.split(whereSeparator:{$0.isNewline}).filter{$0.first != "#"}
        guard rows.count==6236 else {return}
        var index = 0, result = [Chapter]()
        for (number,name,count) in metadata {
            var lines = [String]()
            guard number==result.count+1,count>0,index+count<=rows.count else {return}
            for i in 1...count {
                let fields = rows[index].split(separator:"|",maxSplits:2)
                guard fields.count==3,Int(fields[0])==number,Int(fields[1])==i else {return}
                lines.append(String(fields[2]))
                index += 1
            }
            result.append(Chapter(id:number,name:name,lines:lines))
        }
        if index==rows.count {chapters = result}
    }
    public func parser(_ parser:XMLParser,didStartElement elementName:String,namespaceURI:String?,qualifiedName:String?,attributes a:[String:String]) {
        if elementName=="sura",let number = Int(a["index"] ?? ""),let count = Int(a["ayas"] ?? ""),let name = a["name"],let latin = a["tname"] {
            metadata.append((number,"\(number) · \(latin) · \(name)",count))
        }
    }
}
