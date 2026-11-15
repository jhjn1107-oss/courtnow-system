"""Maintain USB forwarding and open the installed CourtNow app on connection."""
import os
from pathlib import Path
import shutil
import subprocess


def find_adb():
    candidates = [shutil.which('adb')]
    for key in ('ANDROID_SDK_ROOT', 'ANDROID_HOME'):
        if os.getenv(key):
            candidates.append(str(Path(os.environ[key]) / 'platform-tools' / 'adb.exe'))
    if os.getenv('LOCALAPPDATA'):
        candidates.append(str(Path(os.environ['LOCALAPPDATA']) / 'Android/sdk/platform-tools/adb.exe'))
    return next((path for path in candidates if path and Path(path).is_file()), None)


class UsbCamera:
    def __init__(self, log=print):
        self.log = log
        self.last_status = None
        self.active_serial = None

    def run(self, adb, *args):
        return subprocess.run([adb, *args], capture_output=True, text=True,
                              timeout=4, creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))

    def poll(self):
        """Check mappings each time, so unplugging or restarting adb recovers."""
        try:
            adb = find_adb()
            if not adb:
                return self.report('USB camera: adb missing; install Android SDK platform-tools.')
            result = self.run(adb, 'devices', '-l')
            if result.returncode:
                return self.report('USB camera: adb device query failed; retrying.')
            pending = False
            for line in result.stdout.splitlines():
                fields = line.split()
                if len(fields) < 2 or fields[0] == 'List':
                    continue
                pending |= fields[1] in ('unauthorized', 'offline')
            # -d selects USB transport even when Windows omits usb: from devices -l.
            selected = self.run(adb, '-d', 'get-serialno')
            if selected.returncode or not selected.stdout.strip() or selected.stdout.strip() == 'unknown':
                self.active_serial = None
                return self.report('USB camera: waiting for USB debugging approval.' if pending
                                   else 'USB camera: connect exactly one USB camera tablet.')
            serial = selected.stdout.strip()
            result = self.run(adb, '-s', serial, 'reverse', '--list')
            if result.returncode:
                return self.report('USB camera: cannot read forwarding; retrying.')
            if not any(line.split()[-2:] == ['tcp:8765', 'tcp:8765']
                       for line in result.stdout.splitlines()):
                result = self.run(adb, '-s', serial, 'reverse', 'tcp:8765', 'tcp:8765')
                if result.returncode:
                    return self.report('USB camera: forwarding failed; retrying.')
            if self.active_serial != serial:
                result = self.run(adb, '-s', serial, 'shell', 'am', 'start',
                                  '--user', '0', '-n', 'com.example.courtnow_camera/.MainActivity')
                if result.returncode or 'Error' in result.stdout or 'Exception' in result.stderr:
                    return self.report('USB camera: app could not open; check CourtNow installation.')
                self.active_serial = serial
            self.report('USB camera: ready; CourtNow opened automatically.')
        except (OSError, subprocess.TimeoutExpired):
            self.report('USB camera: adb unavailable or timed out; retrying.')

    def report(self, status):
        if status != self.last_status:
            self.log(status)
            self.last_status = status
