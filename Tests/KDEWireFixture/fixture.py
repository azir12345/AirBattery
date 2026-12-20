"""Loopback-only Android KDE v8 counterpart for Plus integration tests."""
import argparse
import hashlib
import json
import socket
import ssl
import subprocess
import tempfile
import time
from pathlib import Path

ID = "f17e0000000040008000000000000001"
def box(t, body):
    return {"id": int(time.time() * 1000), "type": t, "body": body}
def frame(t, body):
    return json.dumps(box(t, body), separators=(",", ":")).encode() + b"\n"
def read(stream):
    data = stream.readline(65537)
    assert data and len(data) <= 65536 and data.endswith(b"\n"), "invalid frame"
    return json.loads(data)
def read_plain(conn):
    out = bytearray()
    while len(out) < 65536:
        v = conn.recv(1)
        assert v, "socket closed before identity"
        out.extend(v)
        if v == b"\n":
            return json.loads(out)
    raise AssertionError("identity too large")
def openssl(*cmd, data=None):
    return subprocess.run(["/usr/bin/openssl", *cmd], input=data, capture_output=True, check=True).stdout
def spki(der):
    return openssl("pkey","-pubin","-outform","DER", data=openssl("x509","-inform","DER","-pubkey","-noout",data=der))
def identities(mac_id=None):
    d = {"deviceId": ID, "deviceName": "Synthetic Android", "deviceType": "phone",
         "protocolVersion": 8, "incomingCapabilities": ["kdeconnect.battery.request"],
         "outgoingCapabilities": ["kdeconnect.battery"]}
    return dict(d, targetDeviceId=mac_id,targetProtocolVersion=8) if mac_id else d
def battery(conn, level, plugged):
    conn.sendall(frame("kdeconnect.battery",{"currentCharge": level, "isCharging": plugged, "thresholdEvent": 0}))
def main():
    p=argparse.ArgumentParser()
    p.add_argument("--port", type=int, default=1763)
    p.add_argument("--direction", choices=["plus", "android"], default="plus")
    a=p.parse_args()
    with tempfile.TemporaryDirectory() as td, socket.socket() as s:
        td=Path(td); key=td/"phone.key"; crt=td/"phone.crt"
        openssl("ecparam","-name","prime256v1","-genkey","-noout","-out",str(key))
        openssl("req","-x509","-new","-sha256","-key",str(key),"-out",str(crt),"-days","1","-subj","/CN="+ID)
        pem=crt.read_text()
        phone_der=ssl.PEM_cert_to_DER_cert(pem)
        ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        ctx.check_hostname=False;ctx.verify_mode=ssl.CERT_NONE
        ctx.minimum_version=ssl.TLSVersion.TLSv1_2
        ctx.load_cert_chain(str(crt),str(key))
        s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
        s.bind(("127.0.0.1",a.port));s.listen(1);s.settimeout(10)
        print("READY",flush=True)
        conn,_=s.accept()
        with conn:
            conn.settimeout(8)
            raw=read_plain(conn)
            assert raw["type"]=="kdeconnect.identity" and raw["body"]["protocolVersion"]==8,raw
            # Protocol reverses TLS role relative to TCP: Android TCP acceptor is TLS client.
            with ctx.wrap_socket(conn) as tls, tls.makefile("rb") as messages:
                mac_der=tls.getpeercert(binary_form=True)
                tls.sendall(frame("kdeconnect.identity", identities()))
                secure=read(messages)
                assert secure["type"]=="kdeconnect.identity" and secure["body"]["deviceId"]==raw["body"]["deviceId"],secure
                assert secure["body"]["deviceName"].startswith("AirBattery Plus · ")
                assert secure["body"].get("incomingCapabilities")==["kdeconnect.battery"],secure
                assert not any("clipboard" in str(c) or "notification" in str(c) for c in secure["body"].get("outgoingCapabilities",[])),secure
                # This unsolicited packet must not reach any paired battery observer.
                battery(tls,99,True)
                if a.direction=="plus":
                    pair=read(messages)
                    assert pair["type"]=="kdeconnect.pair" and pair["body"]["pair"] is True,pair
                    ts=pair["body"]["timestamp"]
                else:
                    ts=int(time.time())
                    tls.sendall(frame("kdeconnect.pair",{"pair":True,"timestamp":ts}))
                code=hashlib.sha256(b"".join(sorted([spki(mac_der),spki(phone_der)],reverse=True))+str(ts).encode()).hexdigest()[:8].upper()
                print("EXPECTED "+code,flush=True)
                if a.direction=="plus":
                    tls.sendall(frame("kdeconnect.pair",{"pair":True}))
                else:
                    pair=read(messages)
                    assert pair["type"]=="kdeconnect.pair" and pair["body"]["pair"] is True,pair
                battery(tls,67,False)
                time.sleep(0.35)
                battery(tls,100,True)
                time.sleep(0.35)
                battery(tls,101,True)
                time.sleep(0.4)
                print("PEER_OK",flush=True)
if __name__=="__main__": main()
