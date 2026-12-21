"""Run one OS group against the same downloaded corpus and packages."""
import argparse
import os
from pathlib import Path
import subprocess
import zipfile
import tarfile

from verify import verify

groups = {
    'mac': ['swift', 'ios', 'jvm', 'mac-chrome', 'mac-firefox', 'mac-webkit'],
    'linux': ['linux-chrome', 'linux-firefox'],
    'windows': ['windows-chrome', 'windows-firefox', 'windows-msedge'],
}


def run(*args, **env):
    subprocess.run(args, check=True, env={**os.environ, **env})


def drive(root, action, client):
    if client == 'jvm':
        jar, = root.glob('wink-transfer-*-macos-arm64.jar')
        run('bash', 'conformance/kotlin/run.sh', root, action, client, WINK_JAR=str(jar))
    elif client in ('swift', 'ios'):
        run('bash', 'conformance/swift/run.sh', root, action, client,
            WINK_SWIFT_PACKAGE=str(root / 'swift'),
            WINK_SIMULATOR_UDID=os.environ['SIMULATOR'] if client == 'ios' else '')
    else:
        run('node', 'conformance/web/run.mjs', root, action, client,
            WINK_CONVERSIONS='1', WINK_WEB=str(root / 'package'), BROWSER=client.split('-')[1])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('root', type=Path)
    parser.add_argument('group', choices=groups)
    parser.add_argument('action', choices=['encode', 'decode'])
    args = parser.parse_args()
    root = args.root.resolve()
    web, = root.glob('wink-transfer-web-*.tgz')
    with tarfile.open(web) as archive:
        archive.extractall(root, filter='data')
    if args.group == 'mac':
        with zipfile.ZipFile(root / 'WinkTransfer-SwiftPM.zip') as archive:
            archive.extractall(root / 'swift')
    for client in groups[args.group]:
        drive(root, args.action, client)
    if args.action == 'decode':
        verify(root, [key for group in groups.values() for key in group], groups[args.group])
