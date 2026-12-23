"""Run every client of one system against the same media and packages."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
from threading import Semaphore
import zipfile

from limit import Failed, report, run
from verify import digest, verify

groups = {
    'mac': ['swift', 'ios', 'jvm', 'mac-chrome', 'mac-firefox', 'mac-webkit'],
    'linux': ['linux-chrome', 'linux-firefox'],
    'windows': ['windows-firefox', 'windows-chrome', 'windows-msedge'],
}

# Its build included. A client normally takes less than one minute.
CLIENT_SECONDS = 240


class Group:
    def __init__(self, root, name, logs):
        self.root, self.name, self.logs = root, name, logs
        # The browsers arrive while the clients that do not need them run.
        self.waiting = ThreadPoolExecutor(16)
        self.machine = Semaphore(os.cpu_count() or 2)
        self.simulator = self.waiting.submit(self.create) if name == 'mac' else None
        self.browsers = self.waiting.submit(self.install)

    def create(self):
        """A device that never starts: starting takes a minute, and the driver only needs its system libraries."""
        command = ['xcrun', 'simctl', 'create', 'MediaTest', 'com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro']
        try:
            made = subprocess.run(command, capture_output=True, text=True, timeout=CLIENT_SECONDS)
        except subprocess.TimeoutExpired:
            raise Failed(f'create the simulator did not finish in {CLIENT_SECONDS} s')
        if made.returncode:
            raise Failed(f'create the simulator failed: {made.stderr.strip()}')
        return made.stdout.strip()

    def install(self):
        names = ['firefox', 'webkit'] if self.name == 'mac' else ['firefox']
        run('install the browsers', ['node', 'conformance/web/node_modules/playwright-core/cli.js', 'install', *names],
            CLIENT_SECONDS, self.logs / 'browsers.log')

    def drive(self, action, client):
        env = {}
        if client == 'jvm':
            jar, = self.root.glob('wink-transfer-*-macos-arm64.jar')
            command, env = ['bash', 'conformance/kotlin/run.sh'], {'WINK_JAR': str(jar)}
        elif client in ('swift', 'ios'):
            command = ['bash', 'conformance/swift/run.sh']
            env = {'WINK_SWIFT_PACKAGE': str(self.root / 'swift'),
                   'WINK_SIMULATOR_UDID': self.simulator.result() if client == 'ios' else ''}
        else:
            browser = client.split('-')[1]
            if browser in ('firefox', 'webkit'):
                self.browsers.result()
            command = ['node', 'conformance/web/run.mjs']
            env = {'WINK_CONVERSIONS': '1', 'WINK_WEB': str(self.root / 'package'), 'BROWSER': browser}
        with self.machine:
            run(f'{action} {client}', [*command, self.root, action, client], CLIENT_SECONDS,
                self.logs / f'{action}-{client}.log', **env)

    def phase(self, action):
        """Every client at once, as many as the machine takes. One that fails does not hide the others."""
        steps = [self.waiting.submit(self.drive, action, client) for client in groups[self.name]]
        fail({str(error) for error in (step.exception() for step in steps) if error})

    def agree(self):
        """Every client must write the same packets. Keep one copy to restore, and list it for the other systems."""
        packets = self.root / 'packets'
        written = {client: {file.name: digest(file).hex() for file in sorted((packets / client).iterdir())}
                   for client in groups[self.name]}
        first, *others = written
        fail({f'{client} and {first} wrote different packets: '
              + ', '.join(sorted({name for name, _ in written[client].items() ^ written[first].items()}))
              for client in others if written[client] != written[first]})
        for client in others:
            shutil.rmtree(packets / client)
        with (self.root / f'packets-{self.name}.txt').open('w', newline='\n') as listed:
            listed.writelines(f'{checksum}  {name}\n' for name, checksum in written[first].items())
        return first

    def close(self):
        if self.simulator and not self.simulator.exception():
            try:
                subprocess.run(['xcrun', 'simctl', 'delete', self.simulator.result()], timeout=60)
            except subprocess.TimeoutExpired:
                print('the simulator is still there: deleting it did not finish', flush=True)
        self.waiting.shutdown()


def fail(problems):
    for problem in sorted(problems):
        report(problem)
    if problems:
        raise SystemExit(1)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('root', type=Path)
    parser.add_argument('group', choices=groups)
    parser.add_argument('--logs', type=Path, default=Path('conformance-logs'))
    args = parser.parse_args()
    root = args.root.resolve()
    web, = root.glob('wink-transfer-web-*.tgz')
    with tarfile.open(web) as archive:
        archive.extractall(root, filter='data')
    if args.group == 'mac':
        with zipfile.ZipFile(root / 'WinkTransfer-SwiftPM.zip') as archive:
            archive.extractall(root / 'swift')
    group = Group(root, args.group, args.logs)
    try:
        group.phase('encode')
        sender = group.agree()
        group.phase('decode')
    finally:
        group.close()
    verify(root, [sender], groups[args.group])
