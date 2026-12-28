#!/usr/bin/env python3
"""生成应用内更新清单 update.json（填入 size / sha256 / 下载地址）。"""
import argparse
import datetime
import hashlib
import json
import os

BASE = "https://github.com/larryluk/darkmatter/releases/download"


def digest(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()


def entry(platform, path, version, tag, extra=None):
    item = {
        "version": version,
        "url": "%s/%s/%s" % (BASE, tag, os.path.basename(path)),
        "size": os.path.getsize(path),
        "sha256": digest(path),
    }
    if extra:
        item.update(extra)
    return platform, item


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--version', required=True)
    ap.add_argument('--tag', required=True)
    ap.add_argument('--notes-file', default='')
    ap.add_argument('--notes', default='')
    ap.add_argument('--macos', default='')
    ap.add_argument('--android', default='')
    ap.add_argument('--android-version-code', type=int, default=0)
    ap.add_argument('--windows', default='')
    ap.add_argument('-o', '--output', default='update.json')
    args = ap.parse_args()

    notes = args.notes
    if args.notes_file:
        with open(args.notes_file, 'r', encoding='utf-8') as f:
            notes = f.read().strip()

    platforms = {}
    if args.macos:
        k, v = entry('macos', args.macos, args.version, args.tag)
        platforms[k] = v
    if args.android:
        extra = {}
        if args.android_version_code:
            extra['versionCode'] = args.android_version_code
        k, v = entry('android', args.android, args.version, args.tag, extra)
        platforms[k] = v
    if args.windows:
        k, v = entry('windows', args.windows, args.version, args.tag)
        platforms[k] = v

    doc = {
        "version": args.version,
        "notes": notes,
        "releasedAt": datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
        "platforms": platforms,
    }
    with open(args.output, 'w', encoding='utf-8') as f:
        json.dump(doc, f, ensure_ascii=False, indent=2)
        f.write('\n')
    print('wrote ' + args.output)
    print(json.dumps(doc, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
