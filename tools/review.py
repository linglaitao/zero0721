"""Dedicated QA branch. Only export named game screenshots and diagnostic measurements."""
from pathlib import Path
# evidence run-53233309325
import io, json, zipfile, subprocess, re, hashlib
def gh(route):
    return subprocess.check_output(['gh','api','repos/linglaitao/zero0721/actions/'+route])

for row in Path('review.txt').read_text().splitlines():
    rid,kind=row.split()
    assert rid.isdecimal() and kind in ('ports-evidence','standalone-kiri','simulator-evidence','joblog')
    if kind=='joblog':
        import os
        raw=subprocess.check_output(['curl','-sSL','-H','Authorization: Bearer '+os.environ.get('GH_TOKEN',''),
            '-H','Accept: application/vnd.github+json',
            'https://api.github.com/repos/linglaitao/zero0721/actions/jobs/'+rid+'/logs'])
        dest=Path('docs/review')/('job'+rid); dest.mkdir(parents=True,exist_ok=True)
        lines=[]
        try:
            z=zipfile.ZipFile(io.BytesIO(raw))
            contents=[(f,z.read(f).decode(errors='replace')) for f in z.namelist()]
        except Exception:
            contents=[('raw',raw.decode(errors='replace'))]
        for f,text in contents:
            data=text.splitlines()
            lines.append('JOBFILE '+f[:80]+' lines='+str(len(data)))
            hits=[l for l in data if re.search(r'error|Error|ERROR|exit code|FAILED|Failed|failed|undefined|Undefined', l)]
            lines.extend('JOBERR '+l[:260] for l in hits[-120:])
            for i,l in enumerate(data):
                if 'Undefined symbols' in l:
                    lines.extend('JOBCONTEXT '+x[:260] for x in data[max(0,i-1):i+16])
            lines.extend('JOBTAIL '+l[:260] for l in data[-60:])
        (dest/'joblog.txt').write_text('\n'.join(lines)+'\n')
        continue
    meta=json.loads(gh('runs/'+rid))
    assert meta['head_repository']['full_name'].lower()=='linglaitao/zero0721'
    assert meta['head_branch'] in ['engine-integration','main'] and meta['event']=='push'
    records=json.loads(gh('runs/'+rid+'/artifacts'))['artifacts']
    dest=Path('docs/review')/rid
    dest.mkdir(parents=True,exist_ok=True)
    (dest/'artifacts.txt').write_text('\n'.join(f"{x['name']} {x['size_in_bytes']} {x['expired']} {x['id']}" for x in records)+'\n')
    digests=[rid,meta['head_sha'],kind]
    for x in records:
        if x['name']==kind: continue
        try:
            b=gh('artifacts/'+str(x['id'])+'/zip')
        except Exception as e:
            digests.append('ARTIFACT ERR '+x['name']+' '+str(e)[:120]); continue
        zz=zipfile.ZipFile(io.BytesIO(b))
        for f in zz.namelist():
            if f.endswith('xcode-tail.log'):
                digests.extend('XCODE['+x['name']+'] ' + l[:260] for l in zz.read(f).decode(errors='replace').splitlines()[-60:])
    artifact=next((x for x in records if x['name']==kind), None)
    if artifact is None:
        (dest/(kind+'.txt')).write_text('\n'.join(digests)+'\n')
        continue
    blob=gh('artifacts/'+str(artifact['id'])+'/zip')
    assert 'sha256:'+hashlib.sha256(blob).hexdigest()==artifact['digest']
    z=zipfile.ZipFile(io.BytesIO(blob))
    digests.append(artifact['digest'])
    if kind=='standalone-kiri':
        digests.extend('SKZIP '+(f[:120]) for f in z.namelist()[:60])
        for f in z.namelist():
            if f.endswith(('stdout.log','stderr.log')):
                digests.extend('SKLOG '+f+' '+l[:220] for l in z.read(f).decode(errors='replace').splitlines()[-40:])
    digests.extend('ZIP '+f for f in z.namelist() if f.startswith(('evidence/','shots/')) and not f.endswith('/'))
    def image(name,src):
        data=z.read(src)
        assert data.startswith(b'\x89PNG\r\n\x1a\n') and len(data)<12*1024*1024
        (dest/(name+'.png')).write_bytes(data)
    for f in z.namelist():
        if f == 'evidence/xcode-tail.log':
            digests.extend('XCODE ' + l[:260] for l in z.read(f).decode(errors='replace').splitlines()[-80:])
        if rid == '53272608352' and f.startswith('evidence/'):
            digests.append('ENTRY ' + f)
        if f=='scene.png':image('standalone',f)
        if f=='kiri.pcm-ok':digests.append('Kiri PCM marker '+str(len(z.read(f))))
        if f=='files.txt':
            digests.extend(Path(line).name for line in z.read(f).decode().splitlines() if line.endswith('.kdt'))
        if re.fullmatch(r'evidence/port-saves-ports-\d.txt',f):
            for line in z.read(f).decode().splitlines():
                name=Path(line.split()[-1]).name
                if name.endswith(('.save','.dat','.kdt','sound-pos','pcm-ok','branch')):
                    digests.append(' '.join(line.split()[:2])+' '+name)
        if re.fullmatch(r'evidence/light-\d.log',f):
            lines=z.read(f).decode(errors='replace').splitlines()
            hits=[l for l in lines if ('Speed dial' in l or 'XCTAssert' in l or 'speedDial' in l or 'Failed to' in l or 'error:' in l or 'native-night' in l)]
            digests.extend('LOG '+h[:260] for h in hits[-60:])
        if re.fullmatch(r'evidence/app-syslog-ports-\d\.txt',f):
            lines=z.read(f).decode(errors='replace').splitlines()
            digests.append(f+' lines='+str(len(lines)))
            if lines:
                digests.append('SYSFIRST '+lines[0][:160]); digests.append('SYSLAST '+lines[-1][:160])
                digests.append('SYSCNT '+' '.join(m+':'+str(sum(1 for l in lines if '2027-01-02 '+m in l)) for m in ['10:18','10:19','10:20','10:21','10:22','10:23','10:24','10:25','10:26']))
                digests.extend('SYSK '+h[:220] for h in lines if '2027-01-02 10:2' in h and ('install' in h or 'SpeedDial' in h or 'dial' in h or 'ZRKrkr' in h or 'Kiri' in h))
            hits=[l for l in lines if 'SpeedDial' in l or 'dialWindow' in l or 'overlayWindow' in l]
            digests.extend('SYS '+h[:260] for h in hits[-150:])
        if re.fullmatch(r'evidence/core-\d.log',f):
            lines=z.read(f).decode(errors='replace').splitlines()
            hits=[l for l in lines if ('error:' in l or 'XCTAssert' in l or 'failed' in l or 'Test Case' in l)]
            digests.extend('LOG '+h[:260] for h in hits[-60:])
        if re.fullmatch(r'evidence/(ports|light|dark|core)-\d.json',f):
            data=json.loads(z.read(f))
            digests.append(f+' '+str([data.get(k) for k in ('passedTests','failedTests','skippedTests')]))
        if re.fullmatch(r'evidence/ports-\d.log',f):
            lines=z.read(f).decode(errors='replace').splitlines()
            for line in lines:
                if '_DIFF ' in line:
                    digests.append(line[:230])
            hits=[l for l in lines if ('XCTAssert' in l or 'error:' in l or 'Speed dial' in l or 'dial' in l or 'Failed' in l or 'failed' in l or 'Test Case' in l)]
            digests.extend('LOG '+h[:260] for h in hits[-80:])
        if f.endswith('.ips'):
            d=json.loads(z.read(f).decode().split('\n',1)[1])
            frames=d['threads'][d['faultingThread']]['frames']
            digests.append('Stack: '+' / '.join(t.get('symbol','?')[:68] for t in frames[:22]))
        if re.fullmatch(r'shots/(?:ports|light|dark)-\d/manifest.json',f):
            for case in json.loads(z.read(f)):
                for item in case['attachments']:
                    name=item['suggestedHumanReadableName'].split('_')[0]
                    if not re.fullmatch(r'(renpy-[a-zA-Z0-9-]+|midnight|kag-[a-zA-Z0-9-]+|native-[a-zA-Z0-9-]+|dial-[a-zA-Z0-9-]+)',name):continue
                    if rid=='53080711846' and name not in ('renpy-04-before-save','renpy-06d-load-confirm-modal','renpy-07-after-load','kag-01-menu'):continue
                    file=item['exportedFileName']
                    if file.endswith('.png'):image(name,str(Path(f).parent/file))
    (dest/(kind+'.txt')).write_text('\n'.join(digests)+'\n')
