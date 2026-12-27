"""Signs the iPhone version of GeoFly with this Mac's Xcode account and installs it.

Prints JSON lines: {"step": text}, then {"done": true, "expires": ISO time, "trust": bool}
or {"error": code, "message": text}. Never sees the Apple ID password: Xcode holds it.
"""

import argparse
import datetime as dt
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

BUNDLE = "io.github.richard-yq.geofly"
SUPPORT = Path.home() / "Library/Application Support/GeoFly"
WORK = Path.home() / "Library/Caches/GeoFly/iphone"
PROFILES = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
XCODE = Path("/Applications/Xcode.app/Contents/Developer")


class Problem(Exception):
    def __init__(self, code, message):
        super().__init__(message)
        self.code, self.message = code, message


def say(**event):
    print(json.dumps(event, ensure_ascii=False), flush=True)


def run(*command, timeout=60):
    """Exit code and combined output. A timeout counts as a failure."""
    print("$", *command[:4], file=sys.stderr, flush=True)
    try:
        done = subprocess.run([str(c) for c in command], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              stdin=subprocess.DEVNULL, timeout=timeout)
    except (subprocess.TimeoutExpired, FileNotFoundError) as e:
        print(repr(e), file=sys.stderr, flush=True)
        return 1, type(e).__name__
    text = done.stdout.decode(errors="replace")
    if done.returncode:
        print(text[-4000:], file=sys.stderr, flush=True)
    return done.returncode, text


# Checks

def check_xcode():
    code, path = run("xcode-select", "-p")
    if (code or "CommandLineTools" in path) and XCODE.exists():
        os.environ["DEVELOPER_DIR"] = str(XCODE)
    code, text = run("xcodebuild", "-showsdks")
    if code:
        if "license" in text or XCODE.exists():
            raise Problem("xcode", "請先打開一次 Xcode，同意條款並完成安裝，再試一次。")
        raise Problem("xcode", "需要 Xcode 才能安裝到 iPhone。請到 App Store 下載免費的 Xcode，打開一次後再試。")
    if "iphoneos" not in text:
        raise Problem("xcode", "Xcode 少了 iOS 元件。請打開 Xcode › Settings › Components 安裝 iOS。")


def pick_team(preferences):
    """The signing team to use; a paid one lasts a year, a free one seven days."""
    teams = [t for group in preferences.get("IDEProvisioningTeamByIdentifier", {}).values() for t in group]
    teams = [t for t in teams if t.get("teamID")]
    if not teams:
        raise Problem("account", "請在 Xcode › Settings › Accounts 登入你的 Apple ID（免費的就可以），再試一次。")
    return min(teams, key=lambda t: bool(t.get("isFreeProvisioningTeam")))["teamID"]


def read_team():
    code, text = run("defaults", "export", "com.apple.dt.Xcode", "-")
    return pick_team({} if code else plistlib.loads(text.encode()))


def find_device(listing, udid):
    for device in listing.get("result", {}).get("devices", []):
        if device.get("hardwareProperties", {}).get("udid") == udid:
            if device.get("deviceProperties", {}).get("developerModeStatus") == "disabled":
                raise Problem("devmode", "請在 iPhone 的「設定 › 隱私權與安全性」開啟開發者模式。")
            if device.get("connectionProperties", {}).get("tunnelState") != "unavailable":
                return device
    raise Problem("device", "找不到這支 iPhone。請解鎖手機並接上傳輸線，或確認在同一個 Wi‑Fi。")


def check_device(udid):
    listing = WORK / "devices.json"
    for attempt in range(3):
        run("xcrun", "devicectl", "list", "devices", "--json-output", listing, timeout=30)
        try:
            return find_device(json.loads(listing.read_text()), udid)
        except (Problem, OSError, ValueError) as e:
            if attempt == 2 or getattr(e, "code", "") == "devmode":
                raise e if isinstance(e, Problem) else Problem("device", "Xcode 讀不到 iPhone，請重新接上傳輸線。")
            time.sleep(2)


# Phone

def app_files(udid, bundle, folder):
    return run("xcrun", "devicectl", "device", "info", "files", "--device", udid, "--domain-type", "appDataContainer",
               "--domain-identifier", bundle, "--subdirectory", folder, timeout=30)


def bundle_for(udid, team):
    """Apple lets only one team own an identifier, so each team gets its own.
    An app that is already installed under the plain one keeps it, and its data."""
    code, text = run("xcrun", "devicectl", "device", "info", "apps", "--device", udid, "--bundle-id", BUNDLE, timeout=30)
    return BUNDLE if not code and BUNDLE in text else f"{BUNDLE}.{team.lower()}"


def pair(udid, tool):
    """Returns the pairing file, and whether it is new."""
    folder = SUPPORT / "pairings"
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    file = folder / f"{udid}.pairing"
    if file.exists():
        return file, False
    say(step="和 iPhone 配對")
    code, text = run(tool, "pair", udid, file, timeout=45)
    if code:
        if "not connected by USB" in text:
            raise Problem("usb", "第一次安裝需要傳輸線。請接上 iPhone 並解鎖，再試一次。")
        raise Problem("pair", "配對失敗。請解鎖 iPhone，重新接上傳輸線再試一次。")
    return file, True


# Signing

def profile_of(data):
    """The property list inside a signed provisioning profile."""
    start, end = data.find(b"<?xml"), data.find(b"</plist>")
    return plistlib.loads(data[start:end + 8]) if 0 <= start < end else {}


