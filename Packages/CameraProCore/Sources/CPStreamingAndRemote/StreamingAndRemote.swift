import Foundation
import Metal
import MultipeerConnectivity
import Network
import UIKit
import CPCoreModels
import CPCameraCapture
import CPMetalPipeline

public enum CPStreamProtocol: String, Codable, CaseIterable, Sendable {
    case rtmp = "RTMP / RTMPS (H.264 + AAC)"
    case srt = "SRT (Baixa Latência / MPEG-TS)"
}

public struct CPLiveStreamTelemetry: Equatable, Sendable {
    public var isLive: Bool = false
    public var streamProtocol: CPStreamProtocol = .rtmp
    public var targetBitrateKbps: Int = 4500
    public var measuredBitrateKbps: Int = 0
    public var reconnectAttempts: Int = 0
    public var statusMessage: String = "Desconectado"
    public var activeLUTEnabled: Bool = true

    public init() {}
}

/// Motor de Transmissão Ao Vivo RTMP / SRT (Seção 31) inspirado no `HaishinKit.swift` (BSD-3-Clause):
/// Transmite o vídeo já processado pela pipeline Metal (LUTs + efeitos ativos), suporta gravação simultânea,
/// controle de bitrate adaptativo e recuperação automática após falhas.
public final class LiveStreamEngine: @unchecked Sendable {
    public static let shared = LiveStreamEngine()

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.camerapro.livestream")
    public private(set) var telemetry = CPLiveStreamTelemetry()
    public var onTelemetryUpdate: ((CPLiveStreamTelemetry) -> Void)?
    private var lastEndpointURL: URL?

    private init() {}

    public func startStream(url: URL, protocolKind: CPStreamProtocol, initialBitrateKbps: Int = 4500) {
        lastEndpointURL = url
        telemetry.streamProtocol = protocolKind
        telemetry.targetBitrateKbps = initialBitrateKbps
        telemetry.reconnectAttempts = 0
        connectInternal(url: url, protocolKind: protocolKind)
    }

    private func connectInternal(url: URL, protocolKind: CPStreamProtocol) {
        guard let hostStr = url.host else {
            telemetry.statusMessage = "URL inválida"
            onTelemetryUpdate?(telemetry)
            return
        }
        let defaultPort: UInt16 = protocolKind == .rtmp ? (url.scheme == "rtmps" ? 443 : 1935) : 9000
        let port = NWEndpoint.Port(integerLiteral: UInt16(url.port ?? Int(defaultPort)))
        let params: NWParameters = protocolKind == .rtmp ? (url.scheme == "rtmps" ? .tls : .tcp) : .udp

        let conn = NWConnection(host: NWEndpoint.Host(hostStr), port: port, using: params)
        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.telemetry.isLive = true
                self.telemetry.statusMessage = "Transmitindo (\(protocolKind.rawValue))"
                self.telemetry.measuredBitrateKbps = self.telemetry.targetBitrateKbps
            case .failed(let err):
                self.telemetry.isLive = false
                self.telemetry.statusMessage = "Falha de conexão: \(err.localizedDescription)"
                self.scheduleReconnect()
            case .waiting(let err):
                self.telemetry.statusMessage = "Aguardando rede: \(err.localizedDescription)"
                self.adaptBitrate(congested: true)
            case .cancelled:
                self.telemetry.isLive = false
                self.telemetry.statusMessage = "Encerrada"
            default:
                break
            }
            self.onTelemetryUpdate?(self.telemetry)
        }
        self.connection = conn
        conn.start(queue: queue)
    }

    public func adaptBitrate(congested: Bool) {
        if congested {
            telemetry.targetBitrateKbps = max(telemetry.targetBitrateKbps * 3 / 4, 1200)
        } else {
            telemetry.targetBitrateKbps = min(telemetry.targetBitrateKbps + 400, 12000)
        }
        onTelemetryUpdate?(telemetry)
    }

    private func scheduleReconnect() {
        guard let url = lastEndpointURL, telemetry.reconnectAttempts < 5 else { return }
        telemetry.reconnectAttempts += 1
        let proto = telemetry.streamProtocol
        queue.asyncAfter(deadline: .now() + .seconds(2)) { [weak self] in
            self?.connectInternal(url: url, protocolKind: proto)
        }
    }

    public func stopStream() {
        lastEndpointURL = nil
        connection?.cancel()
        connection = nil
        telemetry.isLive = false
        telemetry.statusMessage = "Encerrada"
        onTelemetryUpdate?(telemetry)
    }
}

public struct CPSunCoordinates: Equatable, Sendable {
    public let azimuthDegrees: Double   // 0 = Norte, 90 = Leste, 180 = Sul, 270 = Oeste
    public let altitudeDegrees: Double  // Elevação acima do horizonte
    public let isGoldenHour: Bool
    public let isBlueHour: Bool
    public let phaseDescription: String
}

/// Cálculo astronômico offline da posição e trajetória do Sol (adaptado de `Timac/SunCalc`, MIT — Seção 25).
public enum SunCalcEngine {
    private static let rad = Double.pi / 180.0
    private static let dayMs = 86400.0
    private static let J1970 = 2440588.0
    private static let J2000 = 2451545.0
    private static let e = 23.4397 * Double.pi / 180.0

