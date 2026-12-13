import SwiftUI
struct HomeView: View { @Binding var tab: Int; var body: some View { Text("陪伴") } }
struct ConnectionHelpView: View { var body: some View { Text("排查") } }
struct RoomHostView: View {
    var presentation: RoomPresentation
    var body: some View {
        switch presentation.mode {
        case "call": CallView(roomUrl: presentation.url)
        case "watch": WatchView(roomUrl: presentation.url)
        case "novel": ReadView(roomUrl: presentation.url)
        default: WebRoomView(urlString: presentation.url, title: "房间")
        }
    }
}
