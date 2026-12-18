#!/usr/bin/env python3
"""Build with an existing identity and install on exactly one configured iPhone."""

import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
DERIVED_DATA = BUILD / "Device"
APP = DERIVED_DATA / "Build/Products/Release-iphoneos/HealthSync.app"
PROFILES = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
HEALTH = "com.apple.developer.healthkit"


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def execute(*cmd, timeout=40, log=None):
    try:
        result = subprocess.run(cmd, cwd=ROOT, capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        raise SystemExit(f"{cmd[0]} timed out.") from None
    if log:
        (BUILD / log).write_bytes(result.stdout + result.stderr)
    if result.returncode:
        reason = (result.stderr + result.stdout).lower()
        if b"locked" in reason or b"1016" in reason:
            raise SystemExit("Unlock the configured iPhone and try again.")
        hint = f" Check build/{log} locally." if log else ""
        raise SystemExit(f"{cmd[0]} failed.{hint}")
    return result.stdout


def device(*args):
    raw = execute("xcrun", "devicectl", *args, "--timeout", "22", "--json-output", "/dev/stdout")
    try:
        return json.JSONDecoder().raw_decode(raw[raw.index(b"{"):].decode())[0]["result"]
    except (ValueError, KeyError):
        raise SystemExit("Could not verify the device response.") from None


def config(directory=None):
    directory = directory or ROOT / "Config"
    values = {}
    for name in ("local.xcconfig", "device.env"):
        file = directory / name
        require(file.is_file(), f"Missing Config/{name}. Start with {name}.example.")
        for line in file.read_text().splitlines():
            if not line.strip() or line.strip().startswith(("#", "//")):
                continue
            key, sep, value = (part.strip() for part in line.partition("="))
            require(sep and key and value and key not in values, f"Invalid or repeated setting in {name}.")
            values[key] = value

    patterns = {
        "DEVICE_ID": r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40}",
        "DEVICE_PRODUCT_TYPE": r"iPhone[0-9]+,[0-9]+",
        "DEVELOPMENT_TEAM": r"[A-Z0-9]{10}",
        "HEALTH_BUNDLE_ID": r"[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+",
        "HEALTH_PROFILE": r"[^\r\n]+",
        "GOOGLE_CLIENT_ID": r"[0-9]+-[A-Za-z0-9-]+\.apps\.googleusercontent\.com",
        "DRIVE_OWNER_HASH": r"[0-9a-f]{64}",
    }
    for key, pattern in patterns.items():
        require(re.fullmatch(pattern, values.get(key, "")), f"Invalid or missing {key}.")
    require(values["HEALTH_BUNDLE_ID"] != "org.example.HealthSync", "Supply your own bundle ID.")
    callback = ".".join(reversed(values["GOOGLE_CLIENT_ID"].split(".")))
    require(callback == values.get("GOOGLE_REVERSED_CLIENT_ID"), "OAuth callback scheme mismatch.")
    return values


def target(cfg):
    udid = cfg["DEVICE_ID"]
    devices = device("list", "devices")["devices"]
    paired = []
    for entry in devices:
        hardware = entry.get("hardwareProperties", {})
        if (hardware.get("udid") == udid
                and hardware.get("productType") == cfg["DEVICE_PRODUCT_TYPE"]
                and hardware.get("reality") == "physical"
                and entry.get("connectionProperties", {}).get("pairingState") == "paired"):
            paired.append(entry)
    require(len(paired) == 1, "Expected exactly one paired iPhone matching Config/device.env.")
    props = paired[0]["deviceProperties"]
    require(props.get("developerModeStatus") == "enabled", "Developer Mode is required.")
    bundle = cfg["HEALTH_BUNDLE_ID"]
    apps = device("device", "info", "apps", "--device", udid, "--bundle-id", bundle)["apps"]
    installed = [(app["version"], app["bundleVersion"]) for app in apps if app["bundleIdentifier"] == bundle]
    print("Health Sync installed:", installed or "no", flush=True)
    return installed


