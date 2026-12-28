import SwiftUI
import Core

func mediaBytes(_ value:Int64)->String { value==0 ? tr("0 bytes","0 Б"):ByteCountFormatter.string(fromByteCount:value,countStyle:.file) }

extension TransferLimits {
    static var current:Self {
        let d=UserDefaults.standard
        return Self(manual:d.integer(forKey:"pn.manualMiB"),batch:d.integer(forKey:"pn.batchMiB"))
    }
}

func mediaError(_ error:Error)->String {
    switch error as? HostError {
    case .exists: return tr("Already exists. Choose another name.","Файл уже существует. Выберите другое имя.")
    case .space: return tr("Insufficient free space","Недостаточно места")
    case .limit: return tr("File or batch limit exceeded","Превышен лимит файла или передачи")
    case .changed: return tr("File changed. Refresh first.","Файл изменился. Обновите список.")
    case .unavailable: return tr("Folder unavailable or unsafe","Папка недоступна или небезопасна")
    default: return tr("Cannot copy. Check file access and type.","Ошибка копирования. Проверьте доступ и тип файла.")
    }
}

extension Session {
    func cancelTransfer() { transferTask?.cancel() }
    private func runTransfer(_ operation:@escaping @Sendable (GuestFiles,@escaping CopyObserver)throws->MediaResult,exporting:Bool=false) {
        guard !transferring,phase == .running,completed==nil,!closing else { return }
        let root=engine.runRoot, token=UUID()
        transferID=token
        transferring=true
        mediaFailures=[:]
        copyProgress=nil
        mediaMessage=tr("Checking files…","Проверка файлов…")
        let observer:CopyObserver={ [weak self] value in
            Task { @MainActor in
                guard let self,self.transferring,self.transferID==token else { return }
                self.copyProgress=value
            }
        }
        let job=Task.detached(priority:.utility) { [id] in
            try operation(GuestFiles(id,root:root),observer)
        }
        transferTask=Task {
            defer {
                copyProgress=nil
                transferring=false
                mediaRevision=UUID()
                transferTask=nil
            }
            do {
                let r=try await withTaskCancellationHandler { try await job.value } onCancel:{ job.cancel() }
                mediaFailures=r.failures
                if exporting {
                    mediaMessage=tr("Exported to Mac","Экспортировано на Mac")+" · "+mediaBytes(r.bytes)
                } else {
                    mediaMessage=tr("Copied","Скопировано")+" \(r.copied) (\(mediaBytes(r.bytes))) · "+tr("Name taken","Имя занято")+" \(r.existing) · "+tr("Skipped","Пропущено")+" \(r.skipped)"
                    if let first=r.failures.values.first { mediaMessage+=" · "+mediaError(first) }
                }
            } catch is CancellationError {
                mediaMessage=tr("Cancelled. Completed copies remain.","Отменено. Готовые копии сохранены.")
            } catch { mediaMessage=mediaError(error) }
        }
    }
    func sendMedia(_ items:[MediaFile]) {
        let limits=TransferLimits.current
        runTransfer { guest,progress in
            try guest.importMedia(items,limits:limits,progress:progress)
        }
    }
}

struct TransferBanner:View {
    let session:Session
    var body:some View {
        if session.transferring {
            HStack {
                if let p=session.copyProgress {
                    VStack(alignment:.leading,spacing:4) {
                        Text(URL(fileURLWithPath:p.file).lastPathComponent+" · "+mediaBytes(p.completed)+" / "+mediaBytes(p.total))
                            .font(.caption).lineLimit(1).truncationMode(.middle)
                        ProgressView(value:Double(p.completed),total:Double(max(1,p.total)))
                    }
                } else { ProgressView().controlSize(.small); Text(session.mediaMessage).font(.caption) }
                Button(cancel) { session.cancelTransfer() }
            }
        } else if !session.mediaMessage.isEmpty {
            Text(session.mediaMessage).font(.caption).lineLimit(2).help(session.mediaMessage)
        }
    }
}
