"""Offline package integrity tests for macstats-plasma."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
PKG = ROOT / "package"
EXPECTED_KEYS = {
    "pinnedDiskIds",
    "pinnedFanIds",
    "showBattery",
    "showCpu",
    "showCpuTemp",
    "showDiskAll",
    "showDiskIo",
    "showGpu",
    "showGpuFan",
    "showGpuPower",
    "showGpuTemp",
    "showNet",
    "showRam",
    "showSwap",
    "showUptime",
    "showVram",
}


def test_metadata_json_contract() -> None:
    data = json.loads((PKG / "metadata.json").read_text(encoding="utf-8"))
    assert data["KPackageStructure"] == "Plasma/Applet"
    assert data["X-Plasma-API-Minimum-Version"] == "6.0"
    plugin = data["KPlugin"]
    assert plugin["Id"] == "com.klitra.macstats"
    assert plugin["License"] == "MIT"


def test_main_xml_and_qml_config_parity() -> None:
    xml_path = PKG / "contents" / "config" / "main.xml"
    qml_path = PKG / "contents" / "ui" / "main.qml"

    root = ET.parse(xml_path).getroot()
    entries = [
        elem.attrib["name"]
        for elem in root.iter()
        if elem.tag.endswith("entry") and "name" in elem.attrib
    ]
    assert len(entries) == len(set(entries)), "Duplicate <entry> names in main.xml"
    xml_keys = set(entries)
    assert xml_keys == EXPECTED_KEYS

    qml = qml_path.read_text(encoding="utf-8")
    qml_keys = set(re.findall(r"Plasmoid\.configuration\.([A-Za-z0-9_]+)", qml))
    assert qml_keys == xml_keys


def test_main_qml_structure_and_hygiene() -> None:
    qml = (PKG / "contents" / "ui" / "main.qml").read_text(encoding="utf-8")
    assert qml.count("{") == qml.count("}"), "Unbalanced braces in main.qml"
    assert "Sensors.Sensor" in qml
    assert "/home/" not in qml


@pytest.mark.parametrize("script_name", ["install.sh", "uninstall.sh"])
def test_shell_scripts_contract_and_syntax(script_name: str) -> None:
    script = ROOT / script_name
    text = script.read_text(encoding="utf-8")
    assert 'PLUGIN_ID="com.klitra.macstats"' in text
    if shutil.which("bash"):
        res = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
        assert res.returncode == 0, res.stderr
