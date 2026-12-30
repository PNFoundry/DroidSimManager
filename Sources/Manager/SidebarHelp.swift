import SwiftUI

struct SidebarDestination:View {
    let page:String, title:String, symbol:String
    init(_ page:String,_ title:String,_ symbol:String) {
        self.page=page; self.title=title; self.symbol=symbol
    }
    @LocalState private var hovered=false
    @LocalState private var showing=false
    @LocalState private var pinned=false
    private var detail:String {
        switch page {
        case "catalog": tr("Choose an APK folder, launch applications, and configure launch options and device profiles.",
                           "Выбирайте папку с APK, запускайте приложения, настраивайте параметры запуска и профиль устройства.")
        case "media": tr("Browse Android app files, add or delete files, and open their folders in Finder.",
                         "Просматривайте файлы Android-приложений, добавляйте и удаляйте их, открывайте папки в Finder.")
        case "inspector": tr("Examine files, permissions, certificates and technical details without launching the APK.",
                             "Изучайте содержимое APK, разрешения, сертификаты и техническую информацию без запуска приложения.")
        case "history": tr("Review past launches, errors, exit reasons and diagnostic reports.",
                           "Просматривайте предыдущие запуски, ошибки, причины завершения и диагностические отчёты.")
        case "tools": tr("Install and check Android tools, review disk usage and manage cleanup.",
                         "Устанавливайте и проверяйте инструменты для запуска Android-приложений, управляйте местом на диске.")
        case "matrix": tr("Rate app functionality, compare launch results and keep a journal.",
                          "Оценивайте работоспособность приложений, сравнивайте результаты запусков и ведите журнал наблюдений.")
        case "mcp": tr("Connect AI agents for automated Android app testing and manage their access.",
                       "Подключайте ИИ-агентов для автоматизированного тестирования Android-приложений. Управляйте их доступом.")
        default: tr("Report issues, suggest improvements and contact the developer.",
                    "Сообщайте о проблемах, предлагайте улучшения и связывайтесь с разработчиком.")
        }
    }
    var body:some View {
        HStack(spacing:4) {
            Label(title,systemImage:symbol).lineLimit(1)
            Spacer(minLength:0)
            Button {
                pinned=true; showing=true
            } label:{
                Image(systemName:"questionmark.circle").opacity(hovered || showing ? 1:0.62)
            }.buttonStyle(.plain)
            .accessibilityLabel(tr("Help for ","Подсказка · ")+title).accessibilityHint(detail)
            .onHover { inside in
                hovered=inside
                if !inside && !pinned { showing=false }
            }
            .task(id:hovered) {
                guard hovered else { return }
                do { try await Task.sleep(for:.milliseconds(450)) } catch { return }
                if hovered { showing=true }
            }
            .popover(isPresented:$showing,arrowEdge:.trailing) {
                VStack(alignment:.leading,spacing:6) {
                    Text(title).font(.headline)
                    Text(detail).fixedSize(horizontal:false,vertical:true)
                }.lineLimit(nil).frame(width:268,alignment:.leading).padding(16)
                    .fixedSize(horizontal:false,vertical:true)
            }
            .onChange(of:showing) { _,open in if !open { pinned=false } }
        }
    }
}
