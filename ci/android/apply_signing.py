#!/usr/bin/env python3
"""Adds a fixed release signing config to the Gradle file that
`flutter create` generated (Kotlin DSL or Groovy).

Reads nothing secret itself: the values live in android/key.properties,
which the workflow writes from GitHub Secrets. Fails loudly if the file
layout is not recognised, so a release is never silently signed with the
wrong key.
"""
import pathlib
import re
import sys

APP = pathlib.Path("android/app")
KTS = APP / "build.gradle.kts"
GROOVY = APP / "build.gradle"


def fail(msg: str) -> None:
    print(f"::error::apply_signing: {msg}")
    sys.exit(1)


def patch_kts(s: str) -> str:
    if "keystoreProperties" in s:
        return s
    loader = (
        "val keystoreProperties = java.util.Properties()\n"
        "val keystorePropertiesFile = rootProject.file(\"key.properties\")\n"
        "if (keystorePropertiesFile.exists()) {\n"
        "    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }\n"
        "}\n\n"
    )
    m = re.search(r"^android\s*\{\s*$", s, flags=re.M)
    if not m:
        fail("android { block not found in build.gradle.kts")
    cfg = (
        "    signingConfigs {\n"
        "        create(\"release\") {\n"
        "            keyAlias = keystoreProperties[\"keyAlias\"] as String\n"
        "            keyPassword = keystoreProperties[\"keyPassword\"] as String\n"
        "            storeFile = file(keystoreProperties[\"storeFile\"] as String)\n"
        "            storePassword = keystoreProperties[\"storePassword\"] as String\n"
        "        }\n"
        "    }\n"
    )
    s = s[: m.start()] + loader + s[m.start() : m.end()] + "\n" + cfg + s[m.end() + 1 :]
    s, n = re.subn(r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)', 'signingConfig = signingConfigs.getByName("release")', s)
    if n == 0:
        s, n = re.subn(r"(buildTypes\s*\{\s*release\s*\{)", r'\1\n            signingConfig = signingConfigs.getByName("release")', s, count=1)
    if n == 0:
        fail("release buildType not found in build.gradle.kts")
    return s


def patch_groovy(s: str) -> str:
    if "keystoreProperties" in s:
        return s
    loader = (
        "def keystoreProperties = new Properties()\n"
        "def keystorePropertiesFile = rootProject.file('key.properties')\n"
        "if (keystorePropertiesFile.exists()) {\n"
        "    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))\n"
        "}\n\n"
    )
    m = re.search(r"^android\s*\{\s*$", s, flags=re.M)
    if not m:
        fail("android { block not found in build.gradle")
    cfg = (
        "    signingConfigs {\n"
        "        release {\n"
        "            keyAlias keystoreProperties['keyAlias']\n"
        "            keyPassword keystoreProperties['keyPassword']\n"
        "            storeFile file(keystoreProperties['storeFile'])\n"
        "            storePassword keystoreProperties['storePassword']\n"
        "        }\n"
        "    }\n"
    )
    s = s[: m.start()] + loader + s[m.start() : m.end()] + "\n" + cfg + s[m.end() + 1 :]
    s, n = re.subn(r"signingConfig\s+signingConfigs\.debug", "signingConfig signingConfigs.release", s)
    if n == 0:
        s, n = re.subn(r"(buildTypes\s*\{\s*release\s*\{)", r"\1\n            signingConfig signingConfigs.release", s, count=1)
    if n == 0:
        fail("release buildType not found in build.gradle")
    return s


def main() -> None:
    if not pathlib.Path("android/key.properties").exists():
        fail("android/key.properties is missing")
    if KTS.exists():
        KTS.write_text(patch_kts(KTS.read_text()))
        print(f"signing config added to {KTS}")
    elif GROOVY.exists():
        GROOVY.write_text(patch_groovy(GROOVY.read_text()))
        print(f"signing config added to {GROOVY}")
    else:
        fail("no app gradle file found")


if __name__ == "__main__":
    main()
