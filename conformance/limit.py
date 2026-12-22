"""Run one named step with a deadline and keep its output: python limit.py SECONDS NAME LOG COMMAND..."""
import os
from pathlib import Path
import signal
import subprocess
import sys
import threading
import time


class Failed(Exception):
    pass


def kill(process):
    """The step and what it started: a browser or a compiler left behind would keep the machine busy."""
    if os.name == 'nt':
        subprocess.run(['taskkill', '/T', '/F', '/PID', str(process.pid)], capture_output=True)
    else:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass


def run(name, args, seconds, log, **env):
    log = Path(log)
    log.parent.mkdir(parents=True, exist_ok=True)
    start = time.monotonic()
    print(f'{name}: started, {seconds} s at most', flush=True)
    process = subprocess.Popen([str(a) for a in args], env={**os.environ, **env}, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, start_new_session=os.name != 'nt')

    def copy():
        with log.open('ab') as file:
            for line in process.stdout:
                took = f'[{time.monotonic() - start:6.1f}] '.encode()
                file.write(took + line)
                file.flush()
                sys.stdout.buffer.write(line)
                sys.stdout.buffer.flush()

    reader = threading.Thread(target=copy, daemon=True)
    reader.start()
    try:
        code = process.wait(seconds)
    except subprocess.TimeoutExpired:
        kill(process)
        process.wait()
        raise Failed(f'{name} did not finish in {seconds} s')
    except BaseException:
        kill(process)
        raise
    finally:
        # Something the step left running can hold the pipe open: do not wait for it.
        reader.join(5)
    if code:
        raise Failed(f'{name} failed with exit code {code}')
    print(f'{name}: done in {time.monotonic() - start:.0f} s', flush=True)


def report(error):
    # GitHub shows this line on the run's page, where the name of the step is enough to know what hung.
    # Only at the start of a line: what hung may have left one unfinished.
    print(f'\n::error::{error}', flush=True)
    sys.exit(1)


if __name__ == '__main__':
    seconds, name, log, *command = sys.argv[1:]
    try:
        run(name, command, int(seconds), log)
    except Failed as error:
        report(error)
