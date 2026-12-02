"""Publish exact signed bytes with optimistic locking; older builds never replace newer feeds."""
import base64
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys

spec = importlib.util.spec_from_file_location('appcast', Path(__file__).with_name('validate-appcast.py'))
appcast = importlib.util.module_from_spec(spec)
spec.loader.exec_module(appcast)


class APIError(RuntimeError):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status


def github(path, method='GET', body=None):
    command = ['gh', 'api', path, '--method', method]
    if body is not None:
        command += ['--input', '-']
    result = subprocess.run(command, input=json.dumps(body) if body is not None else None,
                            text=True, capture_output=True, timeout=60)
    if result.returncode:
        status = re.search(r'HTTP (\d+)', result.stderr)
        raise APIError(int(status.group(1)) if status else 0, result.stderr.strip())
    return json.loads(result.stdout) if result.stdout.strip() else None


def publish(data, repo, revision, api=github):
    incoming = appcast.feed_build(data)
    path = f'repos/{repo}/contents/appcast.xml'
    for _ in range(5):
        try:
            current = api(path + '?ref=updates')
        except APIError as error:
            if error.status != 404:
                raise
            current = None
            try:
                api(f'repos/{repo}/git/refs/heads/updates')
            except APIError as missing:
                if missing.status != 404:
                    raise
                try:
                    api(f'repos/{repo}/git/refs', 'POST', {'ref': 'refs/heads/updates', 'sha': revision})
                except APIError as conflict:
                    if conflict.status != 422:
                        raise
        if current:
            existing = base64.b64decode(current['content'])
            if appcast.feed_build(existing) >= incoming:
                print('Feed already contains this build or a newer build; no downgrade published')
                return False
        payload = {'message': f'Publish signed appcast for build {incoming}', 'branch': 'updates',
                   'content': base64.b64encode(data).decode('ascii')}
        if current:
            payload['sha'] = current['sha']
        try:
            api(path, 'PUT', payload)
            print(f'Signed appcast for build {incoming} published')
            return True
        except APIError as conflict:
            if conflict.status not in (409, 422):
                raise
    raise RuntimeError('Concurrent feed publication did not converge after five attempts')


if __name__ == '__main__':
    publish(Path(sys.argv[1]).read_bytes(), 'raffaelps/prpulse', sys.argv[2])
