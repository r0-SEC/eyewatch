#!/usr/bin/env python3
"""Regenerates eyewatch.xcodeproj (project.pbxproj + the shared scheme).

Why this exists: the project is maintained without Xcode (the owner works on Windows),
so adding a Swift file to the app means listing it in project.pbxproj. Add the file name
to APP_SOURCES / TEST_SOURCES below and run:

    python3 tools/generate_xcodeproj.py

If you DO open the project in Xcode and change settings through its UI, do not run this
script afterwards without checking `git diff` - it rewrites the whole project file.
"""
import hashlib
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJECT_DIR = os.path.join(ROOT, "eyewatch.xcodeproj")

APP = "eyewatch"
TESTS = "eyewatchTests"
DEPLOYMENT_TARGET = "16.0"

APP_SOURCES = [
    "App.swift",
    "ContentView.swift",
    "LibraryStore.swift",
    "MediaFileOperations.swift",
    "MediaItem.swift",
    "MediaLibrary.swift",
    "PlayerModel.swift",
    "PlayerView.swift",
    "SubtitleCue.swift",
    "SubtitleParser.swift",
    "SubtitleSettingsView.swift",
]
TEST_SOURCES = [
    "MediaFileOperationsTests.swift",
    "MediaLibraryTests.swift",
    "SubtitleParserTests.swift",
]


def oid(key):
    """Stable 24-hex-digit object id derived from a name."""
    return hashlib.md5(("eyewatch:" + key).encode()).hexdigest()[:24].upper()


def q(value):
    """Quote a pbxproj string only when needed."""
    if value != "" and re.fullmatch(r"[A-Za-z0-9_./]+", value):
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def obj(fields, indent="\t\t"):
    """Single-line object body, e.g. {isa = X; a = b;}"""
    return "{" + " ".join(f"{k} = {v};" for k, v in fields) + "}"


def settings(d, indent="\t\t\t\t"):
    lines = []
    for key in sorted(d):
        v = d[key]
        if isinstance(v, list):
            inner = "".join(f"\n{indent}\t{q(x)}," for x in v)
            lines.append(f"{indent}{key} = ({inner}\n{indent});")
        else:
            lines.append(f"{indent}{key} = {q(v)};")
    return "\n".join(lines)


# ---------------------------------------------------------------- ids
PROJECT = oid("project")
MAIN_GROUP = oid("group.main")
APP_GROUP = oid("group.app")
TESTS_GROUP = oid("group.tests")
CONFIG_GROUP = oid("group.config")
PRODUCTS_GROUP = oid("group.products")

APP_PRODUCT = oid("product.app")
TESTS_PRODUCT = oid("product.tests")
XCCONFIG_REF = oid("file.xcconfig")
INFO_PLIST_REF = oid("file.infoplist")
ASSETS_REF = oid("file.assets")

APP_TARGET = oid("target.app")
TESTS_TARGET = oid("target.tests")
APP_SOURCES_PHASE = oid("phase.app.sources")
APP_FRAMEWORKS_PHASE = oid("phase.app.frameworks")
APP_RESOURCES_PHASE = oid("phase.app.resources")
TESTS_SOURCES_PHASE = oid("phase.tests.sources")
TESTS_FRAMEWORKS_PHASE = oid("phase.tests.frameworks")
TESTS_RESOURCES_PHASE = oid("phase.tests.resources")
ASSETS_BUILD_FILE = oid("buildfile.assets")
TARGET_PROXY = oid("proxy")
TARGET_DEPENDENCY = oid("dependency")

PROJECT_CONFIG_LIST = oid("configlist.project")
APP_CONFIG_LIST = oid("configlist.app")
TESTS_CONFIG_LIST = oid("configlist.tests")
PROJECT_DEBUG = oid("config.project.debug")
PROJECT_RELEASE = oid("config.project.release")
APP_DEBUG = oid("config.app.debug")
APP_RELEASE = oid("config.app.release")
TESTS_DEBUG = oid("config.tests.debug")
TESTS_RELEASE = oid("config.tests.release")


