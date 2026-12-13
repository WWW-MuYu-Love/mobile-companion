import SwiftUI
struct CropView: View {
    var image: UIImage; var circular: Bool; var onDone: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View { Button("完成") { onDone(Data()); dismiss() } }
}
struct PhotoPicker: View {
    var onPick: (UIImage) -> Void
    var body: some View { Text("选择图片") }
}