def drop_old_profiles(app_id, folder=PROFILES):
    """Xcode reuses a profile until it expires. Removing ours, and only ours, makes it fetch a fresh one."""
    for file in folder.glob("*.mobileprovision"):
        try:
            if profile_of(file.read_bytes()).get("Entitlements", {}).get("application-identifier") == app_id:
                file.unlink()
        except Exception as e:  # unreadable, so certainly not ours
            print(file.name, repr(e), file=sys.stderr)


def explain_build(text):
    if re.search(r"No Accounts|No signing certificate|session has expired|Unable to log in|authenticate", text, re.I):
        return Problem("account", "Xcode 的 Apple ID 需要重新登入。請打開 Xcode › Settings › Accounts。")
    if re.search(r"maximum App ID limit|maximum number of (apps|App IDs)", text, re.I):
        return Problem("limit", "免費 Apple ID 每週能登記的 App 已達上限，請過幾天再試。")
    if "errSecInternalComponent" in text or "User interaction is not allowed" in text:
        return Problem("keychain", "macOS 沒有允許使用簽章金鑰。再試一次，跳出鑰匙圈視窗時請按「永遠允許」。")
    if "requires a Mac" in text or "Unable to find a destination" in text or "is not available" in text and "Developer Mode" in text:
        return Problem("device", "Xcode 還沒準備好這支 iPhone。請打開 Xcode，接上手機等它準備完成。")
    return Problem("build", "簽章失敗，詳情請看記錄檔。")


def build(source, udid, team, bundle):
    project = WORK / "source"
    shutil.rmtree(project, ignore_errors=True)
    shutil.copytree(source, project)
    drop_old_profiles(f"{team}.{bundle}")
    products = WORK / "build"
    code, text = run(
        "xcodebuild", "-project", project / "ios/GeoFly.xcodeproj", "-scheme", "GeoFly", "-configuration", "Release",
        "-destination", f"id={udid}", "-derivedDataPath", products, f"DEVELOPMENT_TEAM={team}",
        f"PRODUCT_BUNDLE_IDENTIFIER={bundle}", "-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration",
        "build", timeout=600)
    if code:
        raise explain_build(text)
    app = products / "Build/Products/Release-iphoneos/GeoFly.app"
    expires = profile_of((app / "embedded.mobileprovision").read_bytes())["ExpirationDate"]
    return app, expires.replace(tzinfo=dt.timezone.utc)


def install(udid, app):
    text = ""
    for attempt in range(3):  # Wi-Fi installs sometimes lose the connection once.
        code, text = run("xcrun", "devicectl", "device", "install", "app", "--device", udid, app, timeout=180)
        if not code:
            return
        if "0xe8008" in text or "ApplicationVerificationFailed" in text:
            break
        time.sleep(3)
    if "maximum number of installed apps" in text or "0xe8008021" in text:
        raise Problem("limit", "免費 Apple ID 最多同時安裝 3 個自簽 App，請先從 iPhone 刪除一個。")
    raise Problem("install", "安裝沒有完成。請解鎖 iPhone 後再試；用傳輸線會比較穩定。")


def send_pairing(udid, bundle, file, new):
    code, text = app_files(udid, bundle, "Library/Application Support")
    if not new and not code and "phone.pairing" in text:
        return
    code, _ = run("xcrun", "devicectl", "device", "copy", "to", "--device", udid, "--domain-type", "appDataContainer",
                  "--domain-identifier", bundle, "--source", file, "--destination", "Documents/GeoFly.pairing", timeout=60)
    if code:
        raise Problem("pair", "App 已安裝，但配對檔沒有放進去。請再按一次安裝。")


def launch(udid, bundle):
    """Opens the app. Returns True when the user still has to trust the signature."""
    code, text = run("xcrun", "devicectl", "device", "process", "launch", "--terminate-existing", "--device", udid, bundle, timeout=40)
    return bool(code) and "explicitly trusted" in text


def is_running(udid):
    code, text = run("xcrun", "devicectl", "device", "info", "processes", "--device", udid, timeout=30)
    return bool(code) or "/GeoFly.app/GeoFly" in text


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--udid", required=True)
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--pair-tool", required=True, type=Path)
    parser.add_argument("--renew", action="store_true", help="quiet renewal: never interrupts a running app")
    args = parser.parse_args()
    WORK.mkdir(parents=True, exist_ok=True)
    try:
        say(step="檢查 Xcode")
        check_xcode()
        team = read_team()
        say(step="尋找 iPhone")
        check_device(args.udid)
        if args.renew and is_running(args.udid):
            raise Problem("busy", "iPhone 上的 GeoFly 正在使用，稍後再續簽。")
        bundle = bundle_for(args.udid, team)
        pairing, new = pair(args.udid, args.pair_tool)
        say(step="簽章")
        app, expires = build(args.source, args.udid, team, bundle)
        say(step="安裝到 iPhone")
        install(args.udid, app)
        send_pairing(args.udid, bundle, pairing, new)
        trust = False if args.renew else launch(args.udid, bundle)
        say(done=True, expires=expires.isoformat(), trust=trust)
    except Problem as p:
        say(error=p.code, message=p.message)
        sys.exit(1)
    except Exception as e:
        print(repr(e), file=sys.stderr)
        say(error="unknown", message="安裝時發生問題，詳情請看記錄檔。")
        sys.exit(1)


if __name__ == "__main__":
    main()
