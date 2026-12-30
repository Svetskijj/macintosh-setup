#!/usr/bin/env python3
"""Unsigned standalone QA projects. No registration/signing or physical destinations."""
from pathlib import Path
import json,plistlib,hashlib,xml.etree.ElementTree as ET
P=Path(__file__).resolve().parent
X=P/"Macintosh Capture.xcodeproj";X.mkdir(exist_ok=True)
objs={}
def ident(s):return hashlib.sha256(s.encode()).hexdigest()[:24].upper()
def obj(keyname,isa,**values):
 k=ident(keyname);assert k not in objs;objs[k]={"isa":isa,**values};return k
def value(v):
 if isinstance(v,dict):return "{\n"+"\n".join(f"{json.dumps(k)} = {value(w)};" for k,w in v.items())+"\n}"
 if isinstance(v,list):return "("+", ".join(value(w) for w in v)+",)" if v else "()"
 if isinstance(v,int):return str(v)
 return json.dumps(v,ensure_ascii=True)
def config(name,settings):
 a=[obj(name+c,"XCBuildConfiguration",buildSettings={**settings,"SWIFT_OPTIMIZATION_LEVEL":"-Onone" if c=="Debug" else "-O"},name=c) for c in ["Debug","Release"]]
 return obj(name+"configs","XCConfigurationList",buildConfigurations=a,defaultConfigurationIsVisible=0,defaultConfigurationName="Release")
defs=[]
for platform in ["Phone","Mac"]:
 name="Macintosh Capture "+platform
 info={"CFBundleDevelopmentRegion":"$(DEVELOPMENT_LANGUAGE)","CFBundleDisplayName":"Macintosh Capture","CFBundleExecutable":"$(EXECUTABLE_NAME)","CFBundleIdentifier":"$(PRODUCT_BUNDLE_IDENTIFIER)","CFBundleInfoDictionaryVersion":"6.0","CFBundleName":"$(PRODUCT_NAME)","CFBundlePackageType":"APPL","CFBundleShortVersionString":"0.1","CFBundleVersion":"1","NSCameraUsageDescription":"Use the camera only after you choose a capture action; save only selected copies to this app.","NSMicrophoneUsageDescription":"Record sound only if you explicitly enable microphone for a video."}
 if platform=="Phone":info["UILaunchScreen"]={}
 else:info.update(CFBundleIconFile="AppIcon",LSMinimumSystemVersion="13.0",NSHighResolutionCapable=True)
 (P/platform/"Info.plist").write_bytes(plistlib.dumps(info))
 sources=[f.relative_to(P).as_posix() for f in sorted((P/"Sources"/"Shared").glob("*.swift"))]+[f.relative_to(P).as_posix() for f in sorted((P/"Sources"/platform).glob("*.swift"))]
 resources=[("Phone/Assets.xcassets","folder.assetcatalog")] if platform=="Phone" else [("Mac/AppIcon.icns","image.icns")]
 defs.append((name,platform,sources,resources))
files={}
def ref(path,kind):
 if path not in files:files[path]=obj("file:"+path,"PBXFileReference",lastKnownFileType=kind,path=path,sourceTree="<group>")
 return files[path]
for name,platform,sources,resources in defs:
 for src in sources:ref(src,"sourcecode.swift")
 ref(platform+"/Info.plist","text.plist.xml")
 for path,kind in resources:ref(path,kind)
products={name:obj("product:"+name,"PBXFileReference",explicitFileType="wrapper.application",includeInIndex=0,path=name+".app",sourceTree="BUILT_PRODUCTS_DIR") for name,*_ in defs}
prodgroup=obj("products","PBXGroup",children=list(products.values()),name="Products",sourceTree="<group>")
rootgroup=obj("rootgroup","PBXGroup",children=list(files.values())+[prodgroup],sourceTree="<group>")
targets=[]
for name,platform,sources,resources in defs:
 ios=platform=="Phone"
 settings={"PRODUCT_NAME":"$(TARGET_NAME)","PRODUCT_BUNDLE_IDENTIFIER":"local.graphite.qa.capture."+platform.lower(),"INFOPLIST_FILE":platform+"/Info.plist","CODE_SIGNING_ALLOWED":"NO","CODE_SIGNING_REQUIRED":"NO","CODE_SIGN_IDENTITY":"","GENERATE_INFOPLIST_FILE":"NO","SWIFT_VERSION":"5.0","SDKROOT":"iphoneos" if ios else "macosx","SUPPORTED_PLATFORMS":"iphonesimulator" if ios else "macosx"}
 if ios:settings.update(IPHONEOS_DEPLOYMENT_TARGET="17.0",TARGETED_DEVICE_FAMILY="1",SUPPORTS_MACCATALYST="NO",ASSETCATALOG_COMPILER_APPICON_NAME="AppIcon")
 else:settings.update(MACOSX_DEPLOYMENT_TARGET="13.0")
 buildrefs=[obj("build:"+name+":"+src,"PBXBuildFile",fileRef=files[src]) for src in sources]
 rrefs=[obj("resource:"+name+":"+path,"PBXBuildFile",fileRef=files[path]) for path,kind in resources]
 phases=[obj("sources:"+name,"PBXSourcesBuildPhase",buildActionMask=2147483647,files=buildrefs,runOnlyForDeploymentPostprocessing=0),obj("frameworks:"+name,"PBXFrameworksBuildPhase",buildActionMask=2147483647,files=[],runOnlyForDeploymentPostprocessing=0),obj("resources:"+name,"PBXResourcesBuildPhase",buildActionMask=2147483647,files=rrefs,runOnlyForDeploymentPostprocessing=0)]
 targets.append(obj("target:"+name,"PBXNativeTarget",buildConfigurationList=config(name,settings),buildPhases=phases,buildRules=[],dependencies=[],name=name,productName=name,productReference=products[name],productType="com.apple.product-type.application"))
project=obj("project","PBXProject",attributes={"LastSwiftUpdateCheck":"1600","LastUpgradeCheck":"1600","BuildIndependentTargetsInParallel":"YES"},buildConfigurationList=config("project",{"CLANG_ENABLE_MODULES":"YES","SWIFT_VERSION":"5.0"}),compatibilityVersion="Xcode 14.0",developmentRegion="en",knownRegions=["en","Base"],mainGroup=rootgroup,productRefGroup=prodgroup,projectDirPath="",projectRoot="",targets=targets)
(X/"project.pbxproj").write_text("// !$*UTF8*$!\n"+value({"archiveVersion":1,"classes":{},"objectVersion":56,"objects":objs,"rootObject":project})+"\n")
for name,*_ in defs:
 scheme=ET.Element("Scheme",LastUpgradeVersion="1600",version="1.7")
 build=ET.SubElement(scheme,"BuildAction",parallelizeBuildables="YES",buildImplicitDependencies="YES")
 entry=ET.SubElement(ET.SubElement(build,"BuildActionEntries"),"BuildActionEntry",buildForTesting="YES",buildForRunning="YES",buildForProfiling="YES",buildForArchiving="NO",buildForAnalyzing="YES")
 refinfo={"BuildableIdentifier":"primary","BlueprintIdentifier":ident("target:"+name),"BuildableName":name+".app","BlueprintName":name,"ReferencedContainer":"container:"+X.name}
 ET.SubElement(entry,"BuildableReference",refinfo)
 d=X/"xcshareddata"/"xcschemes";d.mkdir(parents=True,exist_ok=True)
 ET.ElementTree(scheme).write(d/(name+".xcscheme"),encoding="utf-8",xml_declaration=True)
print("Created isolated Capture QA Phone+Mac native projects")
