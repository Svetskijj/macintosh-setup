#!/usr/bin/env python3
"""Deterministic stdlib-only Xcode project generator (no dependency install)."""
from pathlib import Path
import json, plistlib, hashlib, xml.etree.ElementTree as ET, sys
P=Path(__file__).resolve().parent
X=P/"Macintosh Mobile Companion.xcodeproj"
X.mkdir(exist_ok=True)
objs={}
def ident(s): return hashlib.sha256(s.encode()).hexdigest()[:24].upper()
def obj(keyname,isa,**values):
    key=ident(keyname); assert key not in objs; objs[key]={"isa":isa,**values}; return key
def value(v):
    if isinstance(v, dict): return "{\n"+"\n".join(f"{json.dumps(k)} = {value(w)};" for k,w in v.items())+"\n}"
    if isinstance(v,list): return "(" + ", ".join(value(w) for w in v)+",)" if v else "()"
    if isinstance(v,int): return str(v)
    return json.dumps(v,ensure_ascii=True)
def config(name, settings):
    v=[obj(name+c,"XCBuildConfiguration",buildSettings={**settings,"SWIFT_OPTIMIZATION_LEVEL":"-Onone" if c=="Debug" else "-O"},name=c) for c in ["Debug","Release"]]
    return obj(name+"configs","XCConfigurationList",buildConfigurations=v,defaultConfigurationIsVisible=0,defaultConfigurationName="Release")
def info(folder, ext=False, watch=False):
    base={"CFBundleDevelopmentRegion":"$(DEVELOPMENT_LANGUAGE)","CFBundleDisplayName":"Macintosh Timer" if ext else "Macintosh","CFBundleExecutable":"$(EXECUTABLE_NAME)","CFBundleIdentifier":"$(PRODUCT_BUNDLE_IDENTIFIER)","CFBundleInfoDictionaryVersion":"6.0","CFBundleName":"$(PRODUCT_NAME)","CFBundlePackageType":"$(PRODUCT_BUNDLE_PACKAGE_TYPE)","CFBundleShortVersionString":"0.24","CFBundleVersion":"21"}
    if folder=="Keyboard":
        base["CFBundleDisplayName"]="Macintosh Keyboard"
        base["NSExtension"]={"NSExtensionPointIdentifier":"com.apple.keyboard-service","NSExtensionPrincipalClass":"$(PRODUCT_MODULE_NAME).GraphiteKeyboardController","NSExtensionAttributes":{"PrimaryLanguage":"ru-RU","IsASCIICapable":True,"PrefersRightToLeft":False,"RequestsOpenAccess":False}}
    elif ext: base["NSExtension"]={"NSExtensionPointIdentifier":"com.apple.widgetkit-extension"}
    else:
        base["CFBundleURLTypes"]=[{"CFBundleURLSchemes":["macintoshwatch" if watch else "macintoshcompanion"]}]
        if watch:
            base.update(WKApplication=True,WKWatchOnly=True,
                NSCalendarsFullAccessUsageDescription="Apple предоставляет полный доступ к календарям. Приложение Watch читает только выбранный месяц по кнопке; не изменяет события.",
                NSRemindersFullAccessUsageDescription="Apple предоставляет полный доступ к напоминаниям. Приложение Watch показывает выбранные списки и задачи по кнопке, только чтение.")
        else: base.update(NSSupportsLiveActivities=True, UILaunchScreen={}, NSCameraUsageDescription="Камера включается только по вашему нажатию для снимка или видеозаписи.", NSMicrophoneUsageDescription="Микрофон используется только при выбранном звуке и вашем нажатии Запись для видео.",
            NSCalendarsFullAccessUsageDescription="Apple предоставляет полный доступ к календарям (чтение и запись). Приложение читает только выбранный вами месяц по кнопке, не сохраняет копии и не меняет существующие события.",
            NSRemindersFullAccessUsageDescription="Apple предоставляет полный доступ к Напоминаниям (чтение и запись). Приложение показывает выбранные списки и создаёт, переименовывает или отмечает задачи только по вашему отдельному подтверждению; без удаления и копирования данных.")
    if folder in ("Phone","Watch","Keyboard"):
        base["UIAppFonts"]=["GraphitePixelDisplay-Regular.ttf"]
    # HealthKit is optional; the application remains usable on devices where
    # Health data is unavailable. Only the two host targets receive purpose strings.
    if folder in ("Phone","Watch"):
        base["NSHealthShareUsageDescription"]="Показывать выбранные вами показатели Apple Health (до 15 категорий) только по вашей команде, без хранения показателей или передачи с устройства."
        base["NSHealthUpdateUsageDescription"]="Сохранять только одну выбранную новую отметку настроения после отдельного подтверждения, без заметок, остальных шкал и показателей."
    with open(P/folder/"Info.plist","wb") as f: plistlib.dump(base,f)