def matches(doc, cfg):
    ent = doc.get("Entitlements", {})
    team = cfg["DEVELOPMENT_TEAM"]
    # plistlib decodes profile dates as naive UTC.
    now = datetime.now(timezone.utc).replace(tzinfo=None)
    return (doc.get("Name") == cfg["HEALTH_PROFILE"]
            and doc.get("TeamIdentifier") == [team]
            and doc.get("ProvisionedDevices") == [cfg["DEVICE_ID"]]
            and doc.get("ExpirationDate", datetime.min) > now + timedelta(minutes=30)
            and ent.get("application-identifier") == team + "." + cfg["HEALTH_BUNDLE_ID"]
            and ent.get(HEALTH) is True and ent.get("get-task-allow") is True
            and len(doc.get("DeveloperCertificates", [])) == 1)


def decode(path):
    return plistlib.loads(execute("security", "cms", "-D", "-i", path))


def signing(cfg):
    identities = execute("security", "find-identity", "-v", "-p", "codesigning").decode().splitlines()
    candidates = []
    for path in PROFILES.glob("*.mobileprovision"):
        try:
            doc = decode(path)
        except (SystemExit, plistlib.InvalidFileException):
            continue
        if matches(doc, cfg):
            # Match the fingerprint printed by macOS security. The private key stays in Keychain.
            digest = hashlib.sha1(doc["DeveloperCertificates"][0]).hexdigest().upper()
            if any(digest in line and "Apple Development:" in line for line in identities):
                candidates.append((doc["ExpirationDate"], doc["UUID"], digest))
    require(candidates, "No matching development profile with HealthKit and an existing identity.")
    return max(candidates)


def signed_entitlements(raw):
    if raw.lstrip().startswith((b"<", b"bplist")):
        return plistlib.loads(raw)
    # Recent codesign versions can display DER entitlements as typed entries.
    entries = re.findall(r"\[Key\] ([^\n]+)\s+\[Value\]\s+\[(Bool|String)\] ([^\n]+)", raw.decode())
    return {key: value == "true" if kind == "Bool" else value for key, kind, value in entries}


