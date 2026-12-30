import AppKit
import PDFKit

// Coordinates use a top-left origin. Each spread shares its artwork across languages.
let version = CommandLine.arguments[1]
let url = URL(fileURLWithPath: CommandLine.arguments[2])
var bounds = CGRect(x:0,y:0,width:1120,height:700)
let pdf = CGContext(url as CFURL, mediaBox:&bounds,nil)!
func color(_ hex:Int) -> NSColor {
    NSColor(srgbRed:CGFloat(hex>>16)/255, green:CGFloat((hex>>8)&255)/255, blue:CGFloat(hex&255)/255,alpha:1)
}
let ink = 0x182043, blue = 0x4443BA, muted = 0x515E7D, pale = 0xEDF0FF
func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ c:Int,_ radius:CGFloat=0) {
    color(c).setFill()
    NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:radius,yRadius:radius).fill()
}
func text(_ s:String,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ height:CGFloat,_ size:CGFloat=19,_ c:Int=ink,_ bold:Bool=false,_ mono:Bool=false) {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = mono ? 3 : 2
    let font = mono ? NSFont.monospacedSystemFont(ofSize:size,weight:.regular) : NSFont.systemFont(ofSize:size,weight:bold ? .bold : .regular)
    let t = NSAttributedString(string:s, attributes:[.font:font,.foregroundColor:color(c),.paragraphStyle:style])
    let opts:NSString.DrawingOptions = [.usesLineFragmentOrigin,.usesFontLeading]
    let used = t.boundingRect(with:NSSize(width:width,height:2000),options:opts).height
    precondition(used <= height+1,"Text overflow \(used)/\(height) \(s)")
    t.draw(with:NSRect(x:x,y:y,width:width,height:height),options:opts)
}
func picture(_ file:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) {
    let image = NSImage(contentsOfFile:file)!
    let scale = min(w/image.size.width,h/image.size.height)
    let a=image.size.width*scale, b=image.size.height*scale
    image.draw(in:NSRect(x:x+(w-a)/2,y:y+(h-b)/2,width:a,height:b),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
}
func pair(_ y:CGFloat,_ h:CGFloat,_ ru:String,_ en:String,_ size:CGFloat=19,_ c:Int=ink,_ bold:Bool=false) {
    text(ru,48,y,490,h,size,c,bold)
    text(en,582,y,490,h,size,c,bold)
}
func row(_ n:Int,_ y:CGFloat,_ title:String,_ name:String,_ ru:String,_ en:String) {
    box(38,y,1044,124,0xF5F6FC,14)
    for (x,a,b) in [(CGFloat(56),title,ru),(CGFloat(590),name,en)] {
        text("0\(n)",x,y+16,42,30,18,blue,true)
        text(a,x+42,y+13,427,32,21,ink,true)
        text(b,x+42,y+48,428,73,17,muted)
    }
}
func link(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ name:String,_ target:String) {
    box(x,y,w,46,pale,10)
    text(name+"  ↗",x+16,y+11,w-25,26,17,blue,true)
    pdf.setURL(URL(string:target)! as CFURL,for:CGRect(x:x,y:700-y-46,width:w,height:46))
}
let icon=".build/PN.iconset/icon_256x256.png"
let github="https://github.com/PNFoundry/DroidSimManager"
func page(_ n:Int,_ ru:String,_ en:String,_ draw:()->Void) {
    pdf.beginPDFPage(nil)
    NSGraphicsContext.saveGraphicsState()
    pdf.translateBy(x:0,y:700)
    pdf.scaleBy(x:1,y:-1)
    NSGraphicsContext.current=NSGraphicsContext(cgContext:pdf,flipped:true)
    box(0,0,1120,700,0xFFFFFF)
    picture(icon,42,16,50,50)
    text("PN: DroidSim Manager",100,27,250,32,21,ink,true)
    text("[BETA]",344,30,90,26,17,0xC2293C,true)
    text("RU    /    EN",964,30,115,23,15,muted,true)
    box(48,78,1024,1,0xDDE0F1)
    pair(99,51,ru,en,33,ink,true)
    draw()
    box(48,646,1024,1,0xDDE0F1)
    text("PNFoundry    /    \(version)",48,663,350,28,15,muted,true)
    for i in 1...6 {box(CGFloat(460+i*28),671,21,4,i==n ? blue:0xDEE1F4,2)}
    text("0\(n)    /    06",989,663,94,28,15,blue,true)
    NSGraphicsContext.restoreGraphicsState()
    pdf.endPDFPage()
}
page(1,"Установка","Installation") {
    box(40,162,1040,145,ink,18)
    picture(icon,68,176,112,112)
    text("Apple Silicon   /   macOS 14+",206,188,810,50,32,0xFFFFFF,true)
    text("Mac с чипом Apple  ·  Intel не поддерживается     /     Intel Macs are unsupported",206,244,850,40,18,0xBDD2FF)
    row(1,326,"Проверьте образ","Check the image","Сверьте SHA-256 с контрольной суммой из доверенного источника. У беты локальная подпись без нотарификации Apple.","Compare the DMG SHA-256 with a trusted checksum. This beta is ad hoc signed and has no Apple notarization.")
    row(2,461,"Перетащите в «Программы»","Drag to Applications","Перетащите приложение на папку Applications в образе. Откройте установленную копию. При предупреждении см. стр. 2.","Drag the app onto the Applications folder in the disk image. Open the installed copy. If macOS displays a warning, see page 2.")
    pair(600,35,"После чтения извлеките образ в Finder.","Eject the disk image in Finder after reading.",17,muted)
}
page(2,"Первый запуск","First launch") {
    pair(154,75,"Если Apple не удаётся проверить приложение, нажмите «Готово». На MacBook Neo кнопка в настройках появилась только после этого.","If Apple cannot verify the app, click Done. On our MacBook Neo the option in Settings appeared only after we dismissed this alert.",18)
    picture("docs/images/install/first.jpg",68,232,445,285)
    picture("docs/images/install/confirm.jpg",605,232,445,285)
    // PDF callouts correspond to Done, Settings and the confirmation dialog.
    color(0x5CFFDB).setStroke()
    for rect in [NSRect(x:351,y:383,width:133,height:19),
                 NSRect(x:813,y:409,width:68,height:18),
                 NSRect(x:890,y:390,width:129,height:18)] {
        let path = NSBezierPath(roundedRect:rect,xRadius:5,yRadius:5)
        path.lineWidth=2
        path.stroke()
    }
    pair(534,103,"Откройте «Системные настройки» → «Конфиденциальность и безопасность». Для проверенной копии нажмите «Всё равно открыть» в настройках и ещё раз в окне. При запросе введите пароль macOS.","Open System Settings → Privacy & Security. Only for a verified copy you trust, click Open Anyway in Settings and again in the dialog. Enter your Mac password if prompted.",16)
}
page(3,"Если есть только «ОК»","If you only see OK") {
    picture("docs/images/install/finder.png",427,148,266,176)
    text("Нажмите «ОК» и проверьте раздел безопасности. Появление кнопки для этой ошибки не подтверждено.",48,166,348,150,18)
    text("Click OK and check Privacy & Security. We have not confirmed whether Open Anyway appears for this message.",727,166,345,150,18)
    pair(332,56,"Для диагностики скопируйте блок в Терминал. Команды не меняют настройки.","Optional checks for Terminal. Copy the entire block. These commands leave settings unchanged.",17,blue,true)
    box(42,390,1036,179,ink,14)
    text(#"""
    APP="/Applications/PN DroidSim Manager.app"
    sw_vers
    uname -m
    ls -l "$APP/Contents/MacOS/Manager"
    codesign --verify --deep --strict --verbose=2 "$APP"
    xattr -p com.apple.quarantine "$APP"
    spctl --assess --type execute --verbose=4 "$APP"
    """#,66,402,980,162,15,0xFFFFFF,false,true)
    pair(582,60,"Отказ spctl возможен для этой беты. При сообщении о повреждении или вредоносном ПО остановитесь.","spctl may reject this beta. Stop if macOS reports damage or malware.",16,muted)
}
page(4,"Компоненты Android","Android tools") {
    row(1,160,"Найти компоненты","Find components","Откройте «Компоненты». Запустите поиск Android CLI, apksim, ADB и aapt2. Проверьте найденные пути.","Open Dependencies and scan for Android CLI, apksim, ADB and aapt2. Review their locations.")
    row(2,300,"Выберите среду","Choose an environment","Оставьте системную среду или создайте отдельную. Загрузчик CLI остаётся общим. Homebrew устанавливается отдельно.","Keep the system environment or create a separate one. Both use the shared CLI launcher. Install Homebrew separately if required.")
    row(3,440,"Установите недостающее","Install missing components","Проверьте команды и условия SDK перед подтверждением. Дождитесь готовности apksim. Инструменты Google загружаются отдельно.","Review the commands and SDK terms before confirming. Wait for apksim to be ready. Google tools download separately.")
    link(48,582,240,"Homebrew","https://brew.sh/")
    link(582,582,260,"Android CLI","https://developer.android.com/cli")
}
page(5,"Первый APK","Your first APK") {
    pair(162,100,"Перетащите APK в «Приложения» и нажмите «Запустить приложение». Для нескольких APK выберите папку. Inspector показывает сведения без запуска.","Drop an APK into Applications in Manager and select Launch app. For multiple APKs, choose a folder. Inspector shows technical details without launching.")
    row(1,272,"Shattered Pixel Dungeon","Shattered Pixel Dungeon","На F-Droid выберите «Скачать APK». Сделайте несколько ходов и проверьте звук. На Neo игра работала плавно.","Choose Download APK on F-Droid. Play a few turns and check the sound. Gameplay was smooth on our Neo.")
    link(48,406,1024,"F-Droid   /   Android APK","https://f-droid.org/packages/com.shatteredpixel.shatteredpixeldungeon/")
    row(2,460,"Telegram для Android","Telegram for Android","Проверьте экран входа без личного аккаунта. В тестах не воспроизводились медиа, открытие профиля могло вызвать сбой.","Check the sign-in screen without a personal account. Media playback failed in our tests and opening a profile could crash the app.")
    link(48,590,1024,"Telegram   /   Android APK","https://telegram.org/android")
}
page(6,"Безопасность и помощь","Safety and support") {
    row(1,152,"Только доверенные APK","Use trusted APKs only","Код выполняется на Mac без изоляции полноценной ВМ. Не используйте личные данные, пароли и банковские приложения.","Code runs on the Mac without full VM isolation. Keep private data, passwords and banking apps out of tests.")
    row(2,284,"Что проверить при сбое","Troubleshooting","Поддержка зависит от APK и движка. Если Phone закрывается при разворачивании, попробуйте фиксированное окно или Foldable.","Compatibility varies by app and engine. If Phone exits when maximized, try a fixed window or Foldable.")
    pair(418,100,"Для ошибки менеджера укажите чип, версию macOS, шаги и текст ошибки. Скройте личные данные в логах и на снимках. Об уязвимостях пишите по почте.","For Manager bugs include your chip, macOS version, steps and exact error. Redact logs and screenshots. Report security issues by email.",18)
    link(48,520,206,"Releases",github+"/releases")
    link(266,520,210,"GitHub Issues",github+"/issues/new/choose")
    link(488,520,205,"Telegram","https://t.me/pnfoundry/2")
    link(705,520,367,"support@pnfoundry.com","mailto:support@pnfoundry.com")
    text("PN FOUNDRY",48,587,174,28,18,ink,true)
    text("Built by curiosity.   Powered by imagination.",270,587,550,28,18,muted)
    text("Made by PN.",948,587,130,28,18,muted)
}
pdf.closePDF()
let doc = PDFDocument(url:url)!
precondition(doc.pageCount==6 && doc.string!.contains(version))
precondition(doc.page(at:2)!.string!.contains("com.apple.quarantine"))
precondition((0..<6).flatMap { doc.page(at:$0)!.annotations }.filter{$0.url != nil}.count==8)
