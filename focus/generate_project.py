#!/usr/bin/env python3
"""Standalone Focus QA native project, deterministic and no dependencies."""
from pathlib import Path
import json, plistlib, hashlib, xml.etree.ElementTree as ET
P=Path(__file__).resolve().parent
X=P/"Macintosh Focus QA.xcodeproj";X.mkdir(exist_ok=True)
objs={}
def ident(s):return hashlib.sha256(s.encode()).hexdigest()[:24].upper()
def obj(keyname,isa,**values):
 key=ident(keyname);assert key not in objs;objs[key]={"isa":isa,**values};return key
def value(v):
 if isinstance(v,dict):return "{\n"+"\n".join(f"{json.dumps(k)} = {value(w)};" for k,w in v.items())+"\n}"
 if isinstance(v,list):return "("+", ".join(value(w) for w in v)+",)" if v else "()"
 if isinstance(v,int):return str(v)
 return json.dumps(v,ensure_ascii=True)
def config(name,settings):
 a=[obj(name+c,"XCBuildConfiguration",buildSettings={**settings,"SWIFT_OPTIMIZATION_LEVEL":"-Onone" if c=="Debug" else "-O"},name=c) for c in ("Debug","Release")]
 return obj(name+"configs","XCConfigurationList",buildConfigurations=a,defaultConfigurationIsVisible=0,defaultConfigurationName="Debug")
targetdefs=[("Macintosh Focus Phone","Phone","ios"),("Macintosh Focus Watch","Watch","watch"),("Macintosh Focus Mac","Mac","mac")]
sources=["Shared/FocusSession.swift","Shared/FocusCore.swift","Shared/FocusDisk.swift","Shared/FocusStore.swift","Shared/FocusUI.swift","Shared/FocusApp.swift"]
files={}
for f in sources:
 files[f]=obj("file:"+f,"PBXFileReference",lastKnownFileType="sourcecode.swift",path=f,sourceTree="<group>")
assets={}
for name,folder,platform in targetdefs:
 base={"CFBundleDevelopmentRegion":"$(DEVELOPMENT_LANGUAGE)","CFBundleDisplayName":"Macintosh Focus","CFBundleExecutable":"$(EXECUTABLE_NAME)","CFBundleIdentifier":"$(PRODUCT_BUNDLE_IDENTIFIER)","CFBundleInfoDictionaryVersion":"6.0","CFBundleName":"$(PRODUCT_NAME)","CFBundlePackageType":"$(PRODUCT_BUNDLE_PACKAGE_TYPE)","CFBundleShortVersionString":"0.1","CFBundleVersion":"1",
       "CFBundleURLTypes":[{"CFBundleURLSchemes":["macintoshfocusqa"]}]}
 if platform=="ios":base.update(UILaunchScreen={},UIAppFonts=["GraphitePixelDisplay-Regular.ttf"])
 if platform=="watch":base.update(WKApplication=True,WKWatchOnly=True,UIAppFonts=["GraphitePixelDisplay-Regular.ttf"])
 if platform=="mac":base.update(NSPrincipalClass="NSApplication",LSApplicationCategoryType="public.app-category.productivity")
 with open(P/folder/"Info.plist","wb") as fh:plistlib.dump(base,fh)
 f=folder+"/Info.plist";files[f]=obj("file:"+f,"PBXFileReference",lastKnownFileType="text.plist.xml",path=f,sourceTree="<group>")
 assets[folder]=obj("icon:"+folder,"PBXFileReference",lastKnownFileType="folder.assetcatalog",path=folder+"/Assets.xcassets",sourceTree="<group>")
