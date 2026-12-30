#if os(iOS)
import SwiftUI
import PhotosUI
import UIKit
import ImageIO

private struct SelectedGalleryImage:Identifiable {
    let id=UUID()
    let image:UIImage
    var rotation=0
    var favorite=false
    func outputCopy()->UIImage? {
        let angle=CGFloat(rotation) * .pi / 180
        let size=rotation%180==0 ? image.size:CGSize(width:image.size.height,height:image.size.width)
        guard size.width>0,size.height>0,size.width<=2048,size.height<=2048 else{return nil}
        let format=UIGraphicsImageRendererFormat();format.scale=1
        return UIGraphicsImageRenderer(size:size,format:format).image {context in
            context.cgContext.translateBy(x:size.width/2,y:size.height/2)
            context.cgContext.rotate(by:angle)
            image.draw(in:CGRect(x:-image.size.width/2,y:-image.size.height/2,width:image.size.width,height:image.size.height))
        }
    }
}
private struct SelectedPhotoShare:UIViewControllerRepresentable {
    let image:UIImage
    func makeUIViewController(context:Context)->UIActivityViewController{UIActivityViewController(activityItems:[image],applicationActivities:nil)}
    func updateUIViewController(_ controller:UIActivityViewController,context:Context){}
}
struct SelectedPhotosView:View {
    @State private var picks:[PhotosPickerItem]=[]
    @State private var images:[SelectedGalleryImage]=[]
    @State private var selected:UUID?
    @State private var onlyFavorites=false
    @State private var loading=false
    @State private var message=""
    @State private var shareImage:UIImage?
    @State private var sharing=false
    @Environment(\.dismiss) private var dismiss
    private var activeIndex:Int?{images.firstIndex{$0.id==selected}}
    private var showing:[SelectedGalleryImage]{onlyFavorites ? images.filter(\.favorite):images}
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:12) {
                    PhotosPicker(selection:$picks,maxSelectionCount:6,matching:.images){
                        Label("Выбрать фотографии",systemImage:"photo.on.rectangle.angled").frame(maxWidth:.infinity,minHeight:44)
                    }.buttonStyle(.borderedProminent)
                    if loading{ProgressView("Загрузка выбранных")}
                    if !message.isEmpty{Text(message).font(.caption)}
                    Toggle("Только избранные",isOn:$onlyFavorites)
                    if let i=activeIndex {
                        Image(uiImage:images[i].image).resizable().scaledToFit().rotationEffect(.degrees(Double(images[i].rotation))).frame(maxHeight:300)
                        HStack{
                            Button {images[i].rotation=(images[i].rotation+90)%360} label:{Label("Повернуть",systemImage:"rotate.right")}
                            Button {images[i].favorite.toggle()} label:{Image(systemName:images[i].favorite ? "heart.fill":"heart")}.accessibilityLabel("Избранное")
                            Button {if let copy=images[i].outputCopy(){shareImage=copy;sharing=true}} label:{Image(systemName:"square.and.arrow.up")}.accessibilityLabel("Экспорт копии")
                        }.buttonStyle(.bordered)
                    }
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:80))],spacing:8) {
                        ForEach(showing) { item in
                            Button {selected=item.id} label:{
                                Image(uiImage:item.image).resizable().scaledToFill().frame(width:76,height:76).clipped().overlay(alignment:.topTrailing){if item.favorite{Image(systemName:"heart.fill").font(.caption2)}}
                            }.buttonStyle(.plain).accessibilityLabel("Выбранная фотография")
                        }
                    }
                    Text("Только выбранные вами изображения в этой панели. Не сканирует медиатеку. Уменьшенные копии и избранное остаются в памяти до закрытия; оригиналы не изменяются.").font(.caption2).foregroundStyle(.secondary)
                }.padding(14)
            }.navigationTitle("Фото")
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("Готово"){dismiss()}}}
            .task(id:picks){await loadPicks()}
            .sheet(isPresented:$sharing){if let image=shareImage{SelectedPhotoShare(image:image)}}
            .onDisappear{picks=[];images=[];selected=nil;shareImage=nil}
        }.preferredColorScheme(.dark)
    }
    @MainActor private func loadPicks() async {
        guard !picks.isEmpty else{return}
        let batch=picks;loading=true;message=""
        var result:[SelectedGalleryImage]=[]
        for item in batch.prefix(6) {
            if Task.isCancelled{return}
            guard let data=try? await item.loadTransferable(type:Data.self),data.count<=25*1024*1024 else{continue}
            guard let source=CGImageSourceCreateWithData(data as CFData,nil),
                  let thumbnail=CGImageSourceCreateThumbnailAtIndex(source,0,[
                    kCGImageSourceCreateThumbnailFromImageAlways:true,
                    kCGImageSourceCreateThumbnailWithTransform:true,
                    kCGImageSourceThumbnailMaxPixelSize:1600
                  ] as CFDictionary) else{continue}
            result.append(SelectedGalleryImage(image:UIImage(cgImage:thumbnail)))
        }
        guard !Task.isCancelled,picks==batch else{return}
        images=result;selected=result.first?.id;loading=false
        if result.count<batch.count{message="Некоторые выбранные файлы недоступны или превышают лимит."}
    }
}
#endif
