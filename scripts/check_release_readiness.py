#!/usr/bin/env python3
"""Local preflight; it does not certify Apple approval or submit anything."""
import argparse
import json
import plistlib
import struct
import zipfile
from pathlib import Path
from urllib.parse import urlparse

parser = argparse.ArgumentParser()
parser.add_argument('--strict', action='store_true', help='Exit nonzero while external release requirements remain unresolved.')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
issues = []
pending = []
resource = root / 'PhotoOrganize/Resources'
config = plistlib.loads((resource / 'ReleaseConfiguration.plist').read_bytes())
release = json.loads((root / 'metadata/release.json').read_text())
manifest = plistlib.loads((resource / 'PrivacyInfo.xcprivacy').read_bytes())
reasons = {x['NSPrivacyAccessedAPIType']: x['NSPrivacyAccessedAPITypeReasons'] for x in manifest['NSPrivacyAccessedAPITypes']}
for category, reason in [('UserDefaults', 'CA92.1'), ('FileTimestamp', 'C617.1')]:
    if reason not in reasons.get('NSPrivacyAccessedAPICategory' + category, []):
        issues.append('Missing required privacy reason: ' + category)
for locale in ('en-US', 'zh-Hans'):
    data = json.loads((root / f'metadata/{locale}/listing.json').read_text())
    for field, limit in [('name', 30), ('subtitle', 30), ('keywords', 100), ('promotionalText', 170), ('description', 4000), ('whatsNew', 4000)]:
        count = len(data[field])
        if not 0 < count <= limit: issues.append(f'{locale} {field}: {count}, limit {limit}')
    shots = list((root / f'release/screenshots/{locale}').glob('*.png'))
    if not shots: pending.append(f'{locale}: final App Store screenshots')
    for shot in shots:
        dimensions = struct.unpack('>II', shot.read_bytes()[16:24])
        if dimensions != (1320, 2868): issues.append(f'{shot.name}: unexpected screenshot dimensions {dimensions}')
icon = resource / 'AppIcon.icon'
icon_document = json.loads((icon / 'icon.json').read_text())
layers = [layer['image-name'] for group in icon_document['groups'] for layer in group['layers']]
if not layers or any(not (icon / 'Assets' / name).is_file() for name in layers):
    issues.append('The Icon Composer document must include its artwork layers.')
for locale in ('en', 'zh-Hans'):
    if not (resource / f'{locale}.lproj/PrivacyPolicy.txt').exists(): issues.append('Missing bundled privacy policy: ' + locale)
for key in ('operatorName', 'supportEmail', 'supportURL', 'privacyPolicyURL'):
    if not config.get(key): pending.append('ReleaseConfiguration.' + key)
for key, mailbox in [('supportEmail', 'support'), ('privacyEmail', 'privacy')]:
    if config.get(key) != mailbox + '@beyondthisday.cc':
        issues.append(key + ' must use the studio mailbox')
for key in ('supportURL', 'privacyPolicyURL', 'supportURL.en', 'privacyPolicyURL.en'):
    if urlparse(config.get(key) or '').hostname != 'beyondthisday.cc':
        issues.append(key + ' must use the studio website')
    if config.get(key) and (urlparse(config[key]).scheme != 'https' or not urlparse(config[key]).hostname): issues.append(key + ' must be a real HTTPS URL')
for key in ('appStoreConnectAppID', 'teamID', 'bundleIDConfirmedForRelease', 'monetization', 'copyright', 'appPrivacyPublished'):
    if not release.get(key): pending.append('metadata/release.json: ' + key)
for key, value in release['reviewContact'].items():
    if not value: pending.append('Private review contact: ' + key)
if 'CHN' in release['territories'] and not config.get('icpFilingNumber'):
    pending.append('CHN: APP filing number or documented applicable exemption confirmed by authority/Apple')