font=obj("font","PBXFileReference",lastKnownFileType="file",path="Assets/GraphitePixelDisplay-Regular.ttf",sourceTree="<group>")
license=obj("license","PBXFileReference",lastKnownFileType="text",path="Assets/GraphitePixelDisplay-LICENSE.txt",sourceTree="<group>")
products={name:obj("product:"+name,"PBXFileReference",explicitFileType="wrapper.application",includeInIndex=0,path=name+".app",sourceTree="BUILT_PRODUCTS_DIR") for name,_,_ in targetdefs}
productgroup=obj("products","PBXGroup",children=list(products.values()),name="Products",sourceTree="<group>")
rootgroup=obj("rootgroup","PBXGroup",children=list(files.values())+list(assets.values())+[font,license,productgroup],sourceTree="<group>")
targids=[]
for name,folder,platform in targetdefs:
 settings={"PRODUCT_NAME":"$(TARGET_NAME)","PRODUCT_BUNDLE_IDENTIFIER":"org.example.macintoshfocus.qa."+folder.lower(),"INFOPLIST_FILE":folder+"/Info.plist","CODE_SIGN_STYLE":"Automatic","SWIFT_VERSION":"5.0","GENERATE_INFOPLIST_FILE":"NO","SKIP_INSTALL":"NO","ASSETCATALOG_COMPILER_APPICON_NAME":"AppIcon"}
 if platform=="ios":settings.update(SDKROOT="iphoneos",SUPPORTED_PLATFORMS="iphoneos iphonesimulator",TARGETED_DEVICE_FAMILY="1,2",IPHONEOS_DEPLOYMENT_TARGET="17.0",SUPPORTS_MACCATALYST="NO")
 if platform=="watch":settings.update(SDKROOT="watchos",SUPPORTED_PLATFORMS="watchos watchsimulator",TARGETED_DEVICE_FAMILY="4",WATCHOS_DEPLOYMENT_TARGET="10.0")
 if platform=="mac":settings.update(SDKROOT="macosx",SUPPORTED_PLATFORMS="macosx",MACOSX_DEPLOYMENT_TARGET="14.0",ENABLE_APP_SANDBOX="YES",ENABLE_USER_SELECTED_FILES="readwrite")
 builds=[obj("build:"+name+":"+s,"PBXBuildFile",fileRef=files[s]) for s in sources]
 phases=[obj("sources:"+name,"PBXSourcesBuildPhase",buildActionMask=2147483647,files=builds,runOnlyForDeploymentPostprocessing=0),obj("frameworks:"+name,"PBXFrameworksBuildPhase",buildActionMask=2147483647,files=[],runOnlyForDeploymentPostprocessing=0)]
 r=[obj("resource:"+name+":"+key,"PBXBuildFile",fileRef=ref) for key,ref in (("icon",assets[folder]),("font",font),("license",license))]
 phases.append(obj("resources:"+name,"PBXResourcesBuildPhase",buildActionMask=2147483647,files=r,runOnlyForDeploymentPostprocessing=0))
 targids.append(obj("target:"+name,"PBXNativeTarget",buildConfigurationList=config(name,settings),buildPhases=phases,buildRules=[],dependencies=[],name=name,productName=name,productReference=products[name],productType="com.apple.product-type.application"))
project=obj("project","PBXProject",attributes={"LastSwiftUpdateCheck":"1600","LastUpgradeCheck":"1600","BuildIndependentTargetsInParallel":"YES"},buildConfigurationList=config("project",{"CLANG_ENABLE_MODULES":"YES","SWIFT_VERSION":"5.0"}),compatibilityVersion="Xcode 14.0",developmentRegion="en",hasScannedForEncodings=0,knownRegions=["en","ru","Base"],mainGroup=rootgroup,productRefGroup=productgroup,projectDirPath="",projectRoot="",targets=targids)
(X/"project.pbxproj").write_text("// !$*UTF8*$!\n"+value({"archiveVersion":1,"classes":{},"objectVersion":56,"objects":objs,"rootObject":project})+"\n")
for name,folder,platform in targetdefs:
 scheme=ET.Element("Scheme",LastUpgradeVersion="1600",version="1.7")
 build=ET.SubElement(scheme,"BuildAction",parallelizeBuildables="YES",buildImplicitDependencies="YES")
 entry=ET.SubElement(ET.SubElement(build,"BuildActionEntries"),"BuildActionEntry",buildForTesting="YES",buildForRunning="YES",buildForProfiling="YES",buildForArchiving="YES",buildForAnalyzing="YES")
 ref={"BuildableIdentifier":"primary","BlueprintIdentifier":ident("target:"+name),"BuildableName":name+".app","BlueprintName":name,"ReferencedContainer":"container:"+X.name}
 ET.SubElement(entry,"BuildableReference",ref)
 launch=ET.SubElement(scheme,"LaunchAction",buildConfiguration="Debug",selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB",launchStyle="0",useCustomWorkingDirectory="NO",ignoresPersistentStateOnLaunch="NO",debugDocumentVersioning="YES")
 ET.SubElement(ET.SubElement(launch,"BuildableProductRunnable",runnableDebuggingMode="0"),"BuildableReference",ref)
 ET.SubElement(scheme,"AnalyzeAction",buildConfiguration="Debug")
 ET.SubElement(scheme,"ArchiveAction",buildConfiguration="Release",revealArchiveInOrganizer="YES")
 d=X/"xcshareddata"/"xcschemes";d.mkdir(parents=True,exist_ok=True);ET.ElementTree(scheme).write(d/(name+".xcscheme"),encoding="utf-8",xml_declaration=True)
print("Created independent unsigned QA Phone, Watch and Mac targets")
