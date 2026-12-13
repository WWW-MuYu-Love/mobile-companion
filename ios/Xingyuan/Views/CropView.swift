import PhotosUI
import SwiftUI

/// 头像（圆形）/壁纸（屏幕比例矩形）裁剪：拖动移动、双指缩放，对齐安卓裁剪页。
struct CropView: View {
    var image: UIImage
    var circular: Bool
    var onDone: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            let frameW = circular ? min(geo.size.width, geo.size.height) * 0.76 : geo.size.width * 0.92
            let frameH = circular ? frameW : min(frameW * geo.size.height / geo.size.width, geo.size.height * 0.72)
            ZStack {
                Color(red: 0.04, green: 0.05, blue: 0.05).ignoresSafeArea()
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(scale).offset(offset).clipped()
                // 取景框外压暗
                Rectangle().fill(Color.black.opacity(0.72))
                    .mask {
                        ZStack {
                            Rectangle()
                            Group {
                                if circular { Circle().frame(width: frameW, height: frameH) }
                                else { Rectangle().frame(width: frameW, height: frameH) }
                            }.blendMode(.destinationOut)
                        }.compositingGroup()
                    }
                Group {
                    if circular { Circle().strokeBorder(Color.white, lineWidth: 2) }
                    else { Rectangle().strokeBorder(Color.white, lineWidth: 2) }
                }.frame(width: frameW, height: frameH)
                VStack {
                    HStack {
                        Button("取消") { dismiss() }.foregroundStyle(.white.opacity(0.8))
                        Spacer()
                        Text(circular ? "裁剪头像" : "裁剪壁纸").font(.headline).foregroundStyle(.white)
                        Spacer()
                        Button("完成") { commit(frameW: frameW, frameH: frameH, geo: geo.size) }
                            .foregroundStyle(Theme.accent).fontWeight(.bold)
                    }.padding(18).background(Color.black.opacity(0.55))
                    Spacer()
                    Text(circular ? "拖动移动 · 双指缩放 · 只保留圆圈内的部分"
                                  : "拖动移动 · 双指缩放 · 保留框内画面")
                        .font(.footnote).foregroundStyle(.white.opacity(0.85))
                        .padding(14).background(Color.black.opacity(0.55))
                }
            }
            .gesture(DragGesture()
                .onChanged { v in
                    offset = CGSize(width: lastOffset.width + v.translation.width,
                                    height: lastOffset.height + v.translation.height)
                }
                .onEnded { _ in lastOffset = offset })
            .gesture(MagnificationGesture()
                .onChanged { v in scale = min(max(lastScale * v, 1), 5) }
                .onEnded { _ in lastScale = scale })
        }
    }
    func commit(frameW: CGFloat, frameH: CGFloat, geo: CGSize) {
        // 以当前显示变换渲染取景框区域
        let renderer = ImageRenderer(content:
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: geo.width, height: geo.height)
                .scaleEffect(scale).offset(offset)
                .frame(width: frameW, height: frameH).clipped())
        renderer.scale = circular ? 512 / frameW : 2
        guard let cropped = renderer.uiImage else { dismiss(); return }
        let data = circular ? cropped.pngData() : cropped.jpegData(compressionQuality: 0.92)
        if let data { onDone(data) }
        dismiss()
    }
}

struct PhotoPicker: UIViewControllerRepresentable {
    var onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images; config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ vc: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: PhotoPicker
        init(_ parent: PhotoPicker) { self.parent = parent }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.dismiss()
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else { return }
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                if let img = object as? UIImage {
                    DispatchQueue.main.async { self.parent.onPick(img) }
                }
            }
        }
    }
}
