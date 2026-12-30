import SwiftUI
import Foundation

enum FocusNotice:Equatable{
    case storage,bookCorrupt,draftCorrupt,finishDraft,limit,conflict,invalid,activeTimer,saved,merged,draftNotSaved
    func text(_ l:FocusLanguage)->String{switch self{
        case .storage:l.text("Could not save. Previous data is preserved.","Не удалось сохранить. Предыдущие данные сохранены.")
        case .bookCorrupt:l.text("Local file could not be opened. It was not overwritten.","Локальный файл не открылся. Он не перезаписан.")
        case .draftCorrupt:l.text("Saved draft could not be opened. It was not overwritten.","Черновик не открылся. Он не перезаписан.")
        case .finishDraft:l.text("Continue or discard the current draft first.","Сначала продолжи или удали текущий черновик.")
        case .limit:l.text("Storage or text limit reached. Nothing was replaced.","Достигнут лимит. Ничего не заменено.")
        case .conflict:l.text("Records conflict. Existing data was not replaced.","Записи конфликтуют. Существующие данные не заменены.")
        case .invalid:l.text("The data is not valid for Focus.","Данные не подходят для Focus.")
        case .activeTimer:l.text("Pause and reset the active timer before changing its type.","Сначала явно сбрось действующий таймер.")
        case .saved:l.text("Saved locally.","Сохранено локально.")
        case .merged:l.text("Imported without replacing existing records.","Импортировано без замены записей.")
        case .draftNotSaved:l.text("Draft change could not be saved to disk. Keep this screen open and try again.","Изменения черновика не записаны. Оставь экран открытым и повтори сохранение.")
    }}
}
@MainActor final class FocusStore:ObservableObject{
    @Published private(set) var book=FocusBook()
    @Published private(set) var draft:FocusDraft?
    @Published private(set) var bookBlocked=false
    @Published private(set) var draftBlocked=false
    @Published private(set) var draftDirty=false
    @Published var notice:FocusNotice?
    let disk:FocusDisk?
    init(disk:FocusDisk?=nil,now:Date=Date(),useStandard:Bool=true){
        self.disk=disk ?? (useStandard ? try? FocusDisk.standard():nil)
        guard let disk=self.disk else{bookBlocked=true;draftBlocked=true;notice = .storage;return}
        do{book=try disk.loadBook()}catch{bookBlocked=true;notice = .bookCorrupt}
        do{draft=try disk.loadDraft()}catch{draftBlocked=true;notice = .draftCorrupt}
        if !bookBlocked{reconcile(at:now)}
    }
    @discardableResult private func commit(_ transform:(inout FocusBook)throws->Void)->Bool{
        guard !bookBlocked,let disk else{notice = .bookCorrupt;return false}
        do{
            var copy=book;try transform(&copy)
            if copy != book{try disk.writeBook(copy);book=copy}
            return true
        }catch{notice=translate(error);return false}
    }
    private func translate(_ error:Error)->FocusNotice{
        if let e=error as? FocusProblem{switch e{
            case .limit:return .limit
            case .conflict:return .conflict
            case .activeTimer:return .activeTimer
            case .storage:return .storage
            default:return .invalid
        }}
        return .storage
    }
    func startDraft(_ kind:FocusDraftKind,id:UUID?=nil,projectID:UUID?=nil)->Bool{
        guard !bookBlocked,!draftBlocked,let disk else{return false}
        if let draft{
            if draft.kind==kind && id==draft.id{return true}
            notice = .finishDraft;return false
        }
        let item:FocusDraft
        if let id{guard let current=book.draft(for:kind,id:id) else{notice = .invalid;return false};item=current}
        else{item=FocusDraft(kind:kind,projectID:projectID)}
        do{try disk.writeDraft(item);draft=item;draftDirty=false;notice=nil;return true}
        catch{notice = .storage;return false}
    }
    func updateDraft(_ change:(inout FocusDraft)->Void){
        guard !draftBlocked,let disk,var item=draft else{return}
        change(&item);guard item.valid else{notice = .limit;return}
        draft=item
        do{try disk.writeDraft(item);draftDirty=false}
        catch{draftDirty=true;notice = .draftNotSaved}
    }
    func saveDraft(at now:Date=Date())->Bool{
        guard let draft,!draftBlocked,let disk else{return false}
        guard commit({try $0.save(draft,now:now)}) else{return false}
        do{try disk.removeDraft();self.draft=nil;draftDirty=false;notice = .saved;return true}
        catch{
            // Same stable draft ID is idempotent on retry, no duplicate record.
            notice = .draftNotSaved;return false
        }
    }
    func discardDraft()->Bool{
        guard !draftBlocked,let disk else{return false}
        do{try disk.removeDraft();draft=nil;draftDirty=false;notice=nil;return true}
        catch{notice = .storage;return false}
    }
    func selectNext(_ id:UUID){if commit({try $0.chooseNext(id,now:Date())}){notice=nil}}
    func taskState(_ id:UUID,_ state:FocusTaskState){if commit({try $0.setTask(id,state:state,now:Date())}){notice=nil}}
    func archive(_ kind:FocusDraftKind,id:UUID,archived:Bool){if commit({try $0.setArchive(kind,id:id,archived:archived,now:Date())}){notice=nil}}
    func chooseTimer(_ kind:Session.Kind){if commit({try $0.chooseTimer(kind)}){notice=nil}}
    func toggleTimer(at now:Date){if commit({$0.toggleTimer(at:now)}){notice=nil}}
    func resetTimer(){if commit({$0.resetTimer()}){notice=nil}}
    func reconcile(at now:Date){_ = commit{$0.reconcile(at:now)}}
    func importArchive(_ archive:FocusArchive){if commit({try $0.merge(archive)}){notice = .merged}}
    func recoveryCopy()->Data?{
        guard bookBlocked,let disk else{return nil}
        do{return try disk.recoveryBookCopy()}catch{notice = .storage;return nil}
    }
    func completedToday(at now:Date,calendar:Calendar = .current)->Int{
        book.completions.filter{$0.kind == .focus && calendar.isDate($0.completedAt,inSameDayAs:now)}.count
    }
}
