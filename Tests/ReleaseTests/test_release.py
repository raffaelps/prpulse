import base64
import importlib.util
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, ROOT / path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


validator = load('validator', 'scripts/validate-appcast.py')
publisher = load('publisher', 'scripts/publish-appcast.py')


def feed(build=1001, url='https://github.com/raffaelps/prpulse/releases/download/v1.3.1/PRPulse-1.3.1.zip'):
    signature = base64.b64encode(bytes(64)).decode()
    return f'''<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>
    <sparkle:version>{build}</sparkle:version><sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
    <enclosure url="{url}" length="200" sparkle:edSignature="{signature}"/></item></channel></rss>'''.encode()


class ReleaseTests(unittest.TestCase):
    def test_keychain_profile_uses_existing_credentials_without_api_key_export(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            log = root / 'commands'
            fake_xcrun = root / 'xcrun'
            fake_xcrun.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$PRPULSE_TEST_NOTARY_LOG"\n')
            fake_xcrun.chmod(0o755)
            env = {**os.environ, 'PATH': str(root) + os.pathsep + os.environ['PATH'],
                   'PRPULSE_TEST_NOTARY_LOG': str(log), 'CODE_SIGN_IDENTITY': 'Developer ID Application: Test',
                   'NOTARY_PROFILE': 'kiro-usage-notary', 'NOTARY_KEY_BASE64': '',
                   'NOTARY_KEY_ID': '', 'NOTARY_ISSUER_ID': ''}
            subprocess.run(['bash', str(ROOT/'scripts/notarize.sh'), 'archive.zip', 'Example.app'],
                           env=env, capture_output=True, check=True)
            self.assertEqual(log.read_text().splitlines(), [
                'notarytool submit archive.zip --keychain-profile kiro-usage-notary --wait',
                'stapler staple Example.app', 'stapler validate Example.app'])

    def test_feed_rejects_wrong_build_and_unexpected_download_host(self):
        validator.validate(feed(), 1001)
        with self.assertRaises(ValueError):
            validator.validate(feed(), 1002)
        with self.assertRaises(ValueError):
            validator.validate(feed(url='http://example.com/code.zip'), 1001)
        with self.assertRaises(ValueError):
            validator.validate(feed().replace(b'length="200"', b'length="0"'), 1001)
        with self.assertRaises(ValueError):
            validator.validate(feed().replace(b'14.0', b'12.0'), 1001)

    def test_feed_rejects_missing_signature(self):
        data = feed()
        signature = base64.b64encode(bytes(64))
        with self.assertRaises(ValueError):
            validator.validate(data.replace(signature, b''), 1001)

    def test_older_release_never_replaces_newer_feed(self):
        calls = []
        def api(path, method='GET', body=None):
            calls.append(method)
            return {'sha': 'new', 'content': base64.b64encode(feed(1003)).decode()}
        self.assertFalse(publisher.publish(feed(1002), 'raffaelps/prpulse', 'revision', api))
        self.assertEqual(calls, ['GET'])

    def test_feed_publish_preserves_signed_bytes_and_uses_expected_blob(self):
        data = feed(1002)
        written = []
        def api(path, method='GET', body=None):
            if method == 'GET':
                return {'sha': 'previous', 'content': base64.b64encode(feed(1001)).decode()}
            written.append(body)
            return {}
        self.assertTrue(publisher.publish(data, 'raffaelps/prpulse', 'revision', api))
        self.assertEqual(written[0]['sha'], 'previous')
        self.assertEqual(base64.b64decode(written[0]['content']), data)
        self.assertEqual(written[0]['branch'], 'updates')

    def test_publication_race_refetches_instead_of_downgrading(self):
        reads = 0
        writes = 0
        def api(path, method='GET', body=None):
            nonlocal reads, writes
            if method == 'GET':
                reads += 1
                build = 1001 if reads == 1 else 1003
                return {'sha': str(build), 'content': base64.b64encode(feed(build)).decode()}
            writes += 1
            raise publisher.APIError(409, 'Concurrent update')
        self.assertFalse(publisher.publish(feed(1002), 'raffaelps/prpulse', 'revision', api))
        self.assertEqual((reads, writes), (2, 1))

    def test_distribution_refuses_missing_public_key_and_offline_build(self):
        with tempfile.TemporaryDirectory() as directory:
            info = Path(directory) / 'Info.plist'
            info.write_bytes((ROOT / 'Resources/Info.plist').read_bytes())
            env = {**os.environ, 'PRPULSE_DISTRIBUTION': '1', 'PRPULSE_OFFLINE_BUILD': '1',
                   'SPARKLE_PUBLIC_KEY': base64.b64encode(bytes(32)).decode()}
            result = subprocess.run(['python3', str(ROOT/'scripts/configure-bundle.py'), str(info)],
                                    env=env, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(plistlib.loads(info.read_bytes())['CFBundleVersion'], '4')


if __name__ == '__main__':
    unittest.main()
