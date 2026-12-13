import PhotosUI
import SwiftUI

/// 头像（圆形）/壁纸（屏幕比例矩形）裁剪：拖动移动、双指缩放。
/// 界面对齐 AvatarCropActivity.kt / WallpaperCropActivity.kt：
/// 底色 rgb(10,12,13)，取景框外压暗（头像 alpha200 / 壁纸 alpha185），
/// 描边白（头像 alpha180 宽 2 / 壁纸 alpha220 宽约 1），
/// 顶栏内边距 16/14、底色同底色 alpha200/205，按钮 15 粗内边距 6
/// （取消 textSecondary、完成 accentStrong，无按压缩放），
/// 标题 16 textPrimary 居中（头像粗体、壁纸常规），
/// 底部提示 12 rgb(226,236,238) alpha200/210、内边距上 14 下 22。
struct CropView: View {
    var image: UIImage
    var circular: Bool
    var onDone: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var theme = ThemeStore.shared
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private var barBackground: Color {
        Theme.rgb(10, 12, 13).opacity((circular ? 200.0 : 205.0) / 255)
    }

    var body: some View {
        GeometryReader { geo in
            // 头像直径 = min(宽,高)×0.76（半径 0.38）；壁纸宽 0.92 屏宽、
            // 按屏幕比例、高不超过 0.72 屏高
            let frameW = circular ? min(geo.size.width, geo.size.height) * 0.76 : geo.size.width * 0.92
            let frameH = circular ? frameW : min(frameW * geo.size.height / geo.size.width, geo.size.height * 0.72)
            ZStack {
                Theme.rgb(10, 12, 13).ignoresSafeArea()
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(scale).offset(offset).clipped()
                    .ignoresSafeArea()
                // 取景框外压暗
                Rectangle().fill(Color.black.opacity((circular ? 200.0 : 185.0) / 255))
                    .mask {
                        ZStack {
                            Rectangle()
                            Group {
                                if circular { Circle().frame(width: frameW, height: frameH) }
                                else { Rectangle().frame(width: frameW, height: frameH) }
                            }.blendMode(.destinationOut)
                        }.compositingGroup()
                    }
                    .ignoresSafeArea()
                Group {
                    if circular {
                        Circle().strokeBorder(Color.white.opacity(180.0 / 255), lineWidth: 2)
                    } else {
                        Rectangle().strokeBorder(Color.white.opacity(220.0 / 255), lineWidth: 1)
                    }
                }.frame(width: frameW, height: frameH)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        barButton("取消", color: theme.palette.textSecondary) { dismiss() }
                        Text(circular ? "裁剪头像" : "裁剪壁纸")
                            .font(.system(size: 16, weight: circular ? .bold : .regular))
                            .foregroundStyle(theme.palette.textPrimary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        barButton("完成", color: theme.palette.accentStrong) {
                            commit(frameW: frameW, frameH: frameH, geo: geo.size)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(barBackground)
                    Spacer(minLength: 0)
                    Text(circular ? "拖动移动 · 双指缩放 · 只保留圆圈内的部分"
                                  : "拖动移动 · 双指缩放 · 保留框内画面")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.rgb(226, 236, 238)
                            .opacity((circular ? 200.0 : 210.0) / 255))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 14)
                        .padding(.bottom, 22)
                        .background(barBackground)
                }
            }
            .gesture(SimultaneousGesture(
                DragGesture()
                    .onChanged { v in
                        offset = CGSize(width: lastOffset.width + v.translation.width,
                                        height: lastOffset.height + v.translation.height)
                    }
                    .onEnded { _ in lastOffset = offset },
                MagnificationGesture()
                    .onChanged { v in scale = min(max(lastScale * v, 1), 5) }
                    .onEnded { _ in lastScale = scale }
            ))
        }
    }

    /// 安卓 barButton/action：15 粗、内边距 6、无按压缩放
    private func barButton(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(color)
                .padding(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
