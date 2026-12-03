#!/usr/bin/env python3
"""Native macOS auto-renew daemon & CLI for VerraPad (iPadOS Personal Team).

Uses Apple's official Xcode toolchain (xcodebuild -allowProvisioningUpdates +
xcrun devicectl) and a user LaunchAgent so the 7-day Personal Team signature
renews silently over Wi-Fi (or USB) with zero third-party tools and full iOS
Keychain preservation.
"""

from __future__ import annotations

import argparse
import datetime as dt
import fcntl
import glob
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

LABEL = "com.verra.ipad.autorenew"
APP_SUPPORT_DIR = Path.home() / "Library" / "Application Support" / "Verra"
CACHE_DIR = Path.home() / "Library" / "Caches" / "VerraPadRenew"
LOG_DIR = Path.home() / "Library" / "Logs" / "Verra"
LAUNCH_AGENTS_DIR = Path.home() / "Library" / "LaunchAgents"

CONFIG_PATH = APP_SUPPORT_DIR / "ipad-autorenew.json"
STATE_PATH = APP_SUPPORT_DIR / "ipad-autorenew-state.json"
INSTALLED_BIN_DIR = APP_SUPPORT_DIR / "bin"
INSTALLED_SCRIPT_PATH = INSTALLED_BIN_DIR / "renew-ipad.py"
MIRROR_SRC_DIR = CACHE_DIR / "src"
LOCK_PATH = CACHE_DIR / "renew.lock"
LOG_PATH = LOG_DIR / "ipad-autorenew.log"
PLIST_PATH = LAUNCH_AGENTS_DIR / f"{LABEL}.plist"

PROVISIONING_DIRS = [
    Path.home() / "Library" / "Developer" / "Xcode" / "UserData" / "Provisioning Profiles",
    Path.home() / "Library" / "MobileDevice" / "Provisioning Profiles",
]

DEFAULT_RENEW_THRESHOLD_HOURS = 84.0   # 3.5 days remaining (leaves 3.5-day cushion)
FRESH_PROFILE_MIN_HOURS = 162.0        # 6.75 days remaining (avoid unnecessary Apple API calls)
LOW_WARNING_HOURS = 24.0               # warn if <24h left and iPad still offline
LOW_WARNING_COOLDOWN_HOURS = 12.0
ERROR_NOTIFY_COOLDOWN_HOURS = 6.0
MAX_LOG_BYTES = 2 * 1024 * 1024


def utc_now() -> dt.datetime:
    return dt.datetime.now(dt.timezone.utc)


def local_tz() -> dt.tzinfo:
    return dt.datetime.now().astimezone().tzinfo or dt.timezone.utc


def fmt_local(ts: dt.datetime | None) -> str:
    if ts is None:
        return "未知"
    if ts.tzinfo is None:
        ts = ts.replace(tzinfo=dt.timezone.utc)
    return ts.astimezone(local_tz()).strftime("%Y-%m-%d %H:%M")


def parse_iso(value: str | None) -> dt.datetime | None:
    if not value:
        return None
    try:
        parsed = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=dt.timezone.utc)
        return parsed.astimezone(dt.timezone.utc)
    except ValueError:
        return None


def log(msg: str) -> None:
    stamp = dt.datetime.now().astimezone().strftime("%Y-%m-%d %H:%M:%S")
    line = f"[{stamp}] {msg}"
    print(line, flush=True)
    try:
        LOG_DIR.mkdir(parents=True, exist_ok=True)
        if LOG_PATH.exists() and LOG_PATH.stat().st_size > MAX_LOG_BYTES:
            rotated = LOG_PATH.with_suffix(".log.1")
            if rotated.exists():
                rotated.unlink()
            LOG_PATH.rename(rotated)
        with LOG_PATH.open("a", encoding="utf-8") as fh:
            fh.write(line + "\n")
    except OSError:
        pass


def notify(subtitle: str, message: str, enabled: bool = True) -> None:
    if not enabled:
        return
    # Escape backslashes and double quotes for AppleScript string literals.
    def esc(s: str) -> str:
        return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ")

    script = (
        f'display notification "{esc(message)}" '
        f'with title "澄镜 VerraPad 自动续签" subtitle "{esc(subtitle)}"'
    )
    try:
        subprocess.run(
            ["osascript", "-e", script],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
            check=False,
        )
    except Exception:
        pass