targetdefs=[
    ("Macintosh Phone","Phone","app","ios",["Phone/PhoneApp.swift","Shared/TimerState.swift","Shared/TimerView.swift","Shared/DeviceStatus.swift","Shared/PetPose.swift","Shared/PetSeason.swift","Shared/PetSeasonView.swift","Shared/MobilePetView.swift","Shared/LiveAttributes.swift","Shared/ToolboxCore.swift","Shared/EmbeddedToolboxView.swift","Shared/GraphiteNotesCore.swift","Shared/GraphiteNotesView.swift","Shared/HubHealth.swift","Shared/HubHealthTransfer.swift","Shared/HubCareCore.swift","Shared/HubCareView.swift","Shared/ChargingClockCore.swift","Shared/ChargingClockView.swift","Shared/PetOwnEvents.swift","Shared/CompanionSettings.swift","Shared/GraphiteCalendarModule.swift","Shared/GraphiteRemindersModule.swift","Shared/HMPGame.swift","Shared/HappyMacPlayground.swift","Shared/PlaygroundSprite.swift","Shared/BroCore.swift","Shared/BroMobileView.swift","Phone/CameraView.swift","Phone/CameraGate.swift","Phone/VideoCameraView.swift","Phone/SelectedPhotosView.swift","Phone/KeyboardGuideView.swift","Shared/GraphiteKeyboardCore.swift"]),
    ("Macintosh Phone Widgets","PhoneWidgets","appex","ios",["PhoneWidgets/PhoneWidgets.swift","Shared/LiveAttributes.swift","Shared/WidgetPet.swift"]),
    ("Macintosh Keyboard","Keyboard","appex","ios",["Keyboard/GraphiteKeyboardController.swift","Shared/GraphiteKeyboardCore.swift"]),
    ("Macintosh Watch","Watch","app","watch",["Watch/WatchApp.swift","Shared/TimerState.swift","Shared/TimerView.swift","Shared/DeviceStatus.swift","Shared/PetPose.swift","Shared/PetSeason.swift","Shared/PetSeasonView.swift","Shared/MobilePetView.swift","Shared/ToolboxCore.swift","Shared/EmbeddedToolboxView.swift","Shared/GraphiteNotesCore.swift","Shared/GraphiteNotesView.swift","Shared/HubHealth.swift","Shared/HubHealthTransfer.swift","Shared/HubCareCore.swift","Shared/HubCareView.swift","Shared/ChargingClockCore.swift","Shared/ChargingClockView.swift","Shared/PetOwnEvents.swift","Shared/CompanionSettings.swift","Shared/GraphiteCalendarModule.swift","Shared/GraphiteRemindersModule.swift","Shared/HMPGame.swift","Shared/HappyMacPlayground.swift","Shared/PlaygroundSprite.swift","Shared/BroCore.swift","Shared/BroMobileView.swift"]),
    ("Macintosh Watch Widgets","WatchWidgets","appex","watch",["WatchWidgets/WatchWidgets.swift","Shared/WidgetPet.swift"])
]
files={}
for name,folder,suffix,platform,sources in targetdefs:
    info(folder, suffix!="app",platform=="watch")
    for f in sources+[folder+"/Info.plist"]:
        if f not in files: files[f]=obj("file:"+f,"PBXFileReference",lastKnownFileType="sourcecode.swift" if f.endswith(".swift") else "text.plist.xml",path=f,sourceTree="<group>")
asset=None
widgetAsset=None
if "--local-mascot" in sys.argv:
    if not all((P/"PrivateMascotAssets"/f).is_file() for f in ("atlas.png","manifest.json")):
        raise SystemExit("Local optional mascot assets missing")
    asset=obj("localMascotFolder","PBXFileReference",lastKnownFileType="folder",path="PrivateMascotAssets",sourceTree="<group>")
    if not (P/"PrivateWidgetMascot.png").is_file(): raise SystemExit("Local optional static widget pose missing")
    widgetAsset=obj("localWidgetPose","PBXFileReference",lastKnownFileType="image.png",path="PrivateWidgetMascot.png",sourceTree="<group>")

