"""Probe the H59 band from the PC and record what it actually answers.

The band is a single-central BLE device: stop the phone app (and the vendor app)
before running this, otherwise the link is already taken.

Usage:
    python tools/h59_probe.py scan
    python tools/h59_probe.py gatt
    python tools/h59_probe.py probe            # full command panel
    python tools/h59_probe.py send 3C          # one frame, hex payload after cmd

Every TX/RX frame is printed as hex with a timestamp and also appended to
docs/evidence/hardware_probe.log so a run can be quoted as evidence.
"""
from __future__ import annotations

import asyncio
import datetime as _dt
import pathlib
import sys
import time

from bleak import BleakClient, BleakScanner

WRITE = "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
NOTIFY = "6e400003-b5a3-f393-e0a9-e50e24dcca9e"
NAME_HINTS = ("h59", "qcwatch", "ring")

ROOT = pathlib.Path(__file__).resolve().parent.parent
LOG = ROOT / "docs" / "evidence" / "hardware_probe.log"


def crc8(frame: list[int]) -> int:
    return sum(frame[:15]) & 0xFF


def frame(cmd: int, *payload: int) -> bytes:
    """16-byte H59 frame: cmd, payload, zero pad, CRC8 = sum(b[0..14]).

    The opcode is written as-is (the app masks b[0] with 0x7F when decoding,
    but the vendor SDK has real opcodes above 0x7F such as 0xA1).
    """
    b = [cmd & 0xFF] + [p & 0xFF for p in payload]
    b = (b + [0] * 15)[:15]
    b.append(crc8(b))
    return bytes(b)


def log(line: str) -> None:
    stamp = _dt.datetime.now().strftime("%H:%M:%S.%f")[:-3]
    text = f"{stamp} {line}"
    print(text, flush=True)
    LOG.parent.mkdir(parents=True, exist_ok=True)
    with LOG.open("a", encoding="utf-8") as fh:
        fh.write(text + "\n")


async def find_band(timeout: float = 10.0, hint: str | None = None) -> str | None:
    print(f"scanning {timeout:.0f}s ...", flush=True)
    found: list[tuple[object, object]] = []

    def on_device(device, adv) -> None:
        found.append((device, adv))

    scanner = BleakScanner(detection_callback=on_device)
    await scanner.start()
    await asyncio.sleep(timeout)
    await scanner.stop()
    if hint:
        for device, _adv in found:
            if device.address.lower() == hint.lower():
                print(f"  matched {hint} by address", flush=True)
                return device.address
    for device, adv in found:
        name = device.name or (adv.local_name if adv else None) or ""
        star = (
            "  <-- candidate"
            if any(h in name.lower() for h in NAME_HINTS)
            else ""
        )
        print(f"  {device.address}  rssi={adv.rssi if adv else None}  {name!r}{star}")
    for device, adv in found:
        name = device.name or (adv.local_name if adv else None) or ""
        if any(h in name.lower() for h in NAME_HINTS):
            return device.address
    return None


async def run_gatt(address: str | None, do_probe: bool) -> None:
    if address is None:
        address = await find_band()
        if address is None:
            log("no band found - is the phone app still connected?")
            return
    log(f"connecting to {address}")
    async with BleakClient(address, timeout=25.0) as client:
        log(f"connected={client.is_connected}")
        for service in client.services:
            log(f"service {service.uuid}  {service.description}")
            for ch in service.characteristics:
                log(f"   char {ch.uuid}  props={','.join(ch.properties)}")
        try:
            await client.start_notify(NOTIFY, on_rx)
        except Exception as exc:  # noqa: BLE001 - report, never pretend
            log(f"notify subscribe failed: {exc}")
        await read_device_info(client)
        if do_probe:
            await probe_panel(client)
        await asyncio.sleep(1.0)


def on_rx(_handle: int, data: bytearray) -> None:
    log("RX " + " ".join(f"{b:02x}" for b in data))


async def send(client: BleakClient, label: str, packet: bytes) -> None:
    log(f"TX [{label}] " + " ".join(f"{b:02x}" for b in packet))
    await client.write_gatt_char(WRITE, packet, response=False)
    await asyncio.sleep(0.9)