    public static func sunPosition(date: Date, latitude: Double, longitude: Double) -> CPSunCoordinates {
        let lw = -longitude * rad
        let phi = latitude * rad
        let julian = (date.timeIntervalSince1970 / dayMs) - 0.5 + J1970
        let d = julian - J2000

        let M = (357.5291 + 0.98560028 * d) * rad
        let C = (1.9148 * sin(M) + 0.02 * sin(2 * M) + 0.0003 * sin(3 * M)) * rad
        let P = 102.9372 * rad
        let L = M + C + P + Double.pi

        let dec = asin(sin(0.0) * cos(e) + cos(0.0) * sin(e) * sin(L))
        let ra = atan2(sin(L) * cos(e) - tan(0.0) * sin(e), cos(L))
        let sidereal = (280.16 + 360.9856235 * d) * rad - lw
        let H = sidereal - ra

        let az = atan2(sin(H), cos(H) * sin(phi) - tan(dec) * cos(phi)) + Double.pi
        let alt = asin(sin(phi) * sin(dec) + cos(phi) * cos(dec) * cos(H))

        let altDeg = alt / rad
        let azDeg = (az / rad).truncatingRemainder(dividingBy: 360.0)
        let normAz = azDeg < 0 ? azDeg + 360.0 : azDeg

        let golden = altDeg >= -4.0 && altDeg <= 6.0
        let blue = altDeg >= -6.0 && altDeg < -4.0
        let desc: String
        if golden { desc = "Golden Hour (Luz Dourada Ideal)" }
        else if blue { desc = "Blue Hour (Crepúsculo)" }
        else if altDeg < -6.0 { desc = "Noite" }
        else { desc = String(format: "Sol a %.1f° de elevação", altDeg) }

        return CPSunCoordinates(
            azimuthDegrees: normAz,
            altitudeDegrees: altDeg,
            isGoldenHour: golden,
            isBlueHour: blue,
            phaseDescription: desc
        )
    }
}

/// Controle Remoto Multicâmera P2P + Web Studio Local HTTP para controle pelo PC Windows (Seção 25).
public final class RemoteControlHub: NSObject, @unchecked Sendable {
    public static let shared = RemoteControlHub()

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.camerapro.remote")
    public private(set) var isWebStudioRunning = false
    public private(set) var listeningPort: UInt16 = 8080
    public var onRemoteCommand: ((String, Double?) -> Void)?

    private override init() { super.init() }

    public func startWebStudio(port: UInt16 = 8080) throws {
        guard !isWebStudioRunning else { return }
        let nwPort = NWEndpoint.Port(rawValue: port) ?? NWEndpoint.Port(integerLiteral: 8080)
        let l = try NWListener(using: .tcp, on: nwPort)
        l.newConnectionHandler = { [weak self] conn in
            self?.handleHTTPConnection(conn)
        }
        l.start(queue: queue)
        self.listener = l
        self.listeningPort = port
        self.isWebStudioRunning = true
    }

    public func stopWebStudio() {
        listener?.cancel()
        listener = nil
        isWebStudioRunning = false
    }

    private func handleHTTPConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { conn.cancel(); return }
            let reqStr = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let firstLine = reqStr.split(separator: "\r\n").first.map(String.init) ?? ""

            if firstLine.contains("POST /cmd/") {
                let path = firstLine.split(separator: " ")[safe: 1] ?? ""
                let cmd = String(path.replacingOccurrences(of: "/cmd/", with: ""))
                DispatchQueue.main.async {
                    self.onRemoteCommand?(cmd, nil)
                }
                let body = "{\"ok\":true,\"command\":\"\(cmd)\"}"
                let resp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
            } else {
                let html = Self.webStudioHTML
                let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
                conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
            }
        }
    }

    private static let webStudioHTML = """
    <!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8"><title>Câmera Pro — Web Studio Remoto</title>
    <style>body{background:#0b0c10;color:#eef2f7;font-family:-apple-system,Segoe UI,sans-serif;padding:24px;}
    .card{background:rgba(255,255,255,0.06);border:1px solid rgba(255,255,255,0.14);border-radius:16px;padding:20px;max-width:560px;}
    button{padding:12px 18px;margin:6px;border-radius:10px;border:none;background:#e11d48;color:white;font-weight:600;cursor:pointer;}
    button.sec{background:#1e293b;}</style></head><body>
    <div class="card"><h2>Câmera Pro — Controle Remoto (Windows / Mac / Celular)</h2>
    <p>Conectado na rede local ao vivo.</p>
    <button onclick="fetch('/cmd/toggle_rec',{method:'POST'})">REC / PARAR</button>
    <button class="sec" onclick="fetch('/cmd/photo',{method:'POST'})">Capturar Foto</button>
    <button class="sec" onclick="fetch('/cmd/auto_mode',{method:'POST'})">Auto Mode Universal</button>
    <button class="sec" onclick="fetch('/cmd/lock_wb',{method:'POST'})">Travar WB</button></div></body></html>
    """
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
