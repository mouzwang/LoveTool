#!/usr/bin/env python3
"""Validate the embedded growth widget and shared group before an in-place install."""
import argparse, plistlib, subprocess, sys, time
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('--app', required=True)
parser.add_argument('--team', required=True)
parser.add_argument('--device', required=True)
parser.add_argument('--min-expiry-epoch', type=int, default=0)
args = parser.parse_args()
group = 'group.com.yusir.ledgerreplica.growth'
app = Path(args.app)
try:
    for bundle, identifier in [(app, 'com.yusir.ledgerreplica'), (app / 'PlugIns/GrowthWidget.appex', 'com.yusir.ledgerreplica.growthwidget')]:
        info = plistlib.loads((bundle / 'Info.plist').read_bytes())
        assert info['CFBundleIdentifier'] == identifier, 'Bundle ID mismatch'
        profile = plistlib.loads(subprocess.check_output(['security', 'cms', '-D', '-i', str(bundle / 'embedded.mobileprovision')], stderr=subprocess.DEVNULL))
        entitlements = plistlib.loads(subprocess.check_output(['codesign', '-d', '--entitlements', ':-', str(bundle)], stderr=subprocess.DEVNULL))
        assert entitlements.get('application-identifier') == args.team + '.' + identifier, 'Signed App ID mismatch'
        assert profile['Entitlements'].get('application-identifier') == args.team + '.' + identifier, 'Profile App ID mismatch'
        assert group in entitlements.get('com.apple.security.application-groups', []), 'Signed App Group missing'
        assert group in profile['Entitlements'].get('com.apple.security.application-groups', []), 'Profile App Group missing'
        assert args.device in profile.get('ProvisionedDevices', []), 'Device missing from profile'
        expiry = profile['ExpirationDate'].replace(tzinfo=__import__('datetime').timezone.utc).timestamp()
        assert expiry > max(time.time(), args.min_expiry_epoch), 'Widget/profile expires too soon'
        subprocess.check_call(['codesign', '--verify', '--strict', str(bundle)], stderr=subprocess.DEVNULL)
    print('App and GrowthWidget signatures, App Group, device and expiry verified.')
except Exception as error:
    print('Growth widget signing check failed: ' + str(error), file=sys.stderr)
    sys.exit(1)
