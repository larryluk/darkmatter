import Foundation

extension AppCore {
    /// 添加内网网页服务：校验 + 直接 HTTP(S) 探测，只有探测到网页服务才保存。
    /// 内网条目不保存凭据、不建立 SSH 连接、不做端口转发、不参与心跳/重连。
    public func addIntranet(host rawHost: String, port: Int, name rawName: String = "") async {
        let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if host.isEmpty {
            emitIntranetFailure("请填写远程主机 IP")
            return
        }
        let hasIllegal = host.contains("://") || host.contains("/") || host.contains(":") ||
            host.contains(where: { $0.isWhitespace })
        if hasIllegal || !DMValidation.isValidRemoteHost(host) {
            emitIntranetFailure("请输入有效的 IP 或域名")
            return
        }
        guard port >= 1, port <= 65535 else {
            emitIntranetFailure("端口需为 1 到 65535 之间的整数")
            return
        }
        let lower = host.lowercased()
        if intranet.contains(where: { $0.host.lowercased() == lower && $0.port == port }) {
            emitIntranetFailure("该内网地址已存在")
            return
        }
        let res = await ProbeService.probeIntranet(host: host, port: port)
        guard res.ok else {
            emitIntranetFailure(res.error.isEmpty ? ProbeService.intranetErrNotWeb : res.error)
            return
        }
        if intranet.contains(where: { $0.host.lowercased() == lower && $0.port == port }) {
            emitIntranetFailure("该内网地址已存在")
            return
        }
        // 服务名只保存用户输入（trim 后）；title 仍保存探测到的网页标题
        let cleanName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = IntranetService(id: DMValidation.newId("i"), host: host, port: port,
                                   scheme: res.scheme, title: res.title, name: cleanName)
        intranet.append(item)
        persist()
        emitState()
        onEvent?(.intranetAdded(ok: true, id: item.id, error: nil))
    }

    private func emitIntranetFailure(_ msg: String) {
        onEvent?(.intranetAdded(ok: false, id: nil, error: msg))
    }

    public func deleteIntranet(_ id: String) {
        guard let idx = intranet.firstIndex(where: { $0.id == id }) else { return }
        intranet.remove(at: idx)
        persist()
        emitState()
        toast("已删除内网网页")
    }
}
