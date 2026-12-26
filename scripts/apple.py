#!/usr/bin/env python3
"""Zertifikat und Profil für genau einen Upload anlegen und danach wieder löschen.

Aufruf: apple.py anlegen | warten <Buildnummer> | aufraeumen
Gelöscht wird nur, was "anlegen" in diesem Lauf selbst erstellt hat.
"""
import base64, json, os, pathlib, subprocess, sys, time, urllib.error, urllib.parse, urllib.request

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = "de.c2fan.vega"
TMP = pathlib.Path(os.environ.get("RUNNER_TEMP", "/tmp"))
STATE = TMP / "apple-state.json"
KEY = TMP / "AuthKey.p8"


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der):
    """ECDSA-Signatur von DER in das Format r||s umwandeln."""
    pos = 2 if der[1] < 0x80 else 3
    out = b""
    for _ in range(2):
        length = der[pos + 1]
        out += der[pos + 2:pos + 2 + length].lstrip(b"\0").rjust(32, b"\0")
        pos += 2 + length
    return out


def token():
    now = int(time.time())
    head = {"alg": "ES256", "kid": os.environ["KEY_ID"].strip(), "typ": "JWT"}
    body = {"iss": os.environ["ISSUER_ID"].strip(), "iat": now - 10, "exp": now + 600, "aud": "appstoreconnect-v1"}
    text = b64(json.dumps(head).encode()) + "." + b64(json.dumps(body).encode())
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", str(KEY)], input=text.encode(),
                         stdout=subprocess.PIPE, check=True).stdout
    return text + "." + b64(der_to_raw(der))


def call(method, path, body=None):
    request = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=60) as answer:
            data = answer.read()
            return json.loads(data) if data else {}
    except urllib.error.HTTPError as error:
        try:
            text = "; ".join(f"{e.get('title')}: {e.get('detail')}" for e in json.loads(error.read())["errors"])
        except Exception:
            text = "keine Details"
        raise SystemExit(f"error: Apple {method} {path.split('?')[0]} -> {error.code} {text}")


def save(**new):
    state = json.loads(STATE.read_text()) if STATE.exists() else {}
    state.update(new)
    STATE.write_text(json.dumps(state))


def create():
    query = urllib.parse.urlencode({"filter[identifier]": BUNDLE, "limit": 200})
    ids = [b["id"] for b in call("GET", "/bundleIds?" + query)["data"] if b["attributes"]["identifier"] == BUNDLE]
    if not ids:
        raise SystemExit(f"error: Die App-ID {BUNDLE} gibt es im Entwicklerkonto nicht.")
    csr = (TMP / "dist.csr").read_text()
    cert = call("POST", "/certificates", {"data": {"type": "certificates", "attributes": {
        "certificateType": "DISTRIBUTION", "csrContent": csr}}})["data"]
    save(certificate=cert["id"])
    (TMP / "dist.cer").write_bytes(base64.b64decode(cert["attributes"]["certificateContent"]))
    name = "Vega CI " + os.environ.get("GITHUB_RUN_ID", str(int(time.time())))
    profile = call("POST", "/profiles", {"data": {
        "type": "profiles", "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": ids[0]}},
                          "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]}}}})["data"]
    save(profile=profile["id"])
    content = base64.b64decode(profile["attributes"]["profileContent"])
    for folder in ("Library/Developer/Xcode/UserData/Provisioning Profiles", "Library/MobileDevice/Provisioning Profiles"):
        target = pathlib.Path.home() / folder
        target.mkdir(parents=True, exist_ok=True)
        (target / (profile["attributes"]["uuid"] + ".mobileprovision")).write_bytes(content)
    (TMP / "profile-name").write_text(name)
    print("Zertifikat und Profil angelegt.")


def wait(version):
    """Wartet, bis Apple den Build verarbeitet hat, höchstens 20 Minuten."""
    apps = call("GET", "/apps?" + urllib.parse.urlencode({"filter[bundleId]": BUNDLE}))["data"]
    app = next(a["id"] for a in apps if a["attributes"]["bundleId"] == BUNDLE)
    groups = call("GET", f"/apps/{app}/betaGroups")["data"]
    internal = [g for g in groups if g["attributes"].get("isInternalGroup")]
    print("STATUS interne Gruppen:", len(internal), "davon automatisch:",
          sum(bool(g["attributes"].get("hasAccessToAllBuilds")) for g in internal))
    query = urllib.parse.urlencode({"filter[app]": app, "filter[version]": version})
    state = "NICHT_SICHTBAR"
    for _ in range(40):
        found = call("GET", "/builds?" + query)["data"]
        state = found[0]["attributes"]["processingState"] if found else state
        print("STATUS Build", version, state, flush=True)
        if state == "VALID":
            return
        if state in ("INVALID", "FAILED"):
            raise SystemExit("error: Apple hat den Build bei der Verarbeitung abgelehnt.")
        time.sleep(30)
    print("STATUS Apple verarbeitet den Build noch.")


def cleanup():
    state = json.loads(STATE.read_text()) if STATE.exists() else {}
    problems = []
    for kind, path in (("profile", "/profiles/"), ("certificate", "/certificates/")):
        if kind in state:
            try:
                call("DELETE", path + state[kind])
                print("Gelöscht:", kind)
            except SystemExit as error:
                problems.append(str(error))
    if problems:
        raise SystemExit("\n".join(problems))


if __name__ == "__main__":
    {"anlegen": create, "aufraeumen": cleanup, "warten": lambda: wait(sys.argv[2])}[sys.argv[1]]()
