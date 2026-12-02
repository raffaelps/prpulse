"""Validate release feed metadata. Cryptographic verification is performed by Sparkle."""
import base64
from pathlib import Path
import sys
from urllib.parse import urlparse
import xml.etree.ElementTree as ET

SPARKLE = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'


def feed_build(data):
    root = ET.fromstring(data)
    values = []
    for item in root.findall('./channel/item'):
        enclosure = item.find('enclosure')
        version = item.findtext(SPARKLE + 'version')
        if not version and enclosure is not None:
            version = enclosure.get(SPARKLE + 'version')
        if not version or not version.isdecimal() or int(version) <= 0:
            raise ValueError('Appcast build must be a positive integer')
        values.append(int(version))
    if not values:
        raise ValueError('Appcast contains no updates')
    return max(values)


def validate(data, expected_build):
    root = ET.fromstring(data)
    if feed_build(data) != int(expected_build):
        raise ValueError('Appcast version does not match the app build')
    for item in root.findall('./channel/item'):
        enclosure = item.find('enclosure')
        if enclosure is None:
            raise ValueError('Missing update archive')
        url = urlparse(enclosure.get('url', ''))
        if url.scheme != 'https' or url.netloc != 'github.com' or not url.path.startswith('/raffaelps/prpulse/releases/download/v'):
            raise ValueError('Unexpected update URL')
        if len(base64.b64decode(enclosure.get(SPARKLE + 'edSignature', ''), validate=True)) != 64:
            raise ValueError('Missing or malformed update signature')
        if int(enclosure.get('length', '0')) <= 0:
            raise ValueError('Invalid archive length')
        if item.findtext(SPARKLE + 'minimumSystemVersion') != '14.0':
            raise ValueError('Appcast must preserve the macOS 14.0 minimum')


if __name__ == '__main__':
    validate(Path(sys.argv[1]).read_bytes(), int(sys.argv[2]))
    print('Appcast metadata verified')
