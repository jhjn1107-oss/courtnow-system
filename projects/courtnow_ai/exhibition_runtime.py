"""Exhibition supervisor. No DB schema creation, seeding or synthetic observations here."""
import argparse
import ctypes
import importlib.metadata
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

import httpx
import psutil
from usb_camera import UsbCamera
from dotenv import load_dotenv

AI = Path(__file__).resolve().parent
ROOT = AI.parents[1]
RUNTIME = ROOT / 'downloads' / 'exhibition'
STATE = RUNTIME / 'state.json'
STOP = RUNTIME / 'stop.request'
PORTS = {'api': 8000, 'ai': 8765, 'display': 8081, 'kiosk': 8082}


def emit(message):
    print(time.strftime('%H:%M:%S'), message, flush=True)


def listeners(port):
    return [p for p in psutil.net_connections(kind='tcp')
            if p.status == psutil.CONN_LISTEN and p.laddr.port == port and p.pid != 0]


def lan_addresses():
    result = []
    for name, addresses in psutil.net_if_addrs().items():
        for address in addresses:
            if address.family == socket.AF_INET and not address.address.startswith(('127.', '169.254.')):
                result.append({'interface': name, 'ip': address.address})
    return result


def preflight(web_only=False):
    load_dotenv(AI / '.env')
    for key in ['DATABASE_URL', 'ADMIN_PASSWORD', 'TOKEN_SECRET', 'INTERNAL_API_KEY']:
        if not os.getenv(key):
            raise RuntimeError(f'Missing {key}; configure the existing .env (do not print secrets)')
    dependencies = ['fastapi', 'sqlalchemy', 'psycopg', 'websockets', 'psutil']
    if not web_only:
        dependencies += ['torch', 'ultralytics']
    for name in dependencies:
        emit(f'Dependency {name}: {importlib.metadata.version(name)}')
    weights = AI / 'yolov8n-pose.pt'
    if not web_only and not weights.is_file():
        raise RuntimeError('Missing yolov8n-pose.pt; prepare model online before exhibition')
    for app in ['display', 'kiosk']:
        web = ROOT / 'projects' / f'courtnow_{app}' / 'build' / 'web'
        if not (web / 'index.html').is_file() or not (web / 'canvaskit' / 'canvaskit.wasm').is_file():
            raise RuntimeError(f'Missing {app} offline web build; run Prepare-Exhibition.ps1')
        bootstrap = (web / 'flutter_bootstrap.js').read_text(encoding='utf-8')
        if '"useLocalCanvasKit":true' not in bootstrap.replace(' ', ''):
            raise RuntimeError(f'{app} build may use CDN; rebuild with --no-web-resources-cdn')
        if not (web / 'assets' / 'packages' / 'courtnow_shared' / 'assets' / 'fonts' / 'NotoSansKR.ttf').is_file():
            raise RuntimeError(f'{app} Korean font is missing; run Prepare-Exhibition.ps1')
    from sqlalchemy import create_engine, text
    engine = create_engine(os.environ['DATABASE_URL'], connect_args={
        'options': '-c default_transaction_read_only=on', 'connect_timeout': 5})
    try:
        with engine.connect() as connection:
            rows = connection.execute(text('select id, data from gyms order by id')).all()
            for row in rows:
                if row.data.get('courtCount') != 6 or len(row.data.get('courtStatus', [])) != 6:
                    raise RuntimeError(f'Expected six preserved courts for gym {row.id}')
            if not rows:
                raise RuntimeError('No existing gym; this launcher never creates or seeds data')
            emit(f'PostgreSQL read-only check: {len(rows)} gym(s), six courts preserved')
            chosen = os.getenv('COURTNOW_GYM_ID') or rows[0].id
            if chosen not in [r.id for r in rows]:
                raise RuntimeError('COURTNOW_GYM_ID is not registered')
            os.environ['COURTNOW_GYM_ID'] = chosen
    finally:
        engine.dispose()
    if not web_only:
        import torch
        emit('GPU: ' + (torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'CPU fallback'))
    emit('LAN candidates (use the hotspot Wi-Fi IPv4, not a fixed address): ' + json.dumps(lan_addresses()))


