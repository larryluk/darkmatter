package com.darkmatter.app.store

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import java.net.Inet4Address
import java.net.NetworkInterface

object NetUtil {
    fun isOnline(context: Context): Boolean {
        return try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val network = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(network) ?: return false
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        } catch (_: Throwable) { true }
    }

    fun localIp(): String {
        var fallback = ""
        try {
            val ifaces = NetworkInterface.getNetworkInterfaces() ?: return "本机局域网 IP"
            for (iface in ifaces) {
                if (!iface.isUp || iface.isLoopback) continue
                for (addr in iface.inetAddresses) {
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        val host = addr.hostAddress ?: continue
                        if (host.startsWith("169.254.")) {
                            if (fallback.isEmpty()) fallback = host
                        } else {
                            return host
                        }
                    }
                }
            }
        } catch (_: Throwable) {
        }
        return if (fallback.isNotEmpty()) fallback else "本机局域网 IP"
    }

    fun openExternal(context: Context, url: String): Boolean {
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }
}