#!/usr/bin/env python3
"""Fills .github/altstore/source.json with the published releases, for AltStore and SideStore.

Reads the releases from GitHub's API as JSON on stdin, and prints the source. Versions and permissions come from the
IPAs themselves, because AltStore refuses to install an app that differs from its listing.
"""
import io
import json
import pathlib
import plistlib
import re
import sys
import urllib.request
import zipfile

TEMPLATE = pathlib.Path(__file__).parent.parent / ".github/altstore/source.json"


def info(url):
    """The Info.plist of the app in an IPA."""
    with urllib.request.urlopen(url, timeout=60) as response:
        ipa = zipfile.ZipFile(io.BytesIO(response.read()))
    name = next(name for name in ipa.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name))
    return plistlib.loads(ipa.read(name))


def summary(notes):
    """The introduction of the release notes, without Markdown, which AltStore would show as it is."""
    text = re.split(r"^## ", notes.replace("\r\n", "\n"), maxsplit=1, flags=re.MULTILINE)[0]
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    return re.sub(r"\*\*|`", "", text).strip()


def main():
    source = json.loads(TEMPLATE.read_text())
    app = source["apps"][0]
    versions = []
    for release in json.load(sys.stdin):
        asset = next((asset for asset in release["assets"] if asset["name"].endswith(".ipa")), None)
        if release["draft"] or asset is None:
            continue
        plist = info(asset["browser_download_url"])
        if plist["CFBundleIdentifier"] != app["bundleIdentifier"]:
            sys.exit(f"{asset['name']} is {plist['CFBundleIdentifier']}, not {app['bundleIdentifier']}")
        versions.append((plist, {
            "version": plist["CFBundleShortVersionString"],
            "buildVersion": plist["CFBundleVersion"],
            "date": release["published_at"][:10],
            "localizedDescription": summary(release["body"] or ""),
            "downloadURL": asset["browser_download_url"],
            "size": asset["size"],
            "minOSVersion": plist["MinimumOSVersion"],
        }))
    # AltStore takes the first one for the newest.
    versions.sort(key=lambda item: [int(part) for part in item[1]["version"].split(".")], reverse=True)
    if versions:
        newest = versions[0][0]
        app["versions"] = [version for _, version in versions]
        app["appPermissions"] = {
            # Those in App/Ephyra.entitlements. AltStore refuses an app with others, but not one with fewer.
            "entitlements": ["com.apple.security.application-groups"],
            "privacy": {key: text for key, text in newest.items() if key.endswith("UsageDescription")},
        }
    else:
        source["apps"] = []
    json.dump(source, sys.stdout, indent=2, ensure_ascii=False)
    print()


main()
