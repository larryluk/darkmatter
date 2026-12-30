import { connection } from '@kit.NetworkKit';
import { SshNative } from './SshNative';

export interface DiscoveredHostKey {
  ip: string;
  fp: string;
}

// Local /24 discovery + bounded-concurrency read-only host key probing.
// Probes only perform an SSH handshake; no auth and no known_hosts writes.
export class IntranetScan {
  static readonly CONCURRENCY: number = 48;
  static readonly MAX_SUBNETS: number = 8;
  static readonly TARGETS_PER_SUBNET: number = 254;
  static readonly PROBE_TIMEOUT_MS: number = 1000;
  static readonly BATCH_SIZE: number = 64;

  static localSubnets(): string[] {
    const out: string[] = [];
    try {
      const handles = connection.getAllNetsSync();
      for (let i = 0; i < handles.length; i++) {
        IntranetScan.addHandle(handles[i], out);
      }
    } catch (e) {
    }
    if (out.length === 0) {
      try {
        IntranetScan.addHandle(connection.getDefaultNetSync(), out);
      } catch (e2) {
      }
    }
    out.sort((a: string, b: string): number => {
      if (a < b) {
        return -1;
      }
      if (a > b) {
        return 1;
      }
      return 0;
    });
    if (out.length > IntranetScan.MAX_SUBNETS) {
      return out.slice(0, IntranetScan.MAX_SUBNETS);
    }
    return out;
  }

  private static addHandle(handle: connection.NetHandle, out: string[]): void {
    if (!handle || handle.netId === 0) {
      return;
    }
    try {
      const props = connection.getConnectionPropertiesSync(handle);
      for (let i = 0; i < props.linkAddresses.length; i++) {
        const addr = props.linkAddresses[i].address;
        if (!addr || addr.family !== 1 || !addr.address) {
          continue;
        }
        const prefix = IntranetScan.subnetOf(addr.address);
        if (prefix.length > 0 && out.indexOf(prefix) < 0) {
          out.push(prefix);
        }
      }
    } catch (e) {
    }
  }

  private static subnetOf(ip: string): string {
    const parts = ip.split('.');
    if (parts.length !== 4) {
      return '';
    }
    const o: number[] = [];
    for (let i = 0; i < 4; i++) {
      const n = Number(parts[i]);
      if (!Number.isInteger(n) || n < 0 || n > 255) {
        return '';
      }
      o.push(n);
    }
    // Exclude 0/8, 127/8, 169.254/16, multicast (224/4) and broadcast/reserved (240/4).
    if (o[0] === 0 || o[0] === 127 || o[0] >= 224) {
      return '';
    }
    if (o[0] === 169 && o[1] === 254) {
      return '';
    }
    return o[0] + '.' + o[1] + '.' + o[2];
  }

  static async probeAll(subnets: string[], ports: number[],
    notify: (done: number, total: number) => void): Promise<DiscoveredHostKey[]> {
    const out: DiscoveredHostKey[] = [];
    if (subnets.length === 0 || ports.length === 0) {
      return out;
    }
    const ips: string[] = [];
    for (let si = 0; si < subnets.length; si++) {
      for (let h = 1; h <= IntranetScan.TARGETS_PER_SUBNET; h++) {
        ips.push(subnets[si] + '.' + String(h));
      }
    }
    if (ips.length === 0) {
      return out;
    }
    const total = ips.length * ports.length;
    let done = 0;
    for (let pi = 0; pi < ports.length; pi++) {
      const port = ports[pi];
      for (let off = 0; off < ips.length; off += IntranetScan.BATCH_SIZE) {
        const chunk = ips.slice(off, off + IntranetScan.BATCH_SIZE);
        const raw = await SshNative.probeHostKeyBatch(chunk, port, IntranetScan.PROBE_TIMEOUT_MS,
          IntranetScan.CONCURRENCY);
        if (raw.length > 0) {
          const lines = raw.split('\n');
          for (let li = 0; li < lines.length; li++) {
            const line = lines[li];
            if (line.length === 0) {
              continue;
            }
            const tab = line.indexOf('\t');
            if (tab <= 0) {
              continue;
            }
            out.push({ ip: line.substring(0, tab), fp: line.substring(tab + 1) });
          }
        }
        done += chunk.length;
        notify(done, total);
      }
    }
    return out;
  }
}
