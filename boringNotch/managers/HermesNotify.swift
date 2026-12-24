//
//  HermesNotify.swift
//  boringNotch
//
//  Localhost bridge that lets Hermes Agent (or any local caller) push a
//  notification into the notch.
//
//  Endpoints (127.0.0.1:<hermesNotifyPort>, default 8787):
//    GET  /status
//    GET  /notify?title=...&body=...&subtitle=...&duration=...
//    POST /notify            JSON body: {"title": "...", "body": "...", "subtitle": "...", "duration": 8}
//    GET  /caffeine?state=on|off|toggle
//

import Combine
import Defaults
import Foundation
import Network

struct HermesNotification: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String?
    let body: String?
    let receivedAt: Date
}

@MainActor
final class HermesNotifyManager: ObservableObject {
    static let shared = HermesNotifyManager()

    @Published private(set) var active: HermesNotification?

    private let defaultDuration: TimeInterval = 10
    private var dismissTask: Task<Void, Never>?
    private var isUserPresent = false

    private init() {}

    func show(title: String, body: String? = nil, subtitle: String? = nil, duration: TimeInterval? = nil) {
        let notification = HermesNotification(
            id: UUID().uuidString,
            title: title,
            subtitle: subtitle,
            body: body,
            receivedAt: Date()
        )
        dismissTask?.cancel()
        active = notification
        NSLog("HermesNotifyManager: show '%@' duration=%.1f", title, duration ?? defaultDuration)
        scheduleDismiss(for: notification.id, after: duration ?? defaultDuration)
    }

    func holdActive() {
        isUserPresent = true
        dismissTask?.cancel()
        dismissTask = nil
    }

    func resumeDismiss(after delay: TimeInterval = 2) {
        isUserPresent = false
        guard let notification = active else { return }
        scheduleDismiss(for: notification.id, after: delay)
    }

    func dismissActive(token: String? = nil) {
        guard token == nil || active?.id == token else { return }
        dismissTask?.cancel()
        dismissTask = nil
        if active != nil {
            NSLog("HermesNotifyManager: dismiss %@", token ?? "active")
        }
        active = nil
    }

    private func scheduleDismiss(for token: String, after delay: TimeInterval) {
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.dismissActive(token: token)
        }
    }
}

final class HermesNotifyServer {
    static let shared = HermesNotifyServer()

    private let queue = DispatchQueue(label: "theboringteam.boringnotch.hermes-notify")
    private var listener: NWListener?

    private init() {}

    /// Starts or stops the listener depending on the persisted setting.
    func applyEnabledState() {
        if Defaults[.hermesNotifyEnabled] {
            start()
        } else {
            stop()
        }
    }

    func start() {
        guard listener == nil else { return }
        let rawPort = Defaults[.hermesNotifyPort]
        guard rawPort > 0, let port = NWEndpoint.Port(rawValue: UInt16(clamping: rawPort)) else { return }
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    NSLog("HermesNotifyServer listening on 127.0.0.1:%d", Int(port.rawValue))
                case .failed(let error):
                    NSLog("HermesNotifyServer failed: %@", String(describing: error))
                default:
                    break
                }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            NSLog("HermesNotifyServer error: %@", String(describing: error))
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - Connection handling

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }
            var buffer = buffer
            if let data {
                buffer.append(data)
            }
            if let request = HermesHTTPRequest.parse(from: buffer) {
                self.respond(to: connection, request: request)
            } else if isComplete || buffer.count > 256 * 1024 {
                connection.cancel()
            } else {
                self.receive(connection, buffer: buffer)
            }
        }
    }

    private func respond(to connection: NWConnection, request: HermesHTTPRequest) {
        switch (request.method, request.path) {
        case ("GET", "/status"):
            Task { @MainActor in
                let status: [String: Any] = [
                    "ok": true,
                    "app": "BoringNotch",
                    "version": appVersion,
                    "endpoints": ["/notify", "/caffeine", "/status"],
                    "hermesActive": HermesNotifyManager.shared.active != nil,
                    "caffeine": CaffeineManager.shared.isActive,
                    "deepSeek": DeepSeekBalanceManager.shared.shortText ?? "",
                ]
                self.send(connection, status: 200, json: status)
            }

        case ("POST", "/notify"), ("GET", "/notify"):
            guard let params = notificationParameters(from: request) else {
                send(connection, status: 400, json: ["ok": false, "error": "title is required"])
                return
            }
            let title = params.title
            let subtitle = params.subtitle
            let body = params.body
            let duration = params.duration
            Task { @MainActor in
                HermesNotifyManager.shared.show(title: title, body: body, subtitle: subtitle, duration: duration)
            }
            send(connection, status: 200, json: ["ok": true])

        case ("POST", "/caffeine"), ("GET", "/caffeine"):
            let state = request.query["state"]?.lowercased() ?? "toggle"
            Task { @MainActor in
                switch state {
                case "on", "true", "1":
                    CaffeineManager.shared.set(true)
                case "off", "false", "0":
                    CaffeineManager.shared.set(false)
                default:
                    CaffeineManager.shared.toggle()
                }
            }
            send(connection, status: 200, json: ["ok": true])

        default:
            send(connection, status: 404, json: ["ok": false, "error": "not found"])
        }
    }

    private struct NotificationParams {
        let title: String
        let subtitle: String?
        let body: String?
        let duration: TimeInterval?
    }

    private func notificationParameters(from request: HermesHTTPRequest) -> NotificationParams? {
        var title = request.query["title"]
        var subtitle = request.query["subtitle"]
        var body = request.query["body"] ?? request.query["message"]
        var duration = request.query["duration"].flatMap { Double($0) }

        if request.method == "POST",
           let object = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] {
            if let value = object["title"] as? String { title = value }
            if let value = object["subtitle"] as? String { subtitle = value }
            if let value = object["body"] as? String { body = value }
            if let value = object["message"] as? String, body == nil { body = value }
            if let value = object["duration"] as? Double { duration = value }
            if let value = object["duration"] as? Int { duration = Double(value) }
        }

        let trimmedTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty {
            let trimmedBody = (body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedBody.isEmpty else { return nil }
            return NotificationParams(title: "Hermes", subtitle: subtitle, body: body, duration: duration)
        }
        return NotificationParams(title: trimmedTitle, subtitle: subtitle, body: body, duration: duration)
    }

    private func send(_ connection: NWConnection, status: Int, json: [String: Any]) {
        let bodyData = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 400: reason = "Bad Request"
        case 404: reason = "Not Found"
        default: reason = "Error"
        }
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: application/json\r\n"
        head += "Content-Length: \(bodyData.count)\r\n"
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(bodyData)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

struct HermesHTTPRequest {
    let method: String
    let path: String
    let query: [String: String]
    let headers: [String: String]
    let body: Data

    static func parse(from data: Data) -> HermesHTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let separatorRange = data.range(of: separator) else { return nil }
        let headerData = Data(data[..<separatorRange.lowerBound])
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }

        var lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        lines.removeFirst()

        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let target = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = separatorRange.upperBound
        let available = data.count - bodyStart
        guard available >= contentLength else { return nil }
        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))

        var path = target
        var query: [String: String] = [:]
        if let queryIndex = target.firstIndex(of: "?") {
            path = String(target[..<queryIndex])
            let queryString = String(target[target.index(after: queryIndex)...])
            for pair in queryString.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 {
                    query[kv[0]] = kv[1].removingPercentEncoding ?? kv[1]
                } else if kv.count == 1 {
                    query[kv[0]] = ""
                }
            }
        }

        return HermesHTTPRequest(method: method, path: path, query: query, headers: headers, body: body)
    }
}