fontAsset=obj("graphitePixelFont","PBXFileReference",lastKnownFileType="file",path="Assets/GraphitePixelDisplay-Regular.ttf",sourceTree="<group>")
fontLicense=obj("graphitePixelLicense","PBXFileReference",lastKnownFileType="text",path="Assets/GraphitePixelDisplay-LICENSE.txt",sourceTree="<group>")
appIcons={folder:obj("appicon:"+folder,"PBXFileReference",lastKnownFileType="folder.assetcatalog",path=folder+"/Assets.xcassets",sourceTree="<group>") for folder in ("Phone","Watch")}
products={}
for name,folder,suffix,platform,sources in targetdefs:
    products[name]=obj("product:"+name,"PBXFileReference",explicitFileType="wrapper.application" if suffix=="app" else "wrapper.app-extension",includeInIndex=0,path=name+"."+suffix,sourceTree="BUILT_PRODUCTS_DIR")
productgroup=obj("products","PBXGroup",children=list(products.values()),name="Products",sourceTree="<group>")
rootgroup=obj("rootgroup","PBXGroup",children=list(files.values())+([asset] if asset else [])+([widgetAsset] if widgetAsset else [])+[fontAsset,fontLicense]+list(appIcons.values())+[productgroup],sourceTree="<group>")
project=ident("project")
targids=[]
for name,folder,suffix,platform,sources in targetdefs:
    isapp=suffix=="app"; ios=platform=="ios"
    settings={"PRODUCT_NAME":"$(TARGET_NAME)","PRODUCT_BUNDLE_IDENTIFIER":("local.macintoshtimer.phone" if ios else "local.macintoshtimer.watch")+("" if isapp else ".keyboard" if folder=="Keyboard" else ".widgets"),"INFOPLIST_FILE":folder+"/Info.plist","CODE_SIGN_STYLE":"Automatic","SDKROOT":"iphoneos" if ios else "watchos","SWIFT_VERSION":"5.0","GENERATE_INFOPLIST_FILE":"NO","SUPPORTED_PLATFORMS":"iphoneos iphonesimulator" if ios else "watchos watchsimulator","TARGETED_DEVICE_FAMILY":"1,2" if ios else "4","SKIP_INSTALL":"NO" if isapp else "YES","LD_RUNPATH_SEARCH_PATHS":["$(inherited)","@executable_path/Frameworks","@executable_path/../../Frameworks"]}
    settings["IPHONEOS_DEPLOYMENT_TARGET" if ios else "WATCHOS_DEPLOYMENT_TARGET"]="17.0" if ios else "10.0"
    if isapp:
        settings["ASSETCATALOG_COMPILER_APPICON_NAME"]="AppIcon"
        settings["CODE_SIGN_ENTITLEMENTS"]="HubHealthKit.entitlements"
        settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"]=["$(inherited)","HUB_HEALTHKIT_ENABLED"]

    if not isapp: settings["APPLICATION_EXTENSION_API_ONLY"]="YES"
    if ios: settings["SUPPORTS_MACCATALYST"]="NO"
    phases=[]
    builds=[obj("build:"+name+":"+s,"PBXBuildFile",fileRef=files[s]) for s in sources]
    phases.append(obj("sources:"+name,"PBXSourcesBuildPhase",buildActionMask=2147483647,files=builds,runOnlyForDeploymentPostprocessing=0))
    phases.append(obj("frameworks:"+name,"PBXFrameworksBuildPhase",buildActionMask=2147483647,files=[],runOnlyForDeploymentPostprocessing=0))
    resource_files=[obj("asset:"+name,"PBXBuildFile",fileRef=asset)] if isapp and asset else ([obj("widgetAsset:"+name,"PBXBuildFile",fileRef=widgetAsset)] if not isapp and folder!="Keyboard" and widgetAsset else [])
    if isapp:
        resource_files.append(obj("icon:"+name,"PBXBuildFile",fileRef=appIcons[folder]))
    if folder in ("Phone","Watch","Keyboard"):
        resource_files.append(obj("font:"+name,"PBXBuildFile",fileRef=fontAsset))
        resource_files.append(obj("fontLicense:"+name,"PBXBuildFile",fileRef=fontLicense))
    phases.append(obj("resources:"+name,"PBXResourcesBuildPhase",buildActionMask=2147483647,files=resource_files,runOnlyForDeploymentPostprocessing=0))
    deps=[]
    if isapp:
        embedded=[name+" Widgets"]+(["Macintosh Keyboard"] if name=="Macintosh Phone" else [])
        builds=[]
        for other in embedded:
            builds.append(obj("embed:"+other,"PBXBuildFile",fileRef=products[other],settings={"ATTRIBUTES":["RemoveHeadersOnCopy"]}))
            proxy=obj("proxy:"+other,"PBXContainerItemProxy",containerPortal=project,proxyType=1,remoteGlobalIDString=ident("target:"+other),remoteInfo=other)
            deps.append(obj("dep:"+other,"PBXTargetDependency",target=ident("target:"+other),targetProxy=proxy))
        phases.append(obj("extensions:"+name,"PBXCopyFilesBuildPhase",buildActionMask=2147483647,dstPath="",dstSubfolderSpec=13,files=builds,name="Embed App Extensions",runOnlyForDeploymentPostprocessing=0))
    targids.append(obj("target:"+name,"PBXNativeTarget",buildConfigurationList=config(name,settings),buildPhases=phases,buildRules=[],dependencies=deps,name=name,productName=name,productReference=products[name],productType="com.apple.product-type.application" if isapp else "com.apple.product-type.app-extension"))