# Read-only probes: every one of these either answers (feature present) or
# stays silent (feature absent / not implemented). Nothing here writes config.
PROBE_PANEL: list[tuple[str, bytes]] = [
    ("capabilities 0x3C", frame(0x3C)),
    ("set_time(read) 0x01", frame(0x01)),
    ("battery 0x03", frame(0x03)),
    ("app_revision 0xA1/0", frame(0xA1, 0)),
    ("phone_id 0x7C", frame(0x7C)),
    ("hr_logging_read 0x16", frame(0x16, 1)),
    ("personalization 0x17", frame(0x17)),
    ("read_alarm 0x24/0", frame(0x24, 0)),
    ("read_drink_alarm 0x28/0", frame(0x28, 0)),
    ("sport_total 0x07/0", frame(0x07, 0)),
    ("band_sport 0x13", frame(0x13)),
    ("pressure_read 0x14", frame(0x14)),
    ("pressure_setting 0x36", frame(0x36, 0)),
    ("hrv_read 0x39", frame(0x39)),
    ("eca? 0x37 (pressure req)", frame(0x37)),
    ("sleep_detail 0x44/0", frame(0x44, 0, 15, 0, 1)),
    ("hr_history 0x15", frame(0x15)),
]


async def probe_panel(client: BleakClient) -> None:
    for label, packet in PROBE_PANEL:
        await send(client, label, packet)
    log("probe panel done")


async def read_device_info(client: BleakClient) -> None:
    """Read the standard Device Information Service - real hardware identity."""
    chars = {
        "00002a00-0000-1000-8000-00805f9b34fb": "device_name",
        "00002a01-0000-1000-8000-00805f9b34fb": "appearance",
        "00002a04-0000-1000-8000-00805f9b34fb": "preferred_params",
        "00002a23-0000-1000-8000-00805f9b34fb": "pnp_id",
        "00002a25-0000-1000-8000-00805f9b34fb": "serial",
        "00002a26-0000-1000-8000-00805f9b34fb": "firmware_rev",
        "00002a27-0000-1000-8000-00805f9b34fb": "hardware_rev",
        "00002a28-0000-1000-8000-00805f9b34fb": "software_rev",
        "00002a29-0000-1000-8000-00805f9b34fb": "manufacturer",
        "00002aa6-0000-1000-8000-00805f9b34fb": "central_addr_resolution",
    }
    for uuid, label in chars.items():
        try:
            raw = await client.read_gatt_char(uuid)
        except Exception as exc:  # noqa: BLE001 - absence is a real result
            log(f"DIS {label}: unreadable ({type(exc).__name__})")
            continue
        try:
            text = raw.decode("ascii", errors="replace").strip("\x00 ")
        except Exception:  # noqa: BLE001
            text = ""
        text = "".join(c if 32 <= ord(c) < 127 else "." for c in text)
        hexed = " ".join(f"{b:02x}" for b in raw)
        log(f"DIS {label}: {text!r} [{hexed}]")


async def listen(client: BleakClient, seconds: float) -> None:
    """Capture only - whatever the band sends while the wearer taps it."""
    log(f"listening {seconds:.0f}s - tap the band now (1x, 2x, 3x, long press)")
    await asyncio.sleep(seconds)
    log("listen window closed")


async def main() -> None:
    args = sys.argv[1:]
    mode = args[0] if args else "probe"
    explicit = next((a for a in args[1:] if ":" in a), None)
    if mode == "scan":
        await find_band()
        return
    if mode == "send":
        hex_payload = args[1] if len(args) > 1 else "3C"
        raw = bytes.fromhex(hex_payload.replace(" ", ""))
        cmd, payload = raw[0], raw[1:]
        address = await find_band(hint=explicit)
        if address is None:
            return
        async with BleakClient(address, timeout=25.0) as client:
            await client.start_notify(NOTIFY, on_rx)
            await send(client, f"manual {cmd:02x}", frame(cmd, *payload))
            await asyncio.sleep(2.0)
        return
    if mode == "listen":
        seconds = float(args[1]) if len(args) > 1 and args[1].replace(".", "").isdigit() else 30.0
        address = await find_band(hint=explicit)
        if address is None:
            return
        async with BleakClient(address, timeout=25.0) as client:
            await client.start_notify(NOTIFY, on_rx)
            await listen(client, seconds)
        return
    address = await find_band(hint=explicit)
    await run_gatt(address, do_probe=(mode == "probe"))


if __name__ == "__main__":
    asyncio.run(main())
