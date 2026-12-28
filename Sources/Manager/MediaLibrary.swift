import SwiftUI
import Core
import ImageIO

var mediaTitle:String { tr("Storage","Хранилище") }

struct MediaPreview:View {
    let file:MediaFile
    @LocalState private var player=LocalPlayer()
    @LocalState private var image:CGImage?
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack {
            HStack {
                Text(file.url.lastPathComponent).lineLimit(1)
                Spacer()
                Button(tr("Done","Готово")){ dismiss() }
            }
            if let image {
                Image(decorative:image,scale:1).resizable().scaledToFit()
            } else if player.failed {
                ContentUnavailableView(tr("Preview unavailable","Просмотр недоступен"),systemImage:"exclamationmark.triangle")
            } else { PlaybackView(player:player.player) }
        }.padding().frame(width:600,height:420).onDisappear { player.close() }
        .task {
            let url=file.url
            if MediaFile.destination(url)=="Pictures" {
                image=await Task.detached {
                    guard let source=CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil as CGImage? }
                    return CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1200] as CFDictionary)
                }.value
                player.failed=image==nil
            } else { player.open(url) }
        }
    }
}
