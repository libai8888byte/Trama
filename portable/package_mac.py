"""Build a portable Mac ZIP using the official Dart runtime for each CPU."""
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
from urllib.parse import unquote,urlparse
from zipfile import ZIP_DEFLATED, ZipFile,ZipInfo

project=Path(__file__).resolve().parent.parent
os.chdir(project)
cache=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else project/'build'/'portable'
cache.mkdir(parents=True,exist_ok=True)
out=project/'build'/'Trama-Mac.zip'
out.parent.mkdir(exist_ok=True)
sdk='3.14.4'
hashes={
    'x64':'98a3bd08841337bba469b362f9051f65355bbd82031cbcc7000fccaf4b9c4a56',
    'arm64':'8f90ada4add20fd8adcccc5655b69f8034429de824f56610d9dc1293ff322f51',
}
if sdk not in subprocess.check_output(['dart','--version'],text=True):
    sys.exit('Use Dart '+sdk+' for a matching VM and kernel.')
for cpu,expected in hashes.items():
    binary=cache/('dartvm-'+cpu)
    if not binary.exists():
        url=f'https://storage.googleapis.com/dart-archive/channels/stable/release/{sdk}/sdk/dartsdk-macos-{cpu}-release.zip'
        payload=subprocess.check_output(['curl','-fsSL',url])
        if sha256(payload).hexdigest()!=expected: raise ValueError('SDK checksum')
        with ZipFile(BytesIO(payload)) as source:
            binary.write_bytes(source.read('dart-sdk/bin/dartvm'))
            (cache/('LICENSE-'+cpu)).write_bytes(source.read('dart-sdk/LICENSE'))
        del payload
subprocess.run(['dart','compile','kernel','portable/trama.dart','-o',cache/'trama.dill'],check=True)
notices=[(cache/'LICENSE-arm64').read_text()]
for pkg in json.loads(Path('.dart_tool/package_config.json').read_text())['packages']:
    uri=urlparse(pkg['rootUri'])
    if uri.scheme!='file':continue
    license_file=Path(unquote(uri.path))/'LICENSE'
    if license_file.exists():notices.append(pkg['name']+'\n'+license_file.read_text(errors='replace'))
info=dict(CFBundleName='Trama',CFBundleDisplayName='Trama',CFBundleIdentifier='casa.trama.portable',
          CFBundleExecutable='Trama',CFBundlePackageType='APPL',CFBundleVersion='1',
          CFBundleShortVersionString='0.1.0',LSMinimumSystemVersion='13.0',LSUIElement=True,
          NSLocalNetworkUsageDescription='Conectar con tus dispositivos de la red local. Connect to your local devices.')
with ZipFile(out,'w') as z:
    def add(name,content,mode=0o644):
        i=ZipInfo('Trama.app/Contents/'+name)
        i.create_system=3
        i.external_attr=(0o100000|mode)<<16
        z.writestr(i,content,compress_type=ZIP_DEFLATED,compresslevel=6)
    add('Info.plist',plistlib.dumps(info))
    add('MacOS/Trama',Path('portable/Trama').read_bytes(),0o755)
    for cpu in hashes:add('MacOS/dartvm-'+cpu,(cache/('dartvm-'+cpu)).read_bytes(),0o755)
    for file in ['index.html','ui.js','ui.css']:add('Resources/'+file,Path('portable',file).read_bytes())
    add('Resources/trama.dill',(cache/'trama.dill').read_bytes())
    add('Resources/NOTICES.txt','\n\n'.join(notices))
with ZipFile(out) as z:
    if z.testzip() is not None: raise ValueError('ZIP checksum')
print(out)
