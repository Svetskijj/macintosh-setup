import Foundation
import Darwin

struct HubHealthImportPlan: Equatable {
    let additions:[CheckIn]
    let duplicates:Int
    let conflicts:Int
}
enum HubHealthImport {
    // Exact previous standalone explicit export uses ISO8601 dates in schema2.
    private struct Legacy:Decodable {
        let version:Int
        let checkIns:[CheckIn]
    }
    #if !os(watchOS)
    // Caller has explicit Files selection and a temporary security scope.
    // Open without following links and recheck descriptor type and bounds.
    static func readChosenFile(_ url:URL,expectedSize:Int)throws->Data{
        guard url.isFileURL,expectedSize>0,expectedSize<=JournalSchema.maxBytes else{throw CocoaError(.fileReadCorruptFile)}
        let fd=url.path.withCString{open($0,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)}
        guard fd>=0 else{throw CocoaError(.fileReadNoPermission)}
        let fh=FileHandle(fileDescriptor:fd,closeOnDealloc:true);defer{try? fh.close()}
        var st=stat()
        guard fstat(fd,&st)==0,(st.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG),st.st_size==Int64(expectedSize) else{throw CocoaError(.fileReadCorruptFile)}
        let data=try fh.read(upToCount:JournalSchema.maxBytes+1) ?? Data()
        guard data.count==expectedSize else{throw CocoaError(.fileReadCorruptFile)}
        return data
    }
    #endif
    static func decode(_ data:Data)throws->[CheckIn]{
        guard !data.isEmpty,data.count<=JournalSchema.maxBytes,
              let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let version=root["version"] as? Int else{throw CocoaError(.fileReadCorruptFile)}
        if version==3{return try JournalSchema.decode(data).checkIns}
        guard version==2,Set(root.keys)==["version","checkIns"],
              let entries=root["checkIns"] as? [[String:Any]],
              entries.allSatisfy({Set($0.keys).isSubset(of:JournalSchema.knownEntry)}) else{throw CocoaError(.fileReadCorruptFile)}
        let decoder=JSONDecoder();decoder.dateDecodingStrategy = .iso8601
        let legacy=try decoder.decode(Legacy.self,from:data)
        let journal=Journal(checkIns:legacy.checkIns)
        try JournalSchema.validate(journal)
        return journal.checkIns
    }
    static func plan(_ incoming:[CheckIn],in existing:Journal)throws->HubHealthImportPlan{
        try JournalSchema.validate(existing)
        try JournalSchema.validate(Journal(checkIns:incoming))
        let lookup=Dictionary(uniqueKeysWithValues:existing.checkIns.map{($0.id,$0)})
        var additions:[CheckIn]=[];var duplicates=0;var conflicts=0
        for item in incoming{
            if let old=lookup[item.id]{
                if old==item{duplicates+=1}else{conflicts+=1}
            }else{additions.append(item)}
        }
        let plan=HubHealthImportPlan(additions:additions,duplicates:duplicates,conflicts:conflicts)
        _ = try merged(plan,in:existing)
        return plan
    }
    static func merged(_ plan:HubHealthImportPlan,in existing:Journal)throws->Journal{
        var next=existing
        next.checkIns.append(contentsOf:plan.additions)
        next.importedIDs.formUnion(plan.additions.map(\.id))
        _=try JournalSchema.encode(next)
        return next
    }
}
