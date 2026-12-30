#!/usr/bin/env python3
"""Check enabled host-only HealthKit configuration without signing or data access."""
from pathlib import Path
import json, plistlib, subprocess
P=Path(__file__).resolve().parents[2]
e=plistlib.loads((P/"HubHealthKit.entitlements").read_bytes())
assert e=={"com.apple.developer.healthkit":True}
proj=json.loads(subprocess.check_output(["plutil","-convert","json","-o","-",str(P/"Macintosh Mobile Companion.xcodeproj/project.pbxproj")]))
o=proj["objects"];attrs=o[proj["rootObject"]]["attributes"]["TargetAttributes"]
seen=set()
for tid,t in o.items():
    if t.get("isa")!="PBXNativeTarget":continue
    name=t["name"];host=name in {"Macintosh Phone","Macintosh Watch"}
    assert bool(attrs.get(tid,{}).get("SystemCapabilities",{}).get("com.apple.HealthKit",{}).get("enabled"))==host
    for cid in o[t["buildConfigurationList"]]["buildConfigurations"]:
        bs=o[cid]["buildSettings"]
        assert (bs.get("CODE_SIGN_ENTITLEMENTS")=="HubHealthKit.entitlements")==host
        assert ("HUB_HEALTHKIT_ENABLED" in str(bs.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS","")))==host
        assert not bs.get("DEVELOPMENT_TEAM")
    seen.add(name)
assert seen=={"Macintosh Phone","Macintosh Watch","Macintosh Phone Widgets","Macintosh Watch Widgets","Macintosh Keyboard"}
for folder in ("Phone","Watch","PhoneWidgets","WatchWidgets","Keyboard"):
    p=plistlib.loads((P/folder/"Info.plist").read_bytes())
    host=folder in {"Phone","Watch"}
    assert bool(p.get("NSHealthShareUsageDescription"))==host
    assert bool(p.get("NSHealthUpdateUsageDescription"))==host
    assert "NSHealthClinicalHealthRecordsShareUsageDescription" not in p
    assert "NSHealthRequiredReadAuthorizationTypeIdentifiers" not in p
    assert "healthkit" not in (p.get("UIRequiredDeviceCapabilities") or [])
s=(P/"Shared/HubHealth.swift").read_text()
assert s.count("requestAuthorization(")==2
assert "requestAuthorization(toShare:[],read:read)" in s
assert "requestAuthorization(toShare:[type],read:[])" in s
assert "let type=HKObjectType.stateOfMindType()" in s
assert "store.journal.importedIDs.contains(entry.id)" in s
assert "enableBackgroundDelivery" not in s
assert "Button{Task{await model.connect()}}" in s
assert "Button{Task{await model.refreshAll()}}" in s
assert 'Button("В Apple Health"){Task{await send()}}' in s
print("PASS host-only entitlement, exact purpose strings, explicit read/write call paths; no account or health access")
