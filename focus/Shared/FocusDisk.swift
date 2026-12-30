import Foundation

/// Only the independent candidate's own application-support directory. Bounded
/// atomic reads/writes; no shared app groups, network, OS reminders or cloud.
struct FocusDisk {
    let directory:URL
    private var bookURL:URL{directory.appendingPathComponent("book-v1.json")}
    private var draftURL:URL{directory.appendingPathComponent("draft-v1.json")}
    init(directory:URL){self.directory=directory}
    static func standard()throws->Self{
        let root=try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        return .init(directory:root.appendingPathComponent("MacintoshFocusQA-v1",isDirectory:true))
    }
    private func prepare()throws{
        let fm=FileManager.default
        if fm.fileExists(atPath:directory.path){
            let info=try directory.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard info.isDirectory==true,info.isSymbolicLink != true else{throw FocusProblem.storage}
        }else{try fm.createDirectory(at:directory,withIntermediateDirectories:true)}
    }
    private func read(_ url:URL,max:Int)throws->Data?{
        try prepare()
        guard FileManager.default.fileExists(atPath:url.path) else{return nil}
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,let size=info.fileSize,size>0,size<=max else{throw FocusProblem.storage}
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        let bytes=try handle.read(upToCount:max+1) ?? Data()
        guard bytes.count<=max,!bytes.isEmpty else{throw FocusProblem.storage};return bytes
    }
    private func write(_ data:Data,to url:URL)throws{
        try prepare()
        if FileManager.default.fileExists(atPath:url.path){
            let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
            guard info.isRegularFile==true,info.isSymbolicLink != true else{throw FocusProblem.storage}
        }
        // Atomic replacement retains the last valid file if writing fails.
        #if os(iOS) || os(watchOS)
        try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to:url,options:.atomic)
        #endif
    }
    func loadBook()throws->FocusBook{
        if let bytes=try read(bookURL,max:FocusBook.maxBytes){return try FocusBook.decode(bytes)}
        return FocusBook()
    }
    // Explicit recovery copy only, bounded bytes from this app's own file.
    // The raw file is not decoded, repaired or overwritten.
    func recoveryBookCopy()throws->Data{
        guard let bytes=try read(bookURL,max:FocusBook.maxBytes) else{throw FocusProblem.notFound};return bytes
    }
    func loadDraft()throws->FocusDraft?{
        if let bytes=try read(draftURL,max:FocusBook.maxDraftBytes){return try FocusDraft.decode(bytes)}
        return nil
    }
    func writeBook(_ book:FocusBook)throws{try write(book.data(),to:bookURL)}
    func writeDraft(_ draft:FocusDraft)throws{
        let bytes=try draft.data();guard bytes.count<=FocusBook.maxDraftBytes else{throw FocusProblem.limit};try write(bytes,to:draftURL)
    }
    func removeDraft()throws{
        try prepare()
        guard FileManager.default.fileExists(atPath:draftURL.path) else{return}
        let info=try draftURL.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true else{throw FocusProblem.storage}
        try FileManager.default.removeItem(at:draftURL)
    }
    static func readChosenFile(_ url:URL)throws->Data{
        let scoped=url.startAccessingSecurityScopedResource();defer{if scoped{url.stopAccessingSecurityScopedResource()}}
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,let size=info.fileSize,size>0,size<=FocusBook.maxBytes else{throw FocusProblem.limit}
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        let data=try handle.read(upToCount:FocusBook.maxBytes+1) ?? Data()
        guard !data.isEmpty,data.count<=FocusBook.maxBytes else{throw FocusProblem.limit};return data
    }
}
