import Foundation
import Darwin
import CryptoKit

public enum TCPStatus {
    case ok, dnsFailure, refused, timeout, other
}

public enum NetUtil {
    public static func tcpCheck(host: String, port: Int, timeout: TimeInterval = 5) -> TCPStatus {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        let rc = getaddrinfo(host, String(port), &hints, &res)
        if rc != 0 { return .dnsFailure }
        defer { freeaddrinfo(res) }
        var anyTimeout = false
        var ptr = res
        while let ai = ptr {
            let fd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
            if fd >= 0 {
                let flags = fcntl(fd, F_GETFL, 0)
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
                let rc2 = connect(fd, ai.pointee.ai_addr, ai.pointee.ai_addrlen)
                if rc2 == 0 {
                    close(fd)
                    return .ok
                }
                let e = errno
                if e == EINPROGRESS {
                    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    let ms = Int32(max(1, min(timeout, 30) * 1000))
                    let pr = poll(&pfd, 1, ms)
                    if pr > 0 {
                        var soError: Int32 = 0
                        var len = socklen_t(MemoryLayout<Int32>.size)
                        getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &len)
                        if soError == 0 {
                            close(fd)
                            return .ok
                        }
                        if soError == ECONNREFUSED {
                            close(fd)
                            return .refused
                        }
                        if soError == ETIMEDOUT { anyTimeout = true }
                    } else if pr == 0 {
                        anyTimeout = true
                    }
                } else if e == ECONNREFUSED {
                    close(fd)
                    return .refused
                }
                close(fd)
            }
            ptr = ai.pointee.ai_next
        }
        return anyTimeout ? .timeout : .refused
    }

    public static func isLocalPortFree(port: Int, allowLan: Bool) -> Bool {
        if case .ok = tcpCheck(host: "127.0.0.1", port: port, timeout: 0.25) { return false }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        addr.sin_addr = in_addr(s_addr: allowLan ? INADDR_ANY : inet_addr("127.0.0.1"))
        let rc = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
                bind(fd, sp, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return rc == 0
    }

    public static func lanIPAddress() -> String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "127.0.0.1" }
        defer { freeifaddrs(ifaddr) }
        var fallback = "127.0.0.1"
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let flags = Int32(cur.pointee.ifa_flags)
            let addr = cur.pointee.ifa_addr
            if let addr, addr.pointee.sa_family == UInt8(AF_INET), (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    let name = String(cString: cur.pointee.ifa_name)
                    if name == "en0" || name == "en1" || name == "en2" { return ip }
                    if fallback == "127.0.0.1" { fallback = ip }
                }
            }
            p = cur.pointee.ifa_next
        }
        return fallback
    }

    public static func sha256Fingerprint(keyDataBase64: String) -> String? {
        guard let data = Data(base64Encoded: keyDataBase64) else { return nil }
        let digest = SHA256.hash(data: data)
        let b64 = Data(digest).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return "SHA256:" + b64
    }
}
