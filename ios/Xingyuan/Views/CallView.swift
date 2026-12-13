import SwiftUI

struct CallView: View {
    var roomUrl: String
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = CallSession()
    @State private var input = ""

    var body: some View {
        ZStack {
            GlassBackground()
            VStack(spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("视频通话").font(.headline).foregroundStyle(Theme.textPrimary)
                        HStack(spacing: 6) {
                            Circle().fill(session.connected ? Theme.ok : Theme.textSecondary)
                                .frame(width: 8, height: 8)
                            Text(session.statusText)
                                .font(.footnote).foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Spacer()
                    Text(session.botName)
                        .font(.subheadline).foregroundStyle(Theme.textSecondary)
                    Button("结束") { dismiss() }
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .foregroundStyle(.white)
                        .background(Color.red.opacity(0.55), in: Capsule())
                }

                GlassCard {
                    VStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 72)).foregroundStyle(Theme.accent)
                        Text(session.subtitle.isEmpty ? "我在听" : session.subtitle)
                            .font(.body).foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(session.transcript) { line in
                                HStack {
                                    if line.isBot {
                                        bubble(line)
                                        Spacer(minLength: 56)
                                    } else {
                                        Spacer(minLength: 56)
                                        bubble(line)
                                    }
                                }
                                .id(line.id)
                            }
                        }
                    }
                    .onChange(of: session.transcript.count) { _, _ in
                        if let last = session.transcript.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                HStack(spacing: 10) {
                    TextField("也可以输入文字", text: $input)
                        .foregroundStyle(Theme.textPrimary)
                        .padding(12)
                        .background(Color.white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .onSubmit(sendInput)
                    Button("发送", action: sendInput)
                        .foregroundStyle(Theme.accent)
                        .disabled(!session.connected || input.isEmpty)
                }

                HStack(spacing: 14) {
                    Button {
                        session.toggleMute()
                    } label: {
                        Image(systemName: session.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 52, height: 52)
                    }
                    .foregroundStyle(.white)
                    .background(Color.white.opacity(0.14), in: Circle())

                    Text(session.recording ? "松开发送" : "按住说话")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 17)
                        .foregroundStyle(.white)
                        .background(Theme.accent.opacity(session.recording ? 0.75 : 0.45),
                                    in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { _ in
                                    if !session.recording { session.startRecording() }
                                }
                                .onEnded { _ in session.stopRecording(sendAudio: true) }
                        )

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "phone.down.fill")
                            .frame(width: 52, height: 52)
                    }
                    .foregroundStyle(.white)
                    .background(Color.red.opacity(0.6), in: Circle())
                }
            }
            .padding(20)
        }
        .preferredColorScheme(.dark)
        .onAppear { session.connect(roomUrl: roomUrl) }
        .onDisappear { session.hangup() }
    }

    private func bubble(_ line: TranscriptLine) -> some View {
        VStack(alignment: line.isBot ? .leading : .trailing, spacing: 3) {
            Text(line.speaker).font(.caption2).foregroundStyle(Theme.textSecondary)
            Text(line.text)
                .font(.subheadline).foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 13).padding(.vertical, 9)
                .background(line.isBot ? Color.white.opacity(0.12)
                                       : Theme.accent.opacity(0.35),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func sendInput() {
        session.sendText(input)
        input = ""
    }
}