def build_pbxproj():
    out = []
    w = out.append
    w("// !$*UTF8*$!")
    w("{")
    w("\tarchiveVersion = 1;")
    w("\tclasses = {")
    w("\t};")
    w("\tobjectVersion = 56;")
    w("\tobjects = {")
    w("")

    # PBXBuildFile
    w("/* Begin PBXBuildFile section */")
    for name in APP_SOURCES:
        w(f"\t\t{oid('build.app.' + name)} = {obj([('isa', 'PBXBuildFile'), ('fileRef', oid('file.app.' + name))])};")
    w(f"\t\t{ASSETS_BUILD_FILE} = {obj([('isa', 'PBXBuildFile'), ('fileRef', ASSETS_REF)])};")
    for name in TEST_SOURCES:
        w(f"\t\t{oid('build.tests.' + name)} = {obj([('isa', 'PBXBuildFile'), ('fileRef', oid('file.tests.' + name))])};")
    w("/* End PBXBuildFile section */")
    w("")

    # PBXContainerItemProxy
    w("/* Begin PBXContainerItemProxy section */")
    w(f"\t\t{TARGET_PROXY} = {obj([('isa', 'PBXContainerItemProxy'), ('containerPortal', PROJECT), ('proxyType', '1'), ('remoteGlobalIDString', APP_TARGET), ('remoteInfo', q(APP))])};")
    w("/* End PBXContainerItemProxy section */")
    w("")

    # PBXFileReference
    w("/* Begin PBXFileReference section */")
    w(f"\t\t{APP_PRODUCT} = {obj([('isa', 'PBXFileReference'), ('explicitFileType', 'wrapper.application'), ('includeInIndex', '0'), ('path', q(APP + '.app')), ('sourceTree', 'BUILT_PRODUCTS_DIR')])};")
    w(f"\t\t{TESTS_PRODUCT} = {obj([('isa', 'PBXFileReference'), ('explicitFileType', 'wrapper.cfbundle'), ('includeInIndex', '0'), ('path', q(TESTS + '.xctest')), ('sourceTree', 'BUILT_PRODUCTS_DIR')])};")
    for name in APP_SOURCES:
        w(f"\t\t{oid('file.app.' + name)} = {obj([('isa', 'PBXFileReference'), ('lastKnownFileType', 'sourcecode.swift'), ('path', q(name)), ('sourceTree', q('<group>'))])};")
    w(f"\t\t{ASSETS_REF} = {obj([('isa', 'PBXFileReference'), ('lastKnownFileType', 'folder.assetcatalog'), ('path', 'Assets.xcassets'), ('sourceTree', q('<group>'))])};")
    w(f"\t\t{INFO_PLIST_REF} = {obj([('isa', 'PBXFileReference'), ('lastKnownFileType', 'text.plist.xml'), ('path', 'Info.plist'), ('sourceTree', q('<group>'))])};")
    for name in TEST_SOURCES:
        w(f"\t\t{oid('file.tests.' + name)} = {obj([('isa', 'PBXFileReference'), ('lastKnownFileType', 'sourcecode.swift'), ('path', q(name)), ('sourceTree', q('<group>'))])};")
    w(f"\t\t{XCCONFIG_REF} = {obj([('isa', 'PBXFileReference'), ('lastKnownFileType', 'text.xcconfig'), ('path', 'eyewatch.xcconfig'), ('sourceTree', q('<group>'))])};")
    w("/* End PBXFileReference section */")
    w("")

    # PBXFrameworksBuildPhase
    w("/* Begin PBXFrameworksBuildPhase section */")
    for phase in (APP_FRAMEWORKS_PHASE, TESTS_FRAMEWORKS_PHASE):
        w(f"\t\t{phase} = {obj([('isa', 'PBXFrameworksBuildPhase'), ('buildActionMask', '2147483647'), ('files', '()'), ('runOnlyForDeploymentPostprocessing', '0')])};")
    w("/* End PBXFrameworksBuildPhase section */")
    w("")

    # PBXGroup
    def group(gid, children, name=None, path=None):
        fields = [("isa", "PBXGroup"), ("children", "(" + ",".join(children) + ",)" if children else "()")]
        if name:
            fields.append(("name", q(name)))
        if path:
            fields.append(("path", q(path)))
        fields.append(("sourceTree", q("<group>")))
        return f"\t\t{gid} = {obj(fields)};"

    w("/* Begin PBXGroup section */")
    w(group(MAIN_GROUP, [APP_GROUP, TESTS_GROUP, CONFIG_GROUP, PRODUCTS_GROUP]))
    w(group(APP_GROUP,
            [oid("file.app." + n) for n in APP_SOURCES] + [ASSETS_REF, INFO_PLIST_REF],
            path=APP))
    w(group(TESTS_GROUP, [oid("file.tests." + n) for n in TEST_SOURCES], path=TESTS))
    w(group(CONFIG_GROUP, [XCCONFIG_REF], path="Config"))
    w(group(PRODUCTS_GROUP, [APP_PRODUCT, TESTS_PRODUCT], name="Products"))
    w("/* End PBXGroup section */")
    w("")

    # PBXNativeTarget
    w("/* Begin PBXNativeTarget section */")
    w(f"\t\t{APP_TARGET} = {obj([('isa', 'PBXNativeTarget'), ('buildConfigurationList', APP_CONFIG_LIST), ('buildPhases', '(' + ','.join([APP_SOURCES_PHASE, APP_FRAMEWORKS_PHASE, APP_RESOURCES_PHASE]) + ',)'), ('buildRules', '()'), ('dependencies', '()'), ('name', q(APP)), ('productName', q(APP)), ('productReference', APP_PRODUCT), ('productType', q('com.apple.product-type.application'))])};")
    w(f"\t\t{TESTS_TARGET} = {obj([('isa', 'PBXNativeTarget'), ('buildConfigurationList', TESTS_CONFIG_LIST), ('buildPhases', '(' + ','.join([TESTS_SOURCES_PHASE, TESTS_FRAMEWORKS_PHASE, TESTS_RESOURCES_PHASE]) + ',)'), ('buildRules', '()'), ('dependencies', '(' + TARGET_DEPENDENCY + ',)'), ('name', q(TESTS)), ('productName', q(TESTS)), ('productReference', TESTS_PRODUCT), ('productType', q('com.apple.product-type.bundle.unit-test'))])};")
    w("/* End PBXNativeTarget section */")
    w("")

    # PBXProject
    w("/* Begin PBXProject section */")
    attrs = (
        "{BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 1500; LastUpgradeCheck = 1500; "
        f"TargetAttributes = {{{APP_TARGET} = {{CreatedOnToolsVersion = 15.0;}}; "
        f"{TESTS_TARGET} = {{CreatedOnToolsVersion = 15.0; TestTargetID = {APP_TARGET};}};}};}}"
    )
    w(f"\t\t{PROJECT} = {obj([('isa', 'PBXProject'), ('attributes', attrs), ('buildConfigurationList', PROJECT_CONFIG_LIST), ('compatibilityVersion', q('Xcode 14.0')), ('developmentRegion', 'en'), ('hasScannedForEncodings', '0'), ('knownRegions', '(en,Base,)'), ('mainGroup', MAIN_GROUP), ('productRefGroup', PRODUCTS_GROUP), ('projectDirPath', q('')), ('projectRoot', q('')), ('targets', '(' + APP_TARGET + ',' + TESTS_TARGET + ',)')])};")
    w("/* End PBXProject section */")
    w("")

    # PBXResourcesBuildPhase
    w("/* Begin PBXResourcesBuildPhase section */")
    w(f"\t\t{APP_RESOURCES_PHASE} = {obj([('isa', 'PBXResourcesBuildPhase'), ('buildActionMask', '2147483647'), ('files', '(' + ASSETS_BUILD_FILE + ',)'), ('runOnlyForDeploymentPostprocessing', '0')])};")
    w(f"\t\t{TESTS_RESOURCES_PHASE} = {obj([('isa', 'PBXResourcesBuildPhase'), ('buildActionMask', '2147483647'), ('files', '()'), ('runOnlyForDeploymentPostprocessing', '0')])};")
    w("/* End PBXResourcesBuildPhase section */")
    w("")

    # PBXSourcesBuildPhase
    w("/* Begin PBXSourcesBuildPhase section */")
    w(f"\t\t{APP_SOURCES_PHASE} = {obj([('isa', 'PBXSourcesBuildPhase'), ('buildActionMask', '2147483647'), ('files', '(' + ','.join(oid('build.app.' + n) for n in APP_SOURCES) + ',)'), ('runOnlyForDeploymentPostprocessing', '0')])};")
    w(f"\t\t{TESTS_SOURCES_PHASE} = {obj([('isa', 'PBXSourcesBuildPhase'), ('buildActionMask', '2147483647'), ('files', '(' + ','.join(oid('build.tests.' + n) for n in TEST_SOURCES) + ',)'), ('runOnlyForDeploymentPostprocessing', '0')])};")
    w("/* End PBXSourcesBuildPhase section */")
    w("")

    # PBXTargetDependency
    w("/* Begin PBXTargetDependency section */")
    w(f"\t\t{TARGET_DEPENDENCY} = {obj([('isa', 'PBXTargetDependency'), ('target', APP_TARGET), ('targetProxy', TARGET_PROXY)])};")
    w("/* End PBXTargetDependency section */")
    w("")

    # XCBuildConfiguration
    project_common = {
        "ALWAYS_SEARCH_USER_PATHS": "NO",
        "CLANG_ANALYZER_NONNULL": "YES",
        "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "COPY_PHASE_STRIP": "NO",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "IPHONEOS_DEPLOYMENT_TARGET": DEPLOYMENT_TARGET,
        "SDKROOT": "iphoneos",
    }
    project_debug = dict(project_common, **{
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_TESTABILITY": "YES",
        "GCC_DYNAMIC_NO_PIC": "NO",
        "GCC_OPTIMIZATION_LEVEL": "0",
        "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"],
        "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
        "ONLY_ACTIVE_ARCH": "YES",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
        "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
    })
    project_release = dict(project_common, **{
        "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
        "ENABLE_NS_ASSERTIONS": "NO",
        "SWIFT_COMPILATION_MODE": "wholemodule",
        "SWIFT_OPTIMIZATION_LEVEL": "-O",
        "VALIDATE_PRODUCT": "YES",
    })
    app_common = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": "eyewatch/Info.plist",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
        "MARKETING_VERSION": "1.0",
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "SWIFT_EMIT_LOC_STRINGS": "YES",
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "1",
    }
    tests_common = {
        "BUNDLE_LOADER": "$(TEST_HOST)",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": "YES",
        "IPHONEOS_DEPLOYMENT_TARGET": DEPLOYMENT_TARGET,
        "MARKETING_VERSION": "1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": "$(EYEWATCH_BUNDLE_ID).tests",
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "SWIFT_EMIT_LOC_STRINGS": "NO",
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "1",
        "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/eyewatch.app/eyewatch",
    }

    def config(cid, name, build_settings, base=None):
        lines = [f"\t\t{cid} = {{", "\t\t\tisa = XCBuildConfiguration;"]
        if base:
            lines.append(f"\t\t\tbaseConfigurationReference = {base};")
        lines.append("\t\t\tbuildSettings = {")
        lines.append(settings(build_settings))
        lines.append("\t\t\t};")
        lines.append(f"\t\t\tname = {name};")
        lines.append("\t\t};")
        return "\n".join(lines)

    w("/* Begin XCBuildConfiguration section */")
    w(config(PROJECT_DEBUG, "Debug", project_debug))
    w(config(PROJECT_RELEASE, "Release", project_release))
    w(config(APP_DEBUG, "Debug", app_common, XCCONFIG_REF))
    w(config(APP_RELEASE, "Release", app_common, XCCONFIG_REF))
    w(config(TESTS_DEBUG, "Debug", tests_common, XCCONFIG_REF))
    w(config(TESTS_RELEASE, "Release", tests_common, XCCONFIG_REF))
    w("/* End XCBuildConfiguration section */")
    w("")

    # XCConfigurationList
    w("/* Begin XCConfigurationList section */")
    for lid, dbg, rel in ((PROJECT_CONFIG_LIST, PROJECT_DEBUG, PROJECT_RELEASE),
                          (APP_CONFIG_LIST, APP_DEBUG, APP_RELEASE),
                          (TESTS_CONFIG_LIST, TESTS_DEBUG, TESTS_RELEASE)):
        w(f"\t\t{lid} = {obj([('isa', 'XCConfigurationList'), ('buildConfigurations', '(' + dbg + ',' + rel + ',)'), ('defaultConfigurationIsVisible', '0'), ('defaultConfigurationName', 'Release')])};")
    w("/* End XCConfigurationList section */")
    w("")
    w("\t};")
    w(f"\trootObject = {PROJECT};")
    w("}")
    return "\n".join(out) + "\n"


