import Foundation
import Security
import CryptoKit
import Network
import AppKit

typealias YMap = [String:Any]
extension Dictionary where Key == String, Value == Any {
    func obj(_ k:String) -> YMap { self[k] as? YMap ?? [:] }
    func str(_ k:String) -> String { self[k] as? String ?? "" }
    var rows:[YMap] { self["items"] as? [YMap] ?? [] }
}
enum GoogleLive {
    static let session = URLSession(configuration:.ephemeral)
    static func vault(_ id:String) -> YMap {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Machari YouTube OAuth",kSecAttrAccount as String:id]
    }
    static func save(_ id:String,_ data:YMap?) throws {
        var q = vault(id)
        guard let data else { let result = SecItemDelete(q as CFDictionary); guard result == errSecSuccess || result == errSecItemNotFound else { throw InputError("Suppression du trousseau impossible") };return }
        let bytes = try JSONSerialization.data(withJSONObject:data)
        let values = [kSecValueData as String:bytes]
        var status = SecItemUpdate(q as CFDictionary,values as CFDictionary)
        if status == errSecItemNotFound {
            q[kSecValueData as String] = bytes
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(q as CFDictionary,nil)
        }
        guard status == errSecSuccess else { throw InputError("Trousseau indisponible") }
    }
    static func load(_ id:String) throws -> YMap {
        var q = vault(id)
        q[kSecReturnData as String] = true
        var item:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item) == errSecSuccess,let d = item as? Data,
              let value = try JSONSerialization.jsonObject(with:d) as? YMap else { throw InputError("Reconnecte la chaîne Google.") }
        return value
    }
    static func query(_ fields:[String:String]) -> String {
        fields.map { $0.key+"="+($0.value.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? "") }.joined(separator:"&")
    }
    static func send(_ req:URLRequest) async throws -> YMap {
        let (data,reply) = try await session.data(for:req)
        let json = (try? JSONSerialization.jsonObject(with:data)) as? YMap ?? [:]
        let code = (reply as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
            let reason = (json.obj("error")["errors"] as? [YMap])?.first?.str("reason") ?? json.str("error")
            let msg = ["invalid_grant":"Autorisation expirée ou révoquée. Reconnecte la chaîne.",
                       "quotaExceeded":"Quota API épuisé.","liveStreamingNotEnabled":"Active le direct pour cette chaîne.",
                       "livePermissionBlocked":"Direct bloqué pour cette chaîne.","insufficientPermissions":"Autorisation insuffisante. Reconnecte le compte.",
                       "errorStreamInactive":"YouTube ne reçoit pas encore la vidéo.","invalidTransition":"Transition refusée dans cet état."]
            throw InputError(msg[reason] ?? "Google HTTP \(code) · \(reason)")
        }
        return json
    }
    static func exchange(_ credentials:YMap,_ params:[String:String]) async throws -> YMap {
        var r = URLRequest(url:URL(string:"https://oauth2.googleapis.com/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        r.httpBody = Data(query(params.merging(["client_id":credentials.str("client_id"),"client_secret":credentials.str("client_secret")]) { a,_ in a }).utf8)
        return try await send(r)
    }
    static let applicationAccount = "machari.desktop.oauth"
    static func desktopClient(_ id:String, _ secret:String) -> YMap? {
        let identifier = id.trimmingCharacters(in:.whitespacesAndNewlines)
        let value = secret.trimmingCharacters(in:.whitespacesAndNewlines)
        guard identifier.range(of:#"^[0-9]+-[A-Za-z0-9_-]+[.]apps[.]googleusercontent[.]com$"#, options:.regularExpression) != nil,
              !value.isEmpty else { return nil }
        return ["client_id":identifier,"client_secret":value]
    }
    static var bundledClient:YMap? {
        guard let url = Bundle.main.url(forResource:"GoogleDesktop",withExtension:"plist"),
              let data = try? Data(contentsOf:url),
              let fields = try? PropertyListDecoder().decode([String:String].self,from:data) else {return nil}
        return desktopClient(fields["client_id"] ?? "",fields["client_secret"] ?? "")
    }
    static func authorize(_ client:YMap) async throws -> YMap {
        let verifier = UUID().uuidString+UUID().uuidString
        let challenge = Data(SHA256.hash(data:Data(verifier.utf8))).base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
        let state = UUID().uuidString
        let config = NWParameters.tcp
        config.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
        let listener = try NWListener(using:config)
        let queue = DispatchQueue(label:"machari.oauth")
        let (code,redirect):(String,String) = try await withCheckedThrowingContinuation { continuation in
            var finished = false
            func finish(_ result:Result<(String,String),Error>) {
                guard !finished else { return }
                finished = true;listener.cancel();listener.newConnectionHandler = nil;listener.stateUpdateHandler = nil
                continuation.resume(with:result)
            }
            func callback() -> String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/" }
            listener.stateUpdateHandler = { status in
                if case .failed(let e) = status { finish(.failure(e)) }
                if case .ready = status {
                    let args = ["client_id":client.str("client_id"),"redirect_uri":callback(),"response_type":"code","scope":"https://www.googleapis.com/auth/youtube","access_type":"offline","prompt":"consent select_account","state":state,"code_challenge":challenge,"code_challenge_method":"S256"]
                    let link = URL(string:"https://accounts.google.com/o/oauth2/v2/auth?"+query(args))!
                    DispatchQueue.main.async { NSWorkspace.shared.open(link) }
                }
            }
            listener.newConnectionHandler = { conn in
                conn.start(queue:queue)
                conn.receive(minimumIncompleteLength:1,maximumLength:16384) { data,_,_,_ in
                    guard let data,let path = String(decoding:data,as:UTF8.self).split(separator:" ").dropFirst().first,
                          let args = URLComponents(string:String(path))?.queryItems,
                          args.first(where:{$0.name=="state"})?.value == state else { conn.cancel();return }
                    let code = args.first(where:{$0.name=="code"})?.value
                    conn.send(content:Data("HTTP/1.1 200 OK\r\nCache-Control: no-store\r\nConnection: close\r\n\r\nRetournez dans Machari Broadcast.".utf8),completion:.contentProcessed { _ in conn.cancel() })
                    if let code { finish(.success((code,callback()))) } else { finish(.failure(InputError("Connexion annulée"))) }
                }
            }
            listener.start(queue:queue)
            queue.asyncAfter(deadline:.now()+240) { finish(.failure(InputError("Autorisation expirée"))) }
        }
        let result = try await exchange(client,["grant_type":"authorization_code","code":code,"code_verifier":verifier,"redirect_uri":redirect])
        guard !result.str("refresh_token").isEmpty else { throw InputError("Autorisation hors ligne manquante") }
        return ["client_id":client.str("client_id"),"client_secret":client.str("client_secret"),"refresh_token":result.str("refresh_token"),"access_token":result.str("access_token")]
    }
    static func api(_ token:String,_ path:String,_ query:[String:String],_ method:String = "GET",_ body:YMap? = nil,photo:Data? = nil) async throws -> YMap {
        let base = photo == nil ? "https://www.googleapis.com/youtube/v3/" : "https://www.googleapis.com/upload/youtube/v3/"
        var r = URLRequest(url:URL(string:base+path+"?"+self.query(query))!,timeoutInterval:25)
        r.httpMethod = method
        r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject:body);r.setValue("application/json",forHTTPHeaderField:"Content-Type") }
        if let photo { r.httpBody = photo;r.setValue(photo.first == 137 ? "image/png":"image/jpeg",forHTTPHeaderField:"Content-Type") }
        return try await send(r)
    }
}
