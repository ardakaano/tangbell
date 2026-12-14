import Foundation
import Network

final class BridgeServer {
    static let port: UInt16 = 8779
    static let host = "127.0.0.1:8779"

    enum Status {
        case stopped
        case starting
        case running
        case failed(String)

        var isRunning: Bool {
            if case .running = self { return true }
            return false
        }

        var summary: String {
            switch self {
            case .stopped: return L("Bridge stopped")
            case .starting: return L("Bridge starting…")
            case .running: return "127.0.0.1:8779 dinleniyor"
            case .failed(let message): return String(format: L("Bridge could not start: %@"), message)
            }
        }
    }

    private let store: StatusStore
    private let queue = DispatchQueue(label: "com.ardakaano.tangbell.bridge")
    private var listener: NWListener?
    private var currentStatus: Status = .stopped
    var onStatusChange: ((Status) -> Void)?

    init(store: StatusStore) {
        self.store = store
    }

    var status: Status { currentStatus }

    func start() {
        stop()
        setStatus(.starting)
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            parameters.requiredLocalEndpoint = .hostPort(
                host: .ipv4(.loopback),
                port: NWEndpoint.Port(rawValue: Self.port)!
            )
            let listener = try NWListener(using: parameters)
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.setStatus(.running)
                case .failed(let error):
                    self.setStatus(.failed(Self.describe(error)))
                    self.listener?.cancel()
                    self.listener = nil
                case .cancelled:
                    if !self.currentStatus.isRunning {
                        self.setStatus(.stopped)
                    }
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else {
                    connection.cancel()
                    return
                }
                HTTPConnection(connection: connection, queue: self.queue, store: self.store).start()
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            setStatus(.failed(Self.describe(error)))
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        setStatus(.stopped)
    }

    private func setStatus(_ status: Status) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.currentStatus = status
            self.onStatusChange?(status)
        }
    }

    private static func describe(_ error: Error) -> String {
        if let networkError = error as? NWError,
           case .posix(let code) = networkError,
           code == .EADDRINUSE {
            return L("Port 8779 is in use")
        }
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(EADDRINUSE) {
            return L("Port 8779 is in use")
        }
        return nsError.localizedDescription
    }
}

private final class HTTPConnection {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let store: StatusStore

    private var buffer = Data()
    private var head: RequestHead?
    private var finished = false
    private var timeout: DispatchWorkItem?
    private var keepAlive: HTTPConnection?

    private struct RequestHead {
        let method: String
        let path: String
        let headers: [String: String]
        let bodyStart: Int
        let contentLength: Int
    }

    init(connection: NWConnection, queue: DispatchQueue, store: StatusStore) {
        self.connection = connection
        self.queue = queue
        self.store = store
    }

    func start() {
        keepAlive = self
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.finished = true
                self?.timeout?.cancel()
                self?.keepAlive = nil
            default:
                break
            }
        }
        connection.start(queue: queue)
        let work = DispatchWorkItem { [weak self] in
            self?.respond(status: "408 Request Timeout", error: "request timed out")
        }
        timeout = work
        queue.asyncAfter(deadline: .now() + 3, execute: work)
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, !self.finished else { return }
            if let data, !data.isEmpty { self.buffer.append(data) }
            if self.buffer.count > 600 * 1024 {
                self.respond(status: "413 Payload Too Large", error: "request body too large")
                return
            }
            if self.head == nil {
                guard let head = self.parseHead() else {
                    if isComplete || error != nil {
                        self.respond(status: "400 Bad Request", error: "invalid request")
                    } else {
                        self.receive()
                    }
                    return
                }
                self.head = head
            }
            self.advance()
        }
    }

    private func advance() {
        guard let head else { return }
        if head.method == "GET" {
            handleGet(head)
            return
        }
        if head.method == "POST" {
            let available = buffer.count - head.bodyStart
            if available < head.contentLength {
                if head.contentLength == 0 {
                    handlePost(head, body: Data())
                } else {
                    receive()
                }
                return
            }
            let start = buffer.index(buffer.startIndex, offsetBy: head.bodyStart)
            let end = buffer.index(start, offsetBy: head.contentLength)
            let body = buffer[start..<end]
            handlePost(head, body: Data(body))
            return
        }
        respond(status: "405 Method Not Allowed", error: "only GET and POST are supported")
    }

    private func parseHead() -> RequestHead? {
        guard let range = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        guard let text = String(data: buffer[buffer.startIndex..<range.lowerBound], encoding: .utf8) else {
            respond(status: "400 Bad Request", error: "could not read headers")
            return nil
        }
        let lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }

        let length = Int(headers["content-length"] ?? "0") ?? 0
        return RequestHead(
            method: String(parts[0]).uppercased(),
            path: String(parts[1]),
            headers: headers,
            bodyStart: range.upperBound,
            contentLength: length
        )
    }

    private func handleGet(_ head: RequestHead) {
        guard validate(head) else { return }
        guard head.path == "/state" else {
            respond(status: "404 Not Found", error: "bilinmeyen yol")
            return
        }
        sendJSON(status: "200 OK", body: store.snapshotData())
    }

    private func handlePost(_ head: RequestHead, body: Data) {
        guard validate(head) else { return }
        guard head.path == "/status" else {
            respond(status: "404 Not Found", error: "bilinmeyen yol")
            return
        }
        let contentType = (head.headers["content-type"] ?? "").split(separator: ";").first?
            .trimmingCharacters(in: .whitespaces).lowercased()
        guard contentType == "application/json" else {
            respond(status: "415 Unsupported Media Type", error: "Content-Type must be application/json")
            return
        }
        guard head.contentLength > 0, head.contentLength <= 524_288 else {
            respond(status: "400 Bad Request", error: "invalid body size")
            return
        }
        guard store.ingest(data: body) else {
            respond(status: "400 Bad Request", error: "invalid status payload")
            return
        }
        sendJSON(status: "200 OK", body: Data("{}".utf8))
    }

    private func validate(_ head: RequestHead) -> Bool {
        guard head.headers["host"] == BridgeServer.host else {
            respond(status: "403 Forbidden", error: "host could not be verified")
            return false
        }
        if let origin = head.headers["origin"], !origin.isEmpty {
            respond(status: "403 Forbidden", error: "browser request rejected")
            return false
        }
        return true
    }

    private func sendJSON(status: String, body: Data) {
        guard !finished else { return }
        finished = true
        timeout?.cancel()
        var response = Data()
        response.append(Data("HTTP/1.1 \(status)\r\n".utf8))
        response.append(Data("Content-Type: application/json; charset=utf-8\r\n".utf8))
        response.append(Data("Content-Length: \(body.count)\r\n".utf8))
        response.append(Data("Cache-Control: no-store\r\n".utf8))
        response.append(Data("Connection: close\r\n\r\n".utf8))
        response.append(body)
        connection.send(content: response, completion: .contentProcessed { [weak self] _ in
            self?.connection.cancel()
            self?.keepAlive = nil
        })
    }

    private func respond(status: String, error: String) {
        guard !finished else { return }
        let payload = ["error": error]
        let body = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        sendJSON(status: status, body: body)
    }
}