def verify(cfg, uuid, identity):
    execute("codesign", "--verify", "--strict", "--deep", APP)
    doc = decode(APP / "embedded.mobileprovision")
    require(matches(doc, cfg) and doc["UUID"] == uuid, "Embedded profile mismatch.")
    ent = signed_entitlements(execute("codesign", "-d", "--entitlements", "-", APP))
    bundle = cfg["HEALTH_BUNDLE_ID"]
    require(ent.get(HEALTH) is True and ent.get("get-task-allow") is True
            and ent.get("application-identifier") == cfg["DEVELOPMENT_TEAM"] + "." + bundle
            and ent.get("com.apple.developer.team-identifier") == cfg["DEVELOPMENT_TEAM"],
            "Signed entitlements do not match.")
    with tempfile.TemporaryDirectory(dir=BUILD) as tmp:
        prefix = tmp + "/cert"
        execute("codesign", "-d", "--extract-certificates=" + prefix, APP)
        leaf = Path(prefix + "0").read_bytes()
        require(leaf in doc["DeveloperCertificates"] and hashlib.sha1(leaf).hexdigest().upper() == identity,
                "Signing identity mismatch.")
        print(execute("openssl", "x509", "-inform", "der", "-in", prefix + "0", "-noout", "-enddate").decode().strip())
    info = plistlib.loads((APP / "Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == bundle and info["GIDClientID"] == cfg["GOOGLE_CLIENT_ID"]
            and info["CFBundleURLTypes"][0]["CFBundleURLSchemes"] == [cfg["GOOGLE_REVERSED_CLIENT_ID"]]
            and info["HealthSyncOwnerHash"] == cfg["DRIVE_OWNER_HASH"], "App or OAuth configuration mismatch.")
    require(info.get("BGTaskSchedulerPermittedIdentifiers") == [bundle + ".refresh"]
            and "fetch" in info.get("UIBackgroundModes", [])
            and (APP / "Metadata.appintents/extract.actionsdata").is_file(), "Missing refresh or App Intent metadata.")
    print("Verified signature, HealthKit, device, OAuth, owner, refresh and App Intent metadata.", flush=True)
    return (info["CFBundleShortVersionString"], info["CFBundleVersion"])


def build(uuid, identity):
    execute("make", "project")
    execute("xcodebuild", "-project", "HealthSync.xcodeproj", "-scheme", "HealthSync", "-configuration", "Release",
            "-destination", "generic/platform=iOS", "-derivedDataPath", DERIVED_DATA,
            "-clonedSourcePackagesDirPath", BUILD / "Packages", "-disableAutomaticPackageResolution",
            "-skipPackageUpdates", "HEALTH_IDENTITY=" + identity, "HEALTH_PROFILE=" + uuid,
            "build", timeout=600, log="device-build.log")


def read_status(cfg):
    """Read only the app's diagnostic summary, separate from its private queue."""
    keys = ("build", "accountReady", "readableTypes", "pending", "finished", "lastTrigger",
            "lastSuccess", "lastError", "running", "uploadedDays", "reauth", "lastCheck",
            "checkedAt", "outcome", "refreshScheduled")
    with tempfile.TemporaryDirectory(dir=BUILD) as tmp:
        dest = Path(tmp) / "status.json"
        device("device", "copy", "from", "--device", cfg["DEVICE_ID"], "--domain-type", "appDataContainer",
               "--domain-identifier", cfg["HEALTH_BUNDLE_ID"], "--source", "Library/Caches/healthsync-status.json",
               "--destination", str(dest))
        status = json.loads(dest.read_bytes())
    return {k: status[k] for k in keys if k in status}


def require_idle(cfg):
    result = device("device", "info", "processes", "--device", cfg["DEVICE_ID"], "--search", "HealthSync")
    rows = result.get("runningProcesses")
    require(isinstance(rows, list), "Cannot verify running processes.")
    if rows:
        require(read_status(cfg).get("running") is False, "Wait for the current sync to finish or pause it.")


def main():
    os.umask(0o077)
    BUILD.mkdir(exist_ok=True)
    parser = argparse.ArgumentParser(description=__doc__)
    for option, help_text in {
        "build": "Build and verify a signed app without installing it.",
        "install": "Build, verify and install in place.",
        "launch": "Open the app on the configured phone.",
        "check": "Verify the profile, identity and target phone.",
        "status": "Read a redacted summary from the app.",
        "reuse": "Verify an existing build instead of compiling again.",
    }.items():
        parser.add_argument("--" + option, action="store_true", help=help_text)
    args = parser.parse_args()
    if args.reuse and not (args.build or args.install):
        parser.error("--reuse requires --build or --install")
    cfg = config()
    udid = cfg["DEVICE_ID"]
    expires, uuid, identity = signing(cfg)
    print("Matched existing development identity. Profile expires", expires.date(), flush=True)
    if args.build or args.install:
        if not args.reuse:
            build(uuid, identity)
        version = verify(cfg, uuid, identity)
    if not args.build or args.install or args.check or args.launch or args.status:
        installed = target(cfg)
    if args.install:
        if installed:
            require_idle(cfg)
        execute("xcrun", "devicectl", "device", "install", "app", "--device", udid, APP,
                "--timeout", "90", timeout=100, log="install.log")
        installed = target(cfg)
        require(installed == [version], "Installed app version does not match the verified build.")
        print("Installed in place and verified the version.")
    if args.launch:
        device("device", "process", "launch", "--device", udid, cfg["HEALTH_BUNDLE_ID"])
        print("Launch request accepted.")
    if args.status:
        status = read_status(cfg)
        for _ in range(4):
            if not args.launch or (installed and status.get("build") == installed[0][1] and not status.get("running")):
                break
            time.sleep(1)
            status = read_status(cfg)
        print(status)


if __name__ == "__main__":
    main()