def build_scheme():
    def ref(target_id, built, name):
        return (f'<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{target_id}" '
                f'BuildableName = "{built}" BlueprintName = "{name}" ReferencedContainer = "container:eyewatch.xcodeproj">\n'
                f'</BuildableReference>')
    app_ref = ref(APP_TARGET, APP + ".app", APP)
    test_ref = ref(TESTS_TARGET, TESTS + ".xctest", TESTS)
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1500"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            {app_ref}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            {test_ref}
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         {app_ref}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         {app_ref}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
'''


def check_files_exist():
    missing = []
    for name in APP_SOURCES:
        if not os.path.exists(os.path.join(ROOT, APP, name)):
            missing.append(os.path.join(APP, name))
    for name in TEST_SOURCES:
        if not os.path.exists(os.path.join(ROOT, TESTS, name)):
            missing.append(os.path.join(TESTS, name))
    for extra in (os.path.join(APP, "Info.plist"), os.path.join(APP, "Assets.xcassets"),
                  os.path.join("Config", "eyewatch.xcconfig")):
        if not os.path.exists(os.path.join(ROOT, extra)):
            missing.append(extra)
    # Swift files on disk that are not in the project are almost always a mistake.
    for folder, listed in ((APP, APP_SOURCES), (TESTS, TEST_SOURCES)):
        for name in sorted(os.listdir(os.path.join(ROOT, folder))):
            if name.endswith(".swift") and name not in listed:
                missing.append(f"{folder}/{name} exists on disk but is not listed in this script")
    return missing


def main():
    problems = check_files_exist()
    if problems:
        print("Problems found:\n  " + "\n  ".join(problems), file=sys.stderr)
        return 1
    ids = [oid(k) for k in ()]  # (ids are checked for collisions below)
    pbx = build_pbxproj()
    found = re.findall(r"^\t\t([0-9A-F]{24}) = ", pbx, flags=re.M)
    if len(found) != len(set(found)):
        print("Duplicate object ids generated", file=sys.stderr)
        return 1
    os.makedirs(os.path.join(PROJECT_DIR, "xcshareddata", "xcschemes"), exist_ok=True)
    with open(os.path.join(PROJECT_DIR, "project.pbxproj"), "w") as f:
        f.write(pbx)
    with open(os.path.join(PROJECT_DIR, "xcshareddata", "xcschemes", APP + ".xcscheme"), "w") as f:
        f.write(build_scheme())
    print(f"Wrote {PROJECT_DIR} ({len(found)} objects)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
