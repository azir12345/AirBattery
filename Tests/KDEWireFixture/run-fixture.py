"""Runs the transport fixture in each direction; compares independent pairing codes."""
import argparse
import re
import subprocess
import sys
import tempfile
from pathlib import Path
here = Path(__file__).resolve().parent
p=argparse.ArgumentParser()
p.add_argument('transport')
a=p.parse_args()
build = tempfile.TemporaryDirectory(); executable = Path(build.name) / "transport-fixture"
subprocess.run(['swiftc','-D','KDE_FIXTURE',a.transport,str(here/'main.swift'),'-o',str(executable)],check=True)
for i,direction in enumerate(('plus','android'),start=1762):
    with subprocess.Popen([sys.executable,str(here/'fixture.py'),'--direction',direction,'--port',str(i)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True) as peer:
        try:
            assert peer.stdout.readline().strip()=='READY', 'fixture failed to start'
            app=subprocess.run([str(executable),'--'+direction,str(i)],capture_output=True,text=True,timeout=15)
            remote=peer.stdout.read()
            assert peer.wait(timeout=6)==0,remote
        finally:
            if peer.poll() is None: peer.kill()
    print(app.stdout+app.stderr+remote,end='')
    assert app.returncode==0 and 'PLUS_OK' in app.stdout and 'PEER_OK' in remote,direction
    assert re.findall(r'^CODE ([A-F0-9]{8})$',app.stdout,re.M)==re.findall(r'^EXPECTED ([A-F0-9]{8})$',remote,re.M),direction
    assert 'BATTERY 67 Optional(false)' in app.stdout and 'BATTERY 100 Optional(true)' in app.stdout,direction
    print(direction+'-initiated v8 pairing: PASS')