def load_json(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return {}


def save_json(path: Path, data: dict[str, Any], mode: int = 0o600) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    os.chmod(tmp, mode)
    tmp.replace(path)


def default_ios_dir() -> Path:
    # In repo: verra/ios/scripts/renew-ipad.py -> parent is verra/ios
    return Path(__file__).resolve().parents[1]


def sync_runtime_mirror(ios_dir: Path) -> Path:
    """Copy script and VerraPad/VerraCore sources into ~/Library so launchd never hits ~/Documents TCC."""
    verra_pad_src = ios_dir / "VerraPad"
    packages_src = ios_dir / "Packages"
    if not (verra_pad_src / "VerraPad.xcodeproj").is_dir() or not packages_src.is_dir():
        raise RuntimeError(f"无效的 ios 源码目录：{ios_dir}")

    INSTALLED_BIN_DIR.mkdir(parents=True, exist_ok=True)
    script_src = Path(__file__).resolve()
    if script_src != INSTALLED_SCRIPT_PATH.resolve():
        shutil.copy2(script_src, INSTALLED_SCRIPT_PATH)
        os.chmod(INSTALLED_SCRIPT_PATH, 0o755)

    def ignore_junk(_directory: str, names: list[str]) -> set[str]:
        return {n for n in names if n in (".build", ".swiftpm", "xcuserdata", ".DS_Store", "DerivedData")}

    MIRROR_SRC_DIR.mkdir(parents=True, exist_ok=True)
    for sub in ("VerraPad", "Packages"):
        dst = MIRROR_SRC_DIR / sub
        if dst.exists():
            shutil.rmtree(dst)
        shutil.copytree(ios_dir / sub, dst, ignore=ignore_junk)

    return MIRROR_SRC_DIR / "VerraPad" / "VerraPad.xcodeproj"


def detect_xcode_installed() -> bool:
    try:
        proc = subprocess.run(
            ["xcode-select", "-p"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        return proc.returncode == 0 and "Xcode.app" in proc.stdout
    except Exception:
        return False


def detect_apple_teams() -> tuple[bool, list[dict[str, Any]]]:
    """Discover signed-in Apple accounts & Team IDs from Xcode prefs, keychain, and local profiles."""
    signed_in = False
    by_id: dict[str, dict[str, Any]] = {}

    def add_team(team_id: str, name: str = "", is_free: bool = True) -> None:
        tid = (team_id or "").strip()
        if not re.fullmatch(r"[A-Z0-9]{10}", tid):
            return
        if tid not in by_id:
            by_id[tid] = {
                "id": tid,
                "name": name.strip() or f"Personal Team ({tid[:4]}...)",
                "is_free": bool(is_free),
            }
        elif name and by_id[tid]["name"].startswith("Personal Team"):
            by_id[tid]["name"] = name.strip()

    def walk_team_objs(obj: Any) -> None:
        if isinstance(obj, dict):
            if "teamID" in obj and isinstance(obj["teamID"], str):
                add_team(
                    obj["teamID"],
                    str(obj.get("teamName") or ""),
                    bool(obj.get("isFreeProvisioningTeam", True)),
                )
            for v in obj.values():
                walk_team_objs(v)
        elif isinstance(obj, list):
            for item in obj:
                walk_team_objs(item)

    # 1. Xcode defaults
    try:
        proc = subprocess.run(
            ["defaults", "export", "com.apple.dt.Xcode", "-"],
            capture_output=True,
            timeout=5,
            check=False,
        )
        if proc.returncode == 0 and proc.stdout:
            pl = plistlib.loads(proc.stdout)
            acct_lists = pl.get("DVTDeveloperAccountManagerAppleIDLists")
            if isinstance(acct_lists, dict) and any(acct_lists.values()):
                signed_in = True
            for key in ("IDEProvisioningTeamByIdentifier", "IDEProvisioningTeams"):
                if key in pl:
                    walk_team_objs(pl[key])
    except Exception:
        pass

    # 2. Keychain Apple Development identities
    try:
        proc = subprocess.run(
            ["security", "find-identity", "-v", "-p", "codesigning"],
            capture_output=True,
            text=True,
            timeout=6,
            check=False,
        )
        if proc.returncode == 0:
            for m in re.finditer(r"Apple Development:[^\"(]*\(([A-Z0-9]{10})\)", proc.stdout):
                add_team(m.group(1), "Apple Development", True)
    except Exception:
        pass

    # 3. Existing local provisioning profiles
    for directory in PROVISIONING_DIRS:
        if not directory.is_dir():
            continue
        for p in sorted(glob.glob(str(directory / "*.mobileprovision")))[:20]:
            info = parse_mobileprovision(Path(p))
            if info and "." in info.get("appid", ""):
                prefix = info["appid"].split(".", 1)[0]
                add_team(prefix, "Local Provisioning Team", True)

    if by_id:
        signed_in = True
    return signed_in, list(by_id.values())


def configure_mirror_signing(mirror_project: Path, team_id: str, bundle_id: str) -> None:
    """Update DEVELOPMENT_TEAM and PRODUCT_BUNDLE_IDENTIFIER inside the cached mirror pbxproj only."""
    pbx = mirror_project / "project.pbxproj"
    if not pbx.is_file():
        raise RuntimeError(f"未找到工程文件：{pbx}")
    text = pbx.read_text(encoding="utf-8")

    # Replace PRODUCT_BUNDLE_IDENTIFIER for VerraPad target
    text = re.sub(
        r"(PRODUCT_BUNDLE_IDENTIFIER\s*=\s*)[^;]+(;)",
        rf"\g<1>{bundle_id}\g<2>",
        text,
    )

    if team_id:
        if re.search(r"DEVELOPMENT_TEAM\s*=", text):
            text = re.sub(
                r"(DEVELOPMENT_TEAM\s*=\s*)[^;]+(;)",
                rf"\g<1>{team_id}\g<2>",
                text,
            )
        else:
            text = re.sub(
                r"(CODE_SIGN_STYLE\s*=\s*Automatic;)",
                rf"\g<1>\n\t\t\t\tDEVELOPMENT_TEAM = {team_id};",
                text,
            )
    pbx.write_text(text, encoding="utf-8")


def parse_mobileprovision(path: Path) -> dict[str, Any] | None:
    try:
        proc = subprocess.run(
            ["security", "cms", "-D", "-i", str(path)],
            capture_output=True,
            timeout=10,
            check=True,
        )
        pl = plistlib.loads(proc.stdout)
        ent = pl.get("Entitlements", {})
        appid = ent.get("application-identifier", "")
        created = pl.get("CreationDate")
        expires = pl.get("ExpirationDate")
        if isinstance(created, dt.datetime) and created.tzinfo is None:
            created = created.replace(tzinfo=dt.timezone.utc)
        if isinstance(expires, dt.datetime) and expires.tzinfo is None:
            expires = expires.replace(tzinfo=dt.timezone.utc)
        return {
            "path": path,
            "name": pl.get("Name", ""),
            "appid": appid,
            "created": created,
            "expires": expires,
        }
    except Exception:
        return None


def find_local_profiles(bundle_id: str) -> list[dict[str, Any]]:
    matches: list[dict[str, Any]] = []
    suffix = "." + bundle_id
    for directory in PROVISIONING_DIRS:
        if not directory.is_dir():
            continue
        for p in sorted(glob.glob(str(directory / "*.mobileprovision"))):
            info = parse_mobileprovision(Path(p))
            if info and (info["appid"].endswith(suffix) or info["appid"] == bundle_id):
                matches.append(info)
    matches.sort(key=lambda item: item["expires"] or dt.datetime.min.replace(tzinfo=dt.timezone.utc), reverse=True)
    return matches


def list_coredevices(timeout_sec: int = 10) -> list[dict[str, Any]]:
    proc = subprocess.run(
        [
            "xcrun",
            "devicectl",
            "list",
            "devices",
            "--timeout",
            str(timeout_sec),
            "--json-output",
            "-",
            "--omit-deprecated-fields-in-json",
        ],
        capture_output=True,
        text=True,
        timeout=timeout_sec + 15,
        check=False,
    )
    if proc.returncode != 0 or not proc.stdout.strip():
        raise RuntimeError(f"devicectl list devices 失败: {(proc.stderr or proc.stdout).strip()[:300]}")
    payload = json.loads(proc.stdout)
    devices: list[dict[str, Any]] = []
    for raw in payload.get("result", {}).get("devices", []):
        props = raw.get("properties", {})
        hw = props.get("hardware", {})
        conn = props.get("connection", {})
        st = props.get("state", {})
        devices.append(
            {
                "coredevice_id": raw.get("identifier", ""),
                "udid": hw.get("udid", ""),
                "name": st.get("name", ""),
                "device_type": hw.get("deviceType", ""),
                "model": hw.get("marketingName", hw.get("productType", "")),
                "pairing_state": conn.get("pairingState", ""),
                "state": conn.get("state", "unavailable"),
                "transport": conn.get("transportType") or "",
            }
        )
    return devices


def find_target_device(devices: list[dict[str, Any]], target_id: str) -> dict[str, Any] | None:
    if target_id:
        for d in devices:
            if target_id in (d["udid"], d["coredevice_id"], d["name"]):
                return d
        return None
    # Fallback: pick the sole paired physical iPad
    ipads = [d for d in devices if d["device_type"].lower() == "ipad" and d["pairing_state"] == "paired"]
    return ipads[0] if len(ipads) == 1 else None


def is_device_reachable(device: dict[str, Any]) -> bool:
    state = (device.get("state") or "").lower()
    transport = (device.get("transport") or "").lower()
    paired = (device.get("pairing_state") or "").lower() == "paired"
    if not paired or state in ("", "unavailable"):
        return False
    # CoreDevice reports Wi-Fi devices discovered on the LAN as
    # state="disconnected" + transportType="localNetwork" until a command
    # brings up the tunnel on demand.
    if state in ("connected", "available"):
        return True
    return bool(transport)


def describe_device_reachability(device: dict[str, Any] | None) -> str:
    if not device:
        return "未找到"
    state = device.get("state") or "unavailable"
    transport = device.get("transport") or ""
    if is_device_reachable(device):
        via = f" / {transport}" if transport else ""
        return f"在线可推送 ({state}{via})"
    return f"离线 ({state})"


def build_signed_app(
    config: dict[str, Any],
    force_refresh_profile: bool = False,
) -> tuple[Path, dt.datetime | None]:
    project_path = Path(config["project_path"])
    bundle_id = config["bundle_id"]
    scheme = config.get("scheme", "VerraPad")
    configuration = config.get("configuration", "Release")
    derived_data = Path(config["derived_data_dir"]).expanduser()
    spm_cache = Path(config["spm_cache_dir"]).expanduser()
    derived_data.mkdir(parents=True, exist_ok=True)
    spm_cache.mkdir(parents=True, exist_ok=True)

    profiles = find_local_profiles(bundle_id)
    now = utc_now()
    should_move_profiles = force_refresh_profile
    if not should_move_profiles:
        if not profiles or not profiles[0]["expires"]:
            should_move_profiles = True
        else:
            rem_hours = (profiles[0]["expires"] - now).total_seconds() / 3600.0
            if rem_hours < FRESH_PROFILE_MIN_HOURS:
                should_move_profiles = True
            else:
                log(f"复用 6 小时内已刷新的本地描述文件（剩余 {rem_hours:.1f} 小时）")

    backup_dir: Path | None = None
    moved: list[tuple[Path, Path]] = []
    if should_move_profiles and profiles:
        backup_dir = Path(tempfile.mkdtemp(prefix="verra-prov-bak-"))
        for info in profiles:
            src: Path = info["path"]
            dst = backup_dir / src.name
            shutil.move(str(src), str(dst))
            moved.append((src, dst))
        log(f"已暂存 {len(moved)} 份旧描述文件，准备向苹果拉取全新 7 天描述文件")

    cmd = [
        "xcodebuild",
        "-project",
        str(project_path),
        "-scheme",
        scheme,
        "-configuration",
        configuration,
        "-destination",
        "generic/platform=iOS",
        "-derivedDataPath",
        str(derived_data),
        "-clonedSourcePackagesDirPath",
        str(spm_cache),
        "-allowProvisioningUpdates",
        "-allowProvisioningDeviceRegistration",
        "CODE_SIGN_STYLE=Automatic",
    ]
    if config.get("team_id"):
        cmd.append(f"DEVELOPMENT_TEAM={config['team_id']}")
    if bundle_id:
        cmd.append(f"PRODUCT_BUNDLE_IDENTIFIER={bundle_id}")
    cmd.append("build")
    log("开始无界面 xcodebuild 自动签名构建…")
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=600, check=False)

    app_path = derived_data / "Build" / "Products" / f"{configuration}-iphoneos" / f"{scheme}.app"
    embedded_prov = app_path / "embedded.mobileprovision"

    if proc.returncode != 0 or not app_path.is_dir() or not embedded_prov.is_file():
        # Restore any moved provisioning profiles so local Xcode stays intact.
        for orig, dst in moved:
            if dst.exists() and not orig.exists():
                shutil.move(str(dst), str(orig))
        if backup_dir and backup_dir.exists():
            shutil.rmtree(backup_dir, ignore_errors=True)
        tail = "\n".join((proc.stdout + "\n" + proc.stderr).splitlines()[-25:])
        raise RuntimeError(f"xcodebuild 失败 (exit={proc.returncode}):\n{tail}")

    if backup_dir and backup_dir.exists():
        shutil.rmtree(backup_dir, ignore_errors=True)

    embedded_info = parse_mobileprovision(embedded_prov)
    expires = embedded_info["expires"] if embedded_info else None
    log(f"签名构建成功，内置描述文件到期时间：{fmt_local(expires)}")
    return app_path, expires


def install_to_ipad(device_id: str, app_path: Path) -> None:
    log(f"正在通过 devicectl 向 iPad 静默推送安装 {app_path.name}…")
    proc = subprocess.run(
        [
            "xcrun",
            "devicectl",
            "device",
            "install",
            "app",
            "--device",
            device_id,
            "--timeout",
            "120",
            str(app_path),
        ],
        capture_output=True,
        text=True,
        timeout=150,
        check=False,
    )
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout).strip().splitlines()[-10:]
        raise RuntimeError("devicectl 安装失败: " + " | ".join(detail))
    log("devicectl 静默推送安装成功")


def should_cooldown_pass(last_iso: str | None, cooldown_hours: float) -> bool:
    last_dt = parse_iso(last_iso)
    if last_dt is None:
        return True
    return (utc_now() - last_dt).total_seconds() >= cooldown_hours * 3600.0


def cmd_setup(args: argparse.Namespace) -> int:
    devices = list_coredevices(timeout_sec=10)
    target = find_target_device(devices, args.device or "")
    if not target:
        print("错误：未找到已配对的 iPad。请先用数据线在 Xcode 配对一次，或通过 --device 指定 UDID。", file=sys.stderr)
        return 1

    if args.project:
        ios_dir = Path(args.project).expanduser().resolve().parents[1]
    else:
        ios_dir = default_ios_dir()
    mirror_project = sync_runtime_mirror(ios_dir)

    config = {
        "device_udid": target["udid"],
        "device_name": target["name"] or "iPad",
        "source_ios_dir": str(ios_dir),
        "project_path": str(mirror_project),
        "bundle_id": "com.verra.ipad",
        "scheme": "VerraPad",
        "configuration": "Release",
        "renew_when_remaining_hours": float(args.threshold_hours),
        "check_interval_seconds": int(args.interval_seconds),
        "notify": not args.no_notify,
        "derived_data_dir": str(CACHE_DIR / "DerivedData"),
        "spm_cache_dir": str(CACHE_DIR / "SourcePackages"),
    }
    save_json(CONFIG_PATH, config, mode=0o600)

    # Preserve existing state if already initialized; otherwise seed cleanly.
    state = load_json(STATE_PATH)
    if "needs_initial_sync" not in state and not state.get("last_installed_profile_expiry"):
        state["needs_initial_sync"] = True
        if args.initial_expiry:
            state["last_installed_profile_expiry"] = args.initial_expiry
        save_json(STATE_PATH, state, mode=0o600)

    python_bin = shutil.which("python3") or "/usr/bin/python3"
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    LAUNCH_AGENTS_DIR.mkdir(parents=True, exist_ok=True)

    plist_obj = {
        "Label": LABEL,
        "ProgramArguments": [python_bin, str(INSTALLED_SCRIPT_PATH), "run"],
        "StartInterval": int(args.interval_seconds),
        "RunAtLoad": True,
        "ThrottleInterval": 60,
        "ProcessType": "Standard",
        "EnvironmentVariables": {
            "HOME": str(Path.home()),
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
        },
        "StandardOutPath": str(LOG_DIR / "ipad-autorenew-launchd.log"),
        "StandardErrorPath": str(LOG_DIR / "ipad-autorenew-launchd.log"),
    }
    with PLIST_PATH.open("wb") as fh:
        plistlib.dump(plist_obj, fh)

    uid = os.getuid()
    domain = f"gui/{uid}"
    subprocess.run(["launchctl", "bootout", f"{domain}/{LABEL}"], capture_output=True, check=False)
    boot = subprocess.run(["launchctl", "bootstrap", domain, str(PLIST_PATH)], capture_output=True, text=True, check=False)
    if boot.returncode != 0:
        print(f"错误：launchctl bootstrap 失败：{boot.stderr.strip()}", file=sys.stderr)
        return 1

    log(f"自动续签 LaunchAgent 已安装并启动（目标设备：{config['device_name']}，每 {config['check_interval_seconds'] // 60} 分钟检查，剩余 < {config['renew_when_remaining_hours']:.0f} 小时自动续签）")
    return 0


def cmd_sync(args: argparse.Namespace) -> int:
    config = load_json(CONFIG_PATH)
    ios_dir = Path(args.source).expanduser().resolve() if args.source else Path(config.get("source_ios_dir") or default_ios_dir())
    mirror_project = sync_runtime_mirror(ios_dir)
    if config:
        config["source_ios_dir"] = str(ios_dir)
        config["project_path"] = str(mirror_project)
        save_json(CONFIG_PATH, config, mode=0o600)
    log(f"已同步最新 VerraPad 源码与脚本到续签缓存：{mirror_project}")
    return 0


def cmd_uninstall(_args: argparse.Namespace) -> int:
    uid = os.getuid()
    subprocess.run(["launchctl", "bootout", f"gui/{uid}/{LABEL}"], capture_output=True, check=False)
    if PLIST_PATH.exists():
        PLIST_PATH.unlink()
    log("已停用并移除 VerraPad 自动续签 LaunchAgent")
    return 0


def cmd_run(args: argparse.Namespace) -> int:
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    lock_fh = LOCK_PATH.open("w", encoding="utf-8")
    try:
        fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        log("另一个续签任务正在运行，本次跳过")
        return 0

    try:
        config = load_json(CONFIG_PATH)
        if not config:
            log("尚未初始化配置，请先运行 renew-ipad.py setup")
            return 1
        state = load_json(STATE_PATH)
        now = utc_now()
        state["last_check_at"] = now.isoformat()

        threshold_hours = float(config.get("renew_when_remaining_hours", DEFAULT_RENEW_THRESHOLD_HOURS))
        installed_exp = parse_iso(state.get("last_installed_profile_expiry"))
        needs_initial_sync = bool(state.get("needs_initial_sync", False))
        remaining_hours = (installed_exp - now).total_seconds() / 3600.0 if installed_exp else None

        if args.build_only:
            app_path, new_exp = build_signed_app(config, force_refresh_profile=args.refresh_profile)
            state["last_result"] = "build_only_ok"
            state["last_error"] = None
            save_json(STATE_PATH, state, mode=0o600)
            log(f"build-only 验证完成：{app_path}（到期 {fmt_local(new_exp)}）")
            return 0

        if not args.force and not needs_initial_sync and remaining_hours is not None and remaining_hours >= threshold_hours:
            state["last_result"] = "skipped_fresh"
            state["last_error"] = None
            save_json(STATE_PATH, state, mode=0o600)
            log(f"当前 iPad 签名充足（剩余 {remaining_hours:.1f} 小时，到期 {fmt_local(installed_exp)}），无需续签")
            return 0

        devices = list_coredevices(timeout_sec=10)
        target = find_target_device(devices, config.get("device_udid", ""))
        if not target:
            raise RuntimeError("CoreDevice 未发现已配置的 iPad")

        state["last_device_state"] = target["state"]
        if not is_device_reachable(target):
            state["last_result"] = "skipped_offline"
            state["last_error"] = None
            reason = "首次自动同步" if needs_initial_sync else f"剩余 {remaining_hours:.1f} 小时" if remaining_hours is not None else "状态待同步"
            log(f"需要续签（{reason}），但 {target['name']} 当前不在线（state={target['state']}），等待下次轮询")
            if remaining_hours is not None and remaining_hours < LOW_WARNING_HOURS:
                if should_cooldown_pass(state.get("last_low_warning_at"), LOW_WARNING_COOLDOWN_HOURS):
                    notify(
                        "签名剩余不足 24 小时",
                        f"{target['name']} 剩余约 {max(remaining_hours, 0):.0f} 小时，请让 iPad 亮屏并连上家庭 Wi-Fi 即可自动续签。",
                        enabled=bool(config.get("notify", True)),
                    )
                    state["last_low_warning_at"] = now.isoformat()
            save_json(STATE_PATH, state, mode=0o600)
            return 0

        log(f"检测到 {target['name']} {describe_device_reachability(target)}，开始自动续签流程")
        app_path, new_exp = build_signed_app(config, force_refresh_profile=args.refresh_profile)
        install_to_ipad(target["udid"] or target["coredevice_id"], app_path)

        state["needs_initial_sync"] = False
        state["last_installed_at"] = utc_now().isoformat()
        if new_exp:
            state["last_installed_profile_expiry"] = new_exp.isoformat()
        state["last_result"] = "ok"
        state["last_error"] = None
        save_json(STATE_PATH, state, mode=0o600)

        notify(
            "续签成功",
            f"已静默更新至 {target['name']}，新有效期至 {fmt_local(new_exp)}。",
            enabled=bool(config.get("notify", True)),
        )
        log(f"自动续签全流程完成，新有效期至 {fmt_local(new_exp)}")
        return 0
    except Exception as exc:
        err_text = str(exc).strip()
        log(f"自动续签异常：{err_text}")
        state = load_json(STATE_PATH)
        config = load_json(CONFIG_PATH)
        state["last_result"] = "error"
        state["last_error"] = err_text[:500]
        if should_cooldown_pass(state.get("last_error_notify_at"), ERROR_NOTIFY_COOLDOWN_HOURS):
            notify(
                "自动续签遇到异常",
                f"请查看日志 ~/Library/Logs/Verra/ipad-autorenew.log（{err_text.splitlines()[0][:80]}）",
                enabled=bool(config.get("notify", True)),
            )
            state["last_error_notify_at"] = utc_now().isoformat()
        save_json(STATE_PATH, state, mode=0o600)
        return 1
    finally:
        try:
            fcntl.flock(lock_fh.fileno(), fcntl.LOCK_UN)
        except OSError:
            pass
        lock_fh.close()


def cmd_status(_args: argparse.Namespace) -> int:
    config = load_json(CONFIG_PATH)
    state = load_json(STATE_PATH)
    uid = os.getuid()
    launchctl_proc = subprocess.run(
        ["launchctl", "print", f"gui/{uid}/{LABEL}"],
        capture_output=True,
        text=True,
        check=False,
    )
    loaded = launchctl_proc.returncode == 0

    print("=== 澄镜 VerraPad 自动续签状态 ===")
    print(f"守护任务 (LaunchAgent): {'运行中' if loaded else '未加载'} ({LABEL})")
    if not config:
        print("配置文件: 未初始化（请运行 setup）")
        return 0

    udid = config.get("device_udid", "")
    masked_udid = (udid[:8] + "..." + udid[-4:]) if len(udid) > 12 else udid
    print(f"目标设备: {config.get('device_name', '未知')} ({masked_udid})")
    print(f"轮询周期: 每 {int(config.get('check_interval_seconds', 1800)) // 60} 分钟")
    print(f"触发阈值: 剩余 < {float(config.get('renew_when_remaining_hours', DEFAULT_RENEW_THRESHOLD_HOURS)):.1f} 小时")

    try:
        devices = list_coredevices(timeout_sec=6)
        target = find_target_device(devices, udid)
        live_state = describe_device_reachability(target)
    except Exception:
        live_state = "探测失败"
    print(f"实时在线: {live_state}")

    installed_exp = parse_iso(state.get("last_installed_profile_expiry"))
    if installed_exp:
        rem = (installed_exp - utc_now()).total_seconds() / 3600.0
        sync_note = "（待首次 Wi-Fi 同步校验）" if state.get("needs_initial_sync") else ""
        print(f"iPad 端到期: {fmt_local(installed_exp)}（剩余约 {rem:.1f} 小时 / {rem / 24.0:.1f} 天）{sync_note}")
    else:
        print("iPad 端到期: 尚未由守护任务推送过（下次 iPad 连上家庭 Wi-Fi 将自动推送一次）")

    local_profiles = find_local_profiles(config.get("bundle_id", "com.verra.ipad"))
    if local_profiles and local_profiles[0]["expires"]:
        lexp = local_profiles[0]["expires"]
        lrem = (lexp - utc_now()).total_seconds() / 3600.0
        print(f"Mac 本地描述文件到期: {fmt_local(lexp)}（剩余约 {lrem:.1f} 小时）")

    print(f"上次检查: {fmt_local(parse_iso(state.get('last_check_at')))} | 结果: {state.get('last_result', '无')}")
    if state.get("last_installed_at"):
        print(f"上次成功推送: {fmt_local(parse_iso(state.get('last_installed_at')))}")
    if state.get("last_error"):
        print(f"上次错误: {state.get('last_error')}")
    print(f"日志文件: {LOG_PATH}")
    return 0


def cmd_inspect(args: argparse.Namespace) -> int:
    xcode_ok = detect_xcode_installed()
    signed_in, teams = detect_apple_teams()
    ipads: list[dict[str, Any]] = []
    device_error = ""
    if xcode_ok:
        try:
            devices = list_coredevices(timeout_sec=6)
            for d in devices:
                if (d.get("device_type") or "").lower() == "ipad":
                    ipads.append(
                        {
                            "name": d.get("name") or "iPad",
                            "model": d.get("model") or "iPad",
                            "udid": d.get("udid") or "",
                            "coredevice_id": d.get("coredevice_id") or "",
                            "pairing_state": d.get("pairing_state") or "",
                            "state": d.get("state") or "unavailable",
                            "transport": d.get("transport") or "",
                            "reachable": is_device_reachable(d),
                        }
                    )
        except Exception as exc:
            device_error = str(exc)

    config = load_json(CONFIG_PATH)
    state = load_json(STATE_PATH)
    installed_exp = parse_iso(state.get("last_installed_profile_expiry"))

    payload = {
        "xcodeInstalled": xcode_ok,
        "accountSignedIn": signed_in,
        "teams": teams,
        "ipads": ipads,
        "reachableIpads": [d for d in ipads if d["reachable"]],
        "deviceError": device_error,
        "autorenewConfigured": PLIST_PATH.exists() and bool(config),
        "configuredDeviceName": config.get("device_name") or "",
        "nextExpiry": fmt_local(installed_exp) if installed_exp else "",
    }
    if args.json:
        print(json.dumps(payload, ensure_ascii=False))
    else:
        print(json.dumps(payload, indent=2, ensure_ascii=False))
    return 0


def cmd_prepare_project(args: argparse.Namespace) -> int:
    ios_dir = Path(args.source).expanduser().resolve() if args.source else default_ios_dir()
    mirror_project = sync_runtime_mirror(ios_dir)
    existing_cfg = load_json(CONFIG_PATH)
    _, teams = detect_apple_teams()
    team_id = (args.team_id or existing_cfg.get("team_id") or (teams[0]["id"] if teams else "")).strip()
    if args.bundle_id:
        bundle_id = args.bundle_id.strip()
    elif existing_cfg.get("bundle_id"):
        bundle_id = str(existing_cfg["bundle_id"])
    elif team_id:
        bundle_id = f"com.verra.ipad.{team_id.lower()}"
    else:
        bundle_id = "com.verra.ipad"
    configure_mirror_signing(mirror_project, team_id, bundle_id)
    print(json.dumps({"projectPath": str(mirror_project), "teamId": team_id, "bundleId": bundle_id}, ensure_ascii=False))
    return 0


def cmd_install(args: argparse.Namespace) -> int:
    """One-click full flow: inspect -> import clean source -> sign & build -> install to iPad -> setup auto-renew."""
    print(">>> [1/5] 正在检测本机 Xcode 与 Apple ID 登录状态…", flush=True)
    if not detect_xcode_installed():
        print("错误：尚未检测到完整版 Xcode，请先从 Mac App Store 安装免费 Xcode 并打开同意一次协议。", file=sys.stderr)
        return 1

    signed_in, teams = detect_apple_teams()
    existing_cfg = load_json(CONFIG_PATH)
    team_id = (args.team_id or existing_cfg.get("team_id") or (teams[0]["id"] if teams else "")).strip()
    if not team_id:
        if not signed_in:
            print("错误：尚未在 Xcode 中登录 Apple ID。请打开 Xcode → 设置 (Settings) → 账号 (Accounts) 点「+」登录你的免费 Apple ID 后再点一次按钮。", file=sys.stderr)
        else:
            print("错误：已检测到 Apple ID，但尚未拉取本地签名团队。请点「在 Xcode 中打开工程」→ 选 Signing & Capabilities → Team 里选一下你的个人团队后，再回来点一键安装。", file=sys.stderr)
        return 1

    print(f">>> [2/5] 正在查找已连接的 iPad（团队 ID：{team_id[:4]}****）…", flush=True)
    devices = list_coredevices(timeout_sec=10)
    target = find_target_device(devices, args.device or existing_cfg.get("device_udid", ""))
    if not target:
        ipads = [d for d in devices if (d.get("device_type") or "").lower() == "ipad"]
        if ipads:
            target = ipads[0]
    if not target:
        print("错误：未发现已连接的 iPad。请用数据线把 iPad 接到 Mac，在 iPad 弹窗点「信任此电脑」并输入锁屏密码后重试。", file=sys.stderr)
        return 1
    if not is_device_reachable(target):
        print(f"错误：发现了「{target['name']}」，但当前无法通信（状态：{target['state']}）。请确认已插好数据线或连在同一 Wi-Fi，且 iPad 已解锁。", file=sys.stderr)
        return 1

    ios_dir = Path(args.source).expanduser().resolve() if args.source else default_ios_dir()
    print(f">>> [3/5] 正在导入澄镜 iPad 工程并配置专属签名（设备：{target['name']}）…", flush=True)
    mirror_project = sync_runtime_mirror(ios_dir)

    if args.bundle_id:
        bundle_id = args.bundle_id.strip()
    elif existing_cfg.get("bundle_id"):
        bundle_id = str(existing_cfg["bundle_id"])
    else:
        bundle_id = f"com.verra.ipad.{team_id.lower()}"

    configure_mirror_signing(mirror_project, team_id, bundle_id)

    config = {
        "device_udid": target["udid"],
        "device_name": target["name"] or "iPad",
        "source_ios_dir": str(ios_dir),
        "project_path": str(mirror_project),
        "bundle_id": bundle_id,
        "team_id": team_id,
        "scheme": "VerraPad",
        "configuration": "Release",
        "derived_data_dir": str(CACHE_DIR / "DerivedData"),
        "spm_cache_dir": str(CACHE_DIR / "SourcePackages"),
        "renew_when_remaining_hours": DEFAULT_RENEW_THRESHOLD_HOURS,
        "check_interval_seconds": 1800,
        "notify": True,
    }
    save_json(CONFIG_PATH, config, mode=0o600)

    print(">>> [4/5] 正在用你的免费 Apple ID 自动签名编译 VerraPad（首次编译需下载 WebRTC 依赖，约 1–2 分钟，请稍候）…", flush=True)
    app_path, new_exp = build_signed_app(config, force_refresh_profile=False)

    print(f">>> 正在推送安装「澄镜」到 {target['name']}…", flush=True)
    install_to_ipad(target["udid"] or target["coredevice_id"], app_path)

    print(">>> [5/5] 正在开启后台每 3.5 天纯 Wi-Fi 自动续期服务…", flush=True)
    state = load_json(STATE_PATH)
    state["needs_initial_sync"] = False
    state["last_installed_at"] = utc_now().isoformat()
    if new_exp:
        state["last_installed_profile_expiry"] = new_exp.isoformat()
    state["last_result"] = "ok"
    state["last_error"] = None
    save_json(STATE_PATH, state, mode=0o600)

    # Write and load LaunchAgent
    LAUNCH_AGENTS_DIR.mkdir(parents=True, exist_ok=True)
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    plist_obj = {
        "Label": LABEL,
        "ProgramArguments": [
            "/usr/bin/python3",
            str(INSTALLED_SCRIPT_PATH),
            "run",
        ],
        "StartInterval": 1800,
        "RunAtLoad": True,
        "ProcessType": "Background",
        "StandardOutPath": str(LOG_DIR / "ipad-autorenew-launchd.log"),
        "StandardErrorPath": str(LOG_DIR / "ipad-autorenew-launchd.log"),
        "EnvironmentVariables": {
            "PATH": "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin",
        },
    }
    with PLIST_PATH.open("wb") as fh:
        plistlib.dump(plist_obj, fh)

    uid = os.getuid()
    subprocess.run(["launchctl", "bootout", f"gui/{uid}/{LABEL}"], capture_output=True, check=False)
    boot = subprocess.run(
        ["launchctl", "bootstrap", f"gui/{uid}", str(PLIST_PATH)],
        capture_output=True,
        text=True,
        check=False,
    )
    if boot.returncode != 0:
        print(f"警告：已安装到 iPad，但加载后台定时任务失败：{boot.stderr.strip()}", file=sys.stderr)
        return 1

    print(f">>> 全部完成！「澄镜」已安装到 {target['name']}，并已开启每 3.5 天无线自动续期（当前有效期至 {fmt_local(new_exp)}）。", flush=True)
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="澄镜 VerraPad 7 天原生自动续签工具")
    sub = parser.add_subparsers(dest="command", required=True)

    p_inspect = sub.add_parser("inspect", help="只读检测本机 Xcode、Apple 团队与已连接 iPad 状态")
    p_inspect.add_argument("--json", action="store_true", help="输出紧凑 JSON")
    p_inspect.set_defaults(func=cmd_inspect)

    p_prep = sub.add_parser("prepare-project", help="将干净 ios 工程导入本地缓存并配置签名")
    p_prep.add_argument("--source", default="", help="可选：指定 ios 源码目录")
    p_prep.add_argument("--team-id", default="", help="可选：指定 10 位 Apple Team ID")
    p_prep.add_argument("--bundle-id", default="", help="可选：指定 Bundle ID")
    p_prep.set_defaults(func=cmd_prepare_project)

    p_install = sub.add_parser("install", help="一键导入工程、签名构建、装进 iPad 并开启后台自动续签")
    p_install.add_argument("--source", default="", help="可选：指定 ios 源码目录")
    p_install.add_argument("--device", default="", help="可选：指定目标 iPad UDID 或名称")
    p_install.add_argument("--team-id", default="", help="可选：指定 10 位 Apple Team ID")
    p_install.add_argument("--bundle-id", default="", help="可选：指定 Bundle ID")
    p_install.set_defaults(func=cmd_install)

    p_setup = sub.add_parser("setup", help="初始化本机配置并安装 macOS LaunchAgent")
    p_setup.add_argument("--device", default="", help="指定目标 iPad 的 UDID 或设备名（默认自动识别唯一已配对 iPad）")
    p_setup.add_argument("--project", default="", help="VerraPad.xcodeproj 路径（默认自动推断）")
    p_setup.add_argument("--threshold-hours", type=float, default=DEFAULT_RENEW_THRESHOLD_HOURS, help="剩余不足多少小时时自动续签（默认 84 小时 = 3.5 天）")
    p_setup.add_argument("--interval-seconds", type=int, default=1800, help="后台检查间隔秒数（默认 1800 秒 = 30 分钟）")
    p_setup.add_argument("--initial-expiry", default="", help="可选：首次初始化时记录当前 iPad 已知到期时间（ISO8601 UTC）")
    p_setup.add_argument("--no-notify", action="store_true", help="关闭 macOS 系统通知")
    p_setup.set_defaults(func=cmd_setup)

    p_run = sub.add_parser("run", help="执行一次检查并在需要时自动续签")
    p_run.add_argument("--force", action="store_true", help="忽略剩余时间阈值，只要 iPad 在线就立即续签推送")
    p_run.add_argument("--refresh-profile", action="store_true", help="强制向苹果刷新新描述文件")
    p_run.add_argument("--build-only", action="store_true", help="仅验证无界面签名构建，不推送到 iPad")
    p_run.set_defaults(func=cmd_run)

    p_status = sub.add_parser("status", help="查看自动续签守护状态与剩余有效期")
    p_status.set_defaults(func=cmd_status)

    p_sync = sub.add_parser("sync", help="将最新 VerraPad 源码同步到续签缓存目录")
    p_sync.add_argument("--source", default="", help="可选：指定 verra/ios 路径")
    p_sync.set_defaults(func=cmd_sync)

    p_un = sub.add_parser("uninstall", help="停用并移除 LaunchAgent")
    p_un.set_defaults(func=cmd_uninstall)

    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