obj("project","PBXProject",attributes={"LastSwiftUpdateCheck":"1600","LastUpgradeCheck":"1600","BuildIndependentTargetsInParallel":"YES",
    "TargetAttributes":{ident("target:"+name):{"SystemCapabilities":{"com.apple.HealthKit":{"enabled":1}}} for name,folder,suffix,platform,sources in targetdefs if suffix=="app"}},buildConfigurationList=config("project",{"CLANG_ENABLE_MODULES":"YES","SWIFT_VERSION":"5.0"}),compatibilityVersion="Xcode 14.0",developmentRegion="en",hasScannedForEncodings=0,knownRegions=["en","Base"],mainGroup=rootgroup,productRefGroup=productgroup,projectDirPath="",projectRoot="",targets=targids)
(X/"project.pbxproj").write_text("// !$*UTF8*$!\n"+value({"archiveVersion":1,"classes":{},"objectVersion":56,"objects":objs,"rootObject":project})+"\n")
for name,folder,suffix,platform,sources in targetdefs:
    if suffix!="app": continue
    scheme=ET.Element("Scheme",LastUpgradeVersion="1600",version="1.7")
    build=ET.SubElement(scheme,"BuildAction",parallelizeBuildables="YES",buildImplicitDependencies="YES")
    entry=ET.SubElement(ET.SubElement(build,"BuildActionEntries"),"BuildActionEntry",buildForTesting="YES",buildForRunning="YES",buildForProfiling="YES",buildForArchiving="YES",buildForAnalyzing="YES")
    ref={"BuildableIdentifier":"primary","BlueprintIdentifier":ident("target:"+name),"BuildableName":name+".app","BlueprintName":name,"ReferencedContainer":"container:"+X.name}
    ET.SubElement(entry,"BuildableReference",ref)
    launch=ET.SubElement(scheme,"LaunchAction",buildConfiguration="Debug",selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB",launchStyle="0",useCustomWorkingDirectory="NO",ignoresPersistentStateOnLaunch="NO",debugDocumentVersioning="YES",debugServiceExtension="internal",allowLocationSimulation="YES")
    ET.SubElement(ET.SubElement(launch,"BuildableProductRunnable",runnableDebuggingMode="0"),"BuildableReference",ref)
    ET.SubElement(scheme,"AnalyzeAction",buildConfiguration="Debug")
    ET.SubElement(scheme,"ArchiveAction",buildConfiguration="Release",revealArchiveInOrganizer="YES")
    d=X/"xcshareddata"/"xcschemes";d.mkdir(parents=True,exist_ok=True)
    ET.ElementTree(scheme).write(d/(name+".xcscheme"),encoding="utf-8",xml_declaration=True)
print("Created native Xcode project with two apps and two embedded extensions")
