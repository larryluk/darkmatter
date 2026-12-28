import Foundation

extension SSHService {
    public func forwardSpec(tunnel: Tunnel) -> String {
        let bind = tunnel.lan ? "0.0.0.0" : "127.0.0.1"
        let rhost = DMValidation.effectiveRemoteHost(tunnel.rhost)
        return bind + ":" + String(tunnel.lp) + ":" + rhost + ":" + String(tunnel.rp)
    }

    public func addForward(host: Host, tunnel: Tunnel, socketPath: String) async -> Result<Void, SSHError> {
        if !NetUtil.isLocalPortFree(port: tunnel.lp, allowLan: tunnel.lan) {
            return .failure(.portInUse)
        }
        let spec = forwardSpec(tunnel: tunnel)
        let r = await ProcessRunner.run(
            executable: "/usr/bin/ssh",
            args: ["-S", socketPath, "-O", "forward", "-L", spec, "-o", "BatchMode=yes", "-o", "LogLevel=ERROR", "-p", String(host.port), host.user + "@" + host.addr],
            timeout: 12
        )
        if r.status != 0 {
            let err = (r.stderr + r.stdout).lowercased()
            if err.contains("address already in use") || err.contains("cannot listen to port") {
                return .failure(.portInUse)
            }
            if err.contains("control socket") || err.contains("mux") || err.contains("not responding") || err.contains("connection refused") {
                return .failure(.other("SSH 连接已断开，请重试"))
            }
            return .failure(.other("隧道启动失败，请重试"))
        }
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            if NetUtil.tcpCheck(host: "127.0.0.1", port: tunnel.lp, timeout: 0.2) == .ok {
                return .success(())
            }
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
        cancelForward(host: host, tunnel: tunnel, socketPath: socketPath)
        return .failure(.other("隧道启动超时，请重试"))
    }

    public func cancelForward(host: Host, tunnel: Tunnel, socketPath: String) {
        let spec = forwardSpec(tunnel: tunnel)
        _ = ProcessRunner.runSync(
            executable: "/usr/bin/ssh",
            args: ["-S", socketPath, "-O", "cancel", "-L", spec, "-o", "BatchMode=yes", "-o", "LogLevel=ERROR", "-p", String(host.port), host.user + "@" + host.addr],
            timeout: 3
        )
    }
}