def probe_api():
    response = httpx.get('http://127.0.0.1:8000/health', timeout=2)
    response.raise_for_status()
    data = response.json()
    if data.get('demoMode') is not True or data.get('database') != 'postgresql':
        raise RuntimeError('Port 8000 is not the expected exhibition API; stop that server first')


def terminate_owned(process, created):
    try:
        current = psutil.Process(process.pid)
        if abs(current.create_time() - created) > .01:
            return
        subprocess.run(['taskkill', '/PID', str(process.pid), '/T', '/F'],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
    except (psutil.NoSuchProcess, subprocess.TimeoutExpired):
        pass


def supervise(web_only=False):
    RUNTIME.mkdir(parents=True, exist_ok=True)
    # The OS releases this lock after a crash; no stale PID can launch a duplicate.
    import msvcrt
    lock = (RUNTIME / 'supervisor.lock').open('a+b')
    lock.seek(0)
    if not lock.read(1):
        lock.write(b'0'); lock.flush()
    lock.seek(0)
    try:
        msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
    except OSError:
        emit('Exhibition supervisor already running; use Check-Exhibition.ps1')
        return
    processes = {}
    info = {}
    try:
        preflight(web_only=web_only)
        # Refuse unrelated listeners; never kill or adopt them silently.
        conflicts = {name: port for name, port in PORTS.items() if listeners(port)}
        if conflicts:
            raise RuntimeError(f'Ports already occupied: {conflicts}. Stop existing CourtNow terminals first.')
        STOP.unlink(missing_ok=True)
        env = dict(os.environ, COURTNOW_DEMO_MODE='1', COURTNOW_ROI_MODE='fixed',
                   COURTNOW_TCP_RELAY_ENABLED='0', COURTNOW_API_URL='http://127.0.0.1:8000',
                   COURTNOW_YOLO_MODEL=str(AI/'yolov8n-pose.pt'),
                   COURTNOW_AI_READY_FILE=str(RUNTIME/'ai-ready.json'),
                   YOLO_CONFIG_DIR=str(RUNTIME), YOLO_AUTOINSTALL='false', YOLO_OFFLINE='true')
        commands = {
            'api': [sys.executable, '-B', '-u', '-m', 'uvicorn', 'api_server:app',
                    '--host', '0.0.0.0', '--port', '8000'],
            'ai': [sys.executable, '-B', '-u', str(AI/'detect.py')],
            'display': [sys.executable, '-B', '-u', str(Path(__file__).resolve()), 'web',
                        '--port', '8081', '--directory', str(ROOT/'projects/courtnow_display/build/web')],
            'kiosk': [sys.executable, '-B', '-u', str(Path(__file__).resolve()), 'web',
                      '--port', '8082', '--directory', str(ROOT/'projects/courtnow_kiosk/build/web')],
        }
        def start(name):
            if listeners(PORTS[name]):
                raise RuntimeError(f'{name} port occupied during restart; refusing duplicate')
            if name == 'ai':
                (RUNTIME/'ai-ready.json').unlink(missing_ok=True)
            with (RUNTIME/f'{name}.log').open('ab') as log:
                process = subprocess.Popen(commands[name], cwd=AI, env=env, stdout=log, stderr=log,
                                           creationflags=subprocess.CREATE_NO_WINDOW)
            processes[name] = (process, psutil.Process(process.pid).create_time())
            info[name] = {'pid': process.pid, 'port': PORTS[name], 'restarts': info.get(name, {}).get('restarts', -1)+1}
            emit(f'Started {name} pid={process.pid}')
        start('api')
        for _ in range(30):
            try:
                probe_api(); break
            except httpx.HTTPError:
                if processes['api'][0].poll() is not None:
                    raise RuntimeError('API exited; inspect downloads/exhibition/api.log')
                time.sleep(.5)
        else:
            raise RuntimeError('API health timed out; inspect api.log')
        for name in (['display', 'kiosk'] if web_only else ['ai', 'display', 'kiosk']):
            start(name)
        ctypes.windll.kernel32.SetThreadExecutionState(0x80000003)
        usb_camera = UsbCamera(emit)
        while not STOP.exists():
            if not web_only:
                usb_camera.poll()
            for name, (process, _) in list(processes.items()):
                if process.poll() is not None:
                    emit(f'{name} exited code={process.returncode}; retry in 3 seconds (see {name}.log)')
                    time.sleep(3)
                    if not STOP.exists():
                        start(name)
                info[name]['listening'] = bool(listeners(PORTS[name]))
            state = {'pid': os.getpid(), 'created': psutil.Process().create_time(),
                     'updated': time.time(), 'services': info, 'lan': lan_addresses(),
                     'logs': str(RUNTIME), 'mode': 'web-only' if web_only else 'exhibition'}
            temporary = STATE.with_suffix('.tmp')
            temporary.write_text(json.dumps(state, indent=2), encoding='utf-8')
            os.replace(temporary, STATE)
            time.sleep(2)
    finally:
        # Stop just the processes started above. PostgreSQL remains running.
        if 'ai' in processes:
            try:
                httpx.patch(f'http://127.0.0.1:8000/api/gyms/{os.environ["COURTNOW_GYM_ID"]}',
                    headers={'X-Internal-Key': os.getenv('INTERNAL_API_KEY', '')},
                    json={'data': {'courtObservation': {'0': {'status':'unknown', 'reason':'shutdown',
                         'personCount':None, 'insidePersonCount':None, 'totalPersonCount':None, 'occupancy':None}}}}, timeout=2)
            except httpx.HTTPError:
                pass
        for name in ['ai', 'kiosk', 'display', 'api']:
            if name in processes:
                terminate_owned(*processes[name])
        ctypes.windll.kernel32.SetThreadExecutionState(0x80000000)
        emit('Stopped owned services; PostgreSQL and reservation records preserved')
        lock.close()


def stop():
    if not STATE.exists():
        emit('No supervisor state file; nothing stopped'); return
    state = json.loads(STATE.read_text())
    try:
        process = psutil.Process(state['pid'])
        if abs(process.create_time()-state['created']) > .01 or not any('exhibition_runtime.py' in s for s in process.cmdline()):
            raise psutil.NoSuchProcess(state['pid'])
    except psutil.NoSuchProcess:
        emit('Supervisor is not running; no unrelated processes were stopped'); return
    STOP.write_text('stop', encoding='utf-8')
    for _ in range(40):
        if not process.is_running():
            emit('Exhibition stopped'); return
        time.sleep(.5)
    raise RuntimeError('Shutdown timed out; inspect supervisor.log; no broad process kill was used')


def web(port, directory):
    from functools import partial
    class NoCache(SimpleHTTPRequestHandler):
        def end_headers(self):
            self.send_header('Cache-Control', 'no-store')
            super().end_headers()
    ThreadingHTTPServer(('127.0.0.1', port), partial(NoCache, directory=directory)).serve_forever()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('command', choices=['run', 'check', 'stop', 'web'])
    parser.add_argument('--port', type=int)
    parser.add_argument('--directory')
    parser.add_argument('--web-only', action='store_true')
    args = parser.parse_args()
    if args.command == 'run': supervise(web_only=args.web_only)
    elif args.command == 'check': preflight()
    elif args.command == 'stop': stop()
    elif args.command == 'web': web(args.port, args.directory)


if __name__ == '__main__':
    try:
        main()
    except Exception as error:
        emit(f'ERROR {type(error).__name__}: {error}')
        sys.exit(1)
