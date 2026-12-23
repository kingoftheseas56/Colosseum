#!/usr/bin/env python3
"""Verify relocated ELF closure and source/QML identity before archive creation."""
import argparse, hashlib, json, os, re, subprocess
from pathlib import Path, PurePosixPath
from assemble import elf, sha, HOST_NSS, system_library, validate_gdk_pixbuf_cache

def baseline_library_name(name):
    if '/' not in name:
        return system_library(name)
    # Arch ldd can print the ELF interpreter as an absolute name before
    # "=>". It is the same system-provided loader allowed by SYSTEM, not
    # an additional unbundled library. Do not accept arbitrary absolute paths.
    path=PurePosixPath(name)
    return path.name=='ld-linux-x86-64.so.2' and str(path.parent) in {
        '/lib','/lib64','/usr/lib','/usr/lib64',
        '/lib/x86_64-linux-gnu','/usr/lib/x86_64-linux-gnu'}

def main():
    ap=argparse.ArgumentParser();ap.add_argument('stage',type=Path);ap.add_argument('--report',type=Path,required=True);a=ap.parse_args();root=a.stage.resolve()
    failures=[];files=[];required={'GLIBC':set(),'GLIBCXX':set(),'CXXABI':set()};external={}
    sentinels=['AppRun','usr/bin/colosseum','usr/bin/colosseum-nuvio-host','usr/bin/colosseum-stream','usr/bin/qml-build.manifest','usr/bin/qt.conf','qml/Main.qml','usr/lib/libQt6Core.so.6','usr/lib/libQt6WebEngineCore.so.6','usr/lib/libmpv.so.2','usr/libexec/QtWebEngineProcess','usr/plugins/platforms/libqxcb.so','usr/plugins/sqldrivers/libqsqlite.so','usr/resources/icudtl.dat','usr/resources/qtwebengine_resources.pak','licenses/LICENSE','licenses/THIRD_PARTY_NOTICES.md','licenses/Nuvio/QuickJS/LICENSE','BUILD-IDENTITY.json']
    for f in sentinels:
        if not (root/f).is_file():failures.append('Missing sentinel '+f)
    js_notices=root/'licenses/Nuvio/JS'
    if not js_notices.is_dir() or not any(p.is_file() for p in js_notices.rglob('*')):failures.append('Missing Nuvio JavaScript runtime licenses')
    nuvio_host=root/'usr/bin/colosseum-nuvio-host'
    if nuvio_host.is_file() and not os.access(nuvio_host,os.X_OK):failures.append('Nuvio host is not executable')
    env=os.environ.copy();env['LD_LIBRARY_PATH']=str(root/'usr/lib');env.pop('LD_PRELOAD',None)
    meta=json.loads((root/'BUILD-IDENTITY.json').read_text())
    # Historical AppDirs can still be re-audited with their original library policy.
    host_nss_required=tuple(map(int, meta['version'].split('.'))) >= (1, 6, 4)
    for p in sorted(root.rglob('*')):
        if host_nss_required and not p.is_dir() and HOST_NSS.fullmatch(p.name):
            failures.append('Packaged host NSS/NSPR library: '+str(p.relative_to(root)))
        if p.is_symlink() and not p.resolve().is_relative_to(root):failures.append('External symlink '+str(p))
        if not p.is_file() or not elf(p):continue
        rel=str(p.relative_to(root));rec={'path':rel,'sha256':sha(p)}
        info=subprocess.run(['readelf','-d',str(p)],text=True,capture_output=True).stdout
        rpaths=re.findall(r'\((?:RPATH|RUNPATH)\).*?\[(.*?)\]',info)
        rec['rpaths']=rpaths
        for rp in rpaths:
            for element in rp.split(':'):
                if not element.startswith('$ORIGIN'):failures.append(f'Non-relative RPATH {rel}: {element}')
        deps=subprocess.run(['ldd',str(p)],env=env,text=True,capture_output=True)
        rec['ldd']=deps.stdout.strip()
        if 'not found' in deps.stdout:failures.append('Missing shared library '+rel)
        if p.parent==root/'usr/lib/gdk-pixbuf-loaders':
            relocated=subprocess.run(['ldd','-r',str(p)],env=env,text=True,capture_output=True)
            rec['ldd_relocations']=(relocated.stdout+relocated.stderr).strip()
            if relocated.returncode or re.search(r'undefined symbol|not found',rec['ldd_relocations'],re.I):
                failures.append('Unresolved GdkPixbuf module symbols '+rel)
        for line in deps.stdout.splitlines():
            m=re.match(r'\s*(\S+) => (/.+?) \(',line)
            if not m:continue
            name,location=m.groups()
            if not Path(location).resolve().is_relative_to(root):
                external[name]=location
                if not baseline_library_name(name):failures.append(f'Unbundled non-baseline library {rel}: {name} -> {location}')
        syms=subprocess.run(['readelf','--dyn-syms','--wide',str(p)],text=True,capture_output=True).stdout
        for line in syms.splitlines():
            if ' UND ' not in line:continue
            for family,version in re.findall(r'@+(GLIBCXX|GLIBC|CXXABI)_([0-9.]+)',line):required[family].add(version)
        files.append(rec)
    qml=root/'qml'; material=b''
    for p in sorted((x for x in qml.rglob('*') if x.is_file()),key=lambda p:p.relative_to(qml).as_posix()):material+=p.relative_to(qml).as_posix().encode()+b'\n'+sha(p).encode()+b'\n'
    fingerprint=hashlib.sha256(material).hexdigest();manifest=(root/'usr/bin/qml-build.manifest').read_text()
    if f'qmlTreeSha256={fingerprint}' not in manifest:failures.append('QML build manifest differs from packaged QML')
    if tuple(map(int, meta['version'].split('.'))) >= (1, 6, 0):
        vinyl = root/'usr/bin/scripts/vinyl'
        for path in ('provider.py', 'runtime/bin/python3', 'runtime/vinyl-python.json'):
            if not (vinyl/path).is_file():
                failures.append('Missing Vinyl package file ' + path)
        if not os.access(vinyl/'runtime/bin/python3', os.X_OK):
            failures.append('Packaged Vinyl Python is not executable')
    pixbuf=meta.get('gdk_pixbuf')
    if any((root/'usr/lib').glob('libgdk_pixbuf-2.0.so*')) or pixbuf or (root/'usr/lib/gdk-pixbuf-loaders').exists() or (root/'usr/bin/gdk-pixbuf-query-loaders').exists():
        if not pixbuf:failures.append('Bundled GdkPixbuf lacks matching module provenance')
        else:
            recorded=set()
            for record in pixbuf.get('files',[]):
                path=(root/record['path']).resolve();recorded.add(path)
                if not path.is_relative_to(root) or not path.is_file() or not elf(path):
                    failures.append('Invalid GdkPixbuf provenance path '+record['path'])
                elif sha(path)!=record.get('sha256') or not record.get('origin') or not record.get('sha256_before_relocation'):
                    failures.append('GdkPixbuf provenance/hash mismatch '+record['path'])
            expected=set((root/'usr/lib/gdk-pixbuf-loaders').glob('*.so'))|{root/'usr/bin/gdk-pixbuf-query-loaders'}
            if recorded!=expected:failures.append('GdkPixbuf provenance does not cover packaged modules/query tool')
        try:
            pixbuf_cache=validate_gdk_pixbuf_cache(root,env)
        except (ValueError,OSError) as error:
            failures.append(str(error));pixbuf_cache=None
    else:pixbuf_cache=None
    if sha(root/'usr/bin/colosseum')!=meta['binary_sha256']:failures.append('Binary identity mismatch')
    maximum={k:max(v,key=lambda x:tuple(map(int,x.split('.')))) if v else None for k,v in required.items()}
    report={'status':'FAIL' if failures else 'PASS','failures':failures,'source_commit':meta['source_commit'],'executable_sha256':meta['binary_sha256'],'qml_fingerprint':fingerprint,'elf_count':len(files),'required_symbol_versions_max':maximum,'external_system_libraries':external,'files':files}
    report['gdk_pixbuf_cache']=pixbuf_cache
    a.report.write_text(json.dumps(report,indent=2)+'\n')
    compact={k:v for k,v in report.items() if k!='files'}
    (root/'package-check.json').write_text(json.dumps(compact,indent=2)+'\n')
    print(json.dumps({k:v for k,v in report.items() if k!='files'},indent=2));return bool(failures)
if __name__=='__main__':raise SystemExit(main())
