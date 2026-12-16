from pathlib import Path
import subprocess, sys, tempfile
source=Path(sys.argv[1]).read_text()
source=source.replace('var path = try fm.url(\n      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)','var path = URL(fileURLWithPath: CommandLine.arguments[1])')
assert 'var path = URL(fileURLWithPath: CommandLine.arguments[1])' in source
extended=source+"""
let store = try KStore.url("identity")
try KStore.save(Data([11, 22, 33]), to: store)
let read = try KStore.read(store)
precondition(read == Data([11, 22, 33]))
var info = stat()
precondition(lstat(store.path, &info) == 0 && info.st_mode & 0o777 == 0o600)
precondition(lstat(store.deletingLastPathComponent().path, &info) == 0 && info.st_mode & 0o777 == 0o700)
print("production storage passed")
"""
with tempfile.TemporaryDirectory() as root:
    p=Path(root); file=p/'main.swift'; file.write_text(extended)
    subprocess.run(['swiftc','-suppress-warnings',str(file),'-o',str(p/'store-test')],check=True)
    for legacy in [False,True]:
        sandbox=p/str(legacy); sandbox.mkdir(mode=0o700)
        if legacy:
            child=sandbox/'AirBattery'/'KDEBattery';child.mkdir(parents=True);child.chmod(0o254)
        r=subprocess.run([str(p/'store-test'),str(sandbox)],capture_output=True)
        if r.returncode:
            print("storage failed; fresh="+str(not legacy))
            sys.exit(1)
        assert b'production storage passed' in r.stdout
        print("storage passed; fresh="+str(not legacy))