china_path = root / 'release/china/readiness.json'
if 'CHN' in release['territories']:
    if not china_path.exists():
        pending.append('CHN: account compliance and local filing applicability review')
    else:
        china = json.loads(china_path.read_text())
        checks = {item['id']: item for item in china.get('checks', [])}
        for check_id in ('state_council_decree_810', 'mainland_organization_disclosure', 'public_security_filing'):
            item = checks.get(check_id, {})
            if item.get('status') not in ('VERIFIED', 'NOT_APPLICABLE') or not item.get('evidence'):
                pending.append('CHN: ' + item.get('requirement', check_id))
pending.append('Real-device photo/iCloud deletion and recovery acceptance')
if not release.get('supportSitePublic') or not release.get('supportSiteReachabilityVerifiedOn'):
    pending.append('Live HTTPS support/privacy reachability and hosting disclosures')
if not release.get('ageRatingSubmittedOn') or not release.get('ageRatingAppleComputed'):
    pending.append('App Store Connect age rating')
if (release.get('contentRightsApprovalPending') or not release.get('remotePricingConfigured')
        or not release.get('remoteAvailabilityConfigured')):
    pending.append('App Store Connect content rights, pricing and territorial availability')
if not release.get('remoteBuildAssociatedWithVersion'):
    pending.append('Intended build associated with App Store version')
rename = release.get('rename', {})
active_rename = bool(rename) and not rename.get('resubmitted')
if active_rename:
    if not rename.get('remoteMetadataUpdated'):
        pending.append('Renamed App Store names, metadata and screenshots saved remotely')
    if not rename.get('buildUploaded'):
        pending.append('Renamed build uploaded, processed and associated with App Store version')
archive_path = rename.get('archive') if active_rename else release.get('currentSignedArchive')
archive = root / archive_path / 'Products/Applications/PhotoOrganize.app' if archive_path else None
ipa_path = root / ((rename.get('ipa') if active_rename else release.get('currentIPA')) or '')
if not archive or not archive.exists() or not ipa_path.is_file():
    pending.append('Distribution signing and App Store archive validation')
else:
    summary_path = ipa_path.parent / 'DistributionSummary.plist'
    if not summary_path.exists():
        pending.append('Distribution signing and App Store archive validation')
    else:
        summary = plistlib.loads(summary_path.read_bytes())
        app_summary = summary.get(ipa_path.name, [{}])[0]
        certificate_type = app_summary.get('certificate', {}).get('type', '')
        if 'Apple Distribution' not in certificate_type or app_summary.get('entitlements', {}).get('get-task-allow') is not False:
            issues.append('IPA does not have verified App Store distribution signing')
        with zipfile.ZipFile(ipa_path) as package:
            if any(name.lower().endswith(('.jpg', '.jpeg')) for name in package.namelist()):
                issues.append('IPA still contains a JPEG demo asset')
if archive and archive.exists():
    info = plistlib.loads((archive / 'Info.plist').read_bytes())
    intended_build = rename.get('plannedBuild') if active_rename else release.get('build')
    if info.get('CFBundleVersion') != intended_build: issues.append('Archive does not match intended build')
    if info.get('UIDeviceFamily') != [1]: issues.append('Archive unintentionally supports a non-iPhone device family')
    if info.get('ITSAppUsesNonExemptEncryption') is not False: issues.append('Archive is missing the reviewed export declaration')
    if not (archive / 'PrivacyInfo.xcprivacy').exists(): issues.append('Archive is missing its privacy manifest')
    if not info.get('CFBundleIcons'): issues.append('Archive is missing AppIcon configuration')
report = {'localChecksPassed': not issues, 'localIssues': issues, 'pendingReleaseRequirements': pending,
          'canSubmit': False, 'note': 'Local preflight is not App Store Connect validation; external requirements need live evidence.'}
out = root / 'release/local-preflight.json'
out.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
print(json.dumps(report, ensure_ascii=False, indent=2))
raise SystemExit(1 if issues or (args.strict and pending) else 0)
