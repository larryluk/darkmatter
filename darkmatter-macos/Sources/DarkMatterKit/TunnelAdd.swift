import Foundation

extension AppCore {
    public func addTunnel(hostId: String, rhost: String, rp: Int, lp: Int, lan: Bool, name: String = "") async {
        guard host(hostId) != nil, rp >= 1, rp <= 65535, lp >= 1, lp <= 65535 else {
            onEvent?(.tunnelAdded(ok: false, error: "映射参数无效"))
            return
        }
        let rh = rhost.trimmingCharacters(in: .whitespacesAndNewlines)
        if !DMValidation.isValidRemoteHost(rh) {
            let msg = "请输入有效的 IP 或域名，留空则为 127.0.0.1"
            toast(msg)
            onEvent?(.tunnelAdded(ok: false, error: msg))
            return
        }
        if tunnels.contains(where: { $0.lp == lp }) {
            let msg = "本地端口 " + String(lp) + " 已被占用"
            toast(msg)
            onEvent?(.tunnelAdded(ok: false, error: msg))
            return
        }
        let eff = DMValidation.effectiveRemoteHost(rh)
        if tunnels.contains(where: { $0.hostId == hostId && DMValidation.effectiveRemoteHost($0.rhost) == eff && $0.rp == rp }) {
            let msg = "远程端口 " + String(rp) + " 已有映射"
            toast(msg)
            onEvent?(.tunnelAdded(ok: false, error: msg))
            return
        }
        if !NetUtil.isLocalPortFree(port: lp, allowLan: lan) {
            let msg = "本地端口已被占用，请更换本地端口"
            toast(msg)
            onEvent?(.tunnelAdded(ok: false, error: msg))
            return
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = Tunnel(id: DMValidation.newId("t"), hostId: hostId, rp: rp, lp: lp, rhost: rh, lan: lan,
                       retryEnabled: settings.autoReconnect, name: cleanName)
        tunnels.append(t)
        persist()
        emitState()
        toast("隧道已开启，正在探测服务")
        onEvent?(.tunnelAdded(ok: true, error: nil))
        _ = await startTunnel(t.id, quiet: true)
    }
}
